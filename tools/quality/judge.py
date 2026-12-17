"""Claude judge for the quality loop (#93).

One headless Claude Code call per scenario (`claude -p ... --allowedTools Read`), run from the
project root with ANTHROPIC_API_KEY removed from the environment so the CLI uses the logged-in
Claude account. The prompt lists the image paths (stills, sampled clip frames, plots, reference
images) and asks for strict JSON scores per rubric line. Never uses the anthropic SDK.
"""

from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import time

TIMEOUT_S = 600
MAX_REFS_PER_LINE = 3


# --- rubric ---

OVERALL = "Overall"  # the one line every scenario without an explicit `rubric` list is scored on


def _heading_issues(tag: str, line: str) -> list:
    """Issue numbers of a heading's trailing '(#18, #19)'. A bare number is an error."""
    out = []
    for tok in (t.strip() for t in tag.split(",")):
        m = re.fullmatch(r"(#?)(\d+)", tok)
        if m is None:
            raise ValueError(f"rubric heading needs '#N' issue numbers: {line!r}")
        if not m.group(1):
            raise ValueError(f"rubric heading has a bare number (write #{m.group(2)}): {line!r}")
        out.append(int(m.group(2)))
    return out


def parse_rubric(text: str) -> list:
    """rubric.md: '## <Heading>' sections, optionally '## <Heading> (#N, #M)' with GitHub issue
    numbers; each '- (#N) text' bullet is a sub-clause that only counts once issue N is done
    ('- (-) text' always counts). A bare '(N)' number in a heading or a bullet raises ValueError
    naming the line."""
    lines = []
    cur = None
    for raw in text.splitlines():
        line = raw.rstrip()
        m = re.match(r"^##\s+(.+?)\s*$", line)
        if m:
            name, issues = m.group(1), []
            t = re.match(r"^(.*?)\s*\(([#\d,\s]+)\)$", name)
            if t:
                name, issues = t.group(1).strip(), _heading_issues(t.group(2), line)
            cur = {"line": name, "issues": issues, "clauses": [], "knobs": ""}
            lines.append(cur)
            continue
        if cur is None:
            continue
        if re.match(r"^-\s+\(\d+\)", line):
            raise ValueError(f"rubric clause has a bare number (write (#N) or (-)): {line!r}")
        m = re.match(r"^-\s+\((#\d+|-)\)\s+(.*)$", line)
        if m:
            n = None if m.group(1) == "-" else int(m.group(1)[1:])
            cur["clauses"].append({"issue": n, "text": m.group(2).strip()})
        elif line.lower().startswith("knobs:"):
            cur["knobs"] = line[6:].strip()
    return lines


def lines_for(rubric: list, scenario: dict, done: set) -> list:
    """The rubric lines this scenario is scored on, with only the clauses whose issue is done.
    An explicit `rubric` list names the headings; without one, a heading is scored when one of
    its issues is in the scenario's `issues`, and Overall is scored always."""
    wanted = scenario.get("rubric") or []
    issues = set(scenario.get("issues") or [])
    out = []
    for r in rubric:
        if wanted:
            if r["line"] not in wanted:
                continue
        elif r["line"] != OVERALL and not (set(r["issues"]) & issues):
            continue
        clauses = [c["text"] for c in r["clauses"] if c["issue"] is None or c["issue"] in done]
        if clauses:
            out.append({"line": r["line"], "issues": r["issues"], "text": " ".join(clauses),
                        "knobs": r["knobs"]})
    return out


def references(ref_dir: str, line: str) -> list:
    d = os.path.join(ref_dir, line)
    if not os.path.isdir(d):
        return []
    files = sorted(f for f in os.listdir(d) if f.lower().endswith(".png"))
    return [os.path.join(d, f) for f in files[:MAX_REFS_PER_LINE]]


# --- prompt ---


def build_prompt(scenario: dict, lines: list, stills: list, clip_frames: list, plots: list,
                 refs: dict, metric_rows: list) -> str:
    sid = scenario["id"]
    p = [
        f"You are judging renders of a low-poly sailing game (a 32 ft sloop) for the quality "
        f"scenario '{sid}'. Open EVERY image listed below with the Read tool before scoring; "
        f"do not score from file names.",
        "",
    ]
    if scenario.get("judge_notes"):
        p += ["What the scenario does: " + scenario["judge_notes"], ""]
    p.append("Stills (the main evidence):")
    p += [f"- {s}{_still_lines(scenario, s)}" for s in stills] or ["- (none)"]
    if clip_frames:
        p += ["", "Clip frames, in time order (about 1.25 s apart, 30 fps clip):"]
        p += [f"- {c}" for c in clip_frames]
    if plots:
        p += ["", "Telemetry plots (context for motion, not images to score):"]
        p += [f"- {x}" for x in plots]
    if any(refs.values()):
        p += ["", "Approved reference images (a 5 means the render matches these):"]
        for line, files in refs.items():
            for f in files:
                p.append(f"- [{line}] {f}")
    if metric_rows:
        p += ["", "Measured behaviour (value, target range, pass):"]
        for m in metric_rows:
            v = "n/a" if m.get("value") is None else f"{m['value']:.3g}"
            p.append(f"- {m['id']}: {v} {m.get('unit', '')} in [{m['min']:g}, {m['max']:g}] "
                     f"{'PASS' if m['passed'] else 'FAIL'} ({m.get('text', '')})")
    p += ["", "Score each rubric line from 1 to 5: 1 broken, 2 poor, 3 acceptable, 4 good, "
          "5 matches the reference. Judge only what the line describes and only what the images "
          "can show; if a part of a line cannot be seen in any image, do not mark it down for "
          "that part. A still marked 'for:' counts only for the lines it names: score each "
          "line from its own stills and ignore the others. Rubric lines:"]
    for ln in lines:
        p.append(f"- {ln['line']}: {ln['text']}")
    classify = scenario.get("classify") or {}
    offered = scenario.get("classify_labels") or []
    labels = list(offered) or sorted(set(classify.values()))
    if classify:
        once = "" if offered else " (each label is used once)"
        p += ["", "Classification task: for each of these stills decide which state it shows, "
              f"from the labels {labels}{once}: "
              + ", ".join(sorted(classify)) + ". Put the answers in \"classify\"."]
    names = ", ".join(f'"{ln["line"]}"' for ln in lines)
    p += ["", "Reply with strict JSON as your final answer and nothing after it. \"line\" is the "
          f"line's name only, one of {names}:",
          '{"lines": [{"line": "<name>", "score": <1-5>, "reason": "<one sentence>", '
          '"frame": "<file name the score is based on>"}]'
          + (', "classify": {"<still name>": "<label>"}' if classify else "") + "}"]
    return "\n".join(p)


def _still_lines(scenario: dict, path: str) -> str:
    """' (for: A, B)' when the scenario's still at path names the rubric lines it counts for (#6:
    a still's optional `lines`), else ''."""
    name = os.path.splitext(os.path.basename(path))[0]
    for st in scenario.get("stills") or []:
        if isinstance(st, dict) and st.get("name") == name and st.get("lines"):
            return " (for: " + ", ".join(str(x) for x in st["lines"]) + ")"
    return ""


# --- parsing ---


def extract_json(text: str) -> dict | None:
    """The first balanced {...} object in text that parses as JSON."""
    start = text.find("{")
    while start >= 0:
        depth, in_str, esc = 0, False, False
        for i in range(start, len(text)):
            ch = text[i]
            if in_str:
                if esc:
                    esc = False
                elif ch == "\\":
                    esc = True
                elif ch == '"':
                    in_str = False
                continue
            if ch == '"':
                in_str = True
            elif ch == "{":
                depth += 1
            elif ch == "}":
                depth -= 1
                if depth == 0:
                    try:
                        v = json.loads(text[start:i + 1])
                        if isinstance(v, dict):
                            return v
                    except json.JSONDecodeError:
                        pass
                    break
        start = text.find("{", start + 1)
    return None


def parse_scores(result_text: str, lines: list) -> dict | None:
    """{"lines": [...], "classify": {...}} or None if the answer is not usable."""
    v = extract_json(result_text or "")
    if v is None:
        return None
    if "lines" not in v:
        # The first object may be a fragment; try the outermost one that has "lines".
        m = re.search(r'\{\s*"lines"', result_text)
        if m:
            v = extract_json(result_text[m.start():])
    if v is None or not isinstance(v.get("lines"), list):
        return None
    names = {ln["line"] for ln in lines}
    scores = []
    for item in v["lines"]:
        try:
            s = int(item["score"])
        except (KeyError, TypeError, ValueError):
            return None
        name = _line_name(str(item.get("line", "")), names)
        if name is not None and 1 <= s <= 5 and name not in {x["line"] for x in scores}:
            scores.append({"line": name, "score": s, "reason": str(item.get("reason", "")),
                           "frame": str(item.get("frame", ""))})
    if {s["line"] for s in scores} != names:
        return None
    return {"lines": scores, "classify": v.get("classify") or {}}


def _line_name(given: str, names: set) -> str | None:
    """The rubric line a judge item names (the judge sometimes repeats the line's text)."""
    g = given.strip()
    if g in names:
        return g
    for n in names:
        if g.lower().startswith(n.lower() + ":") or g.lower() == n.lower():
            return n
    return None


# --- call ---


def cli_available() -> bool:
    return shutil.which("claude") is not None


def call_claude(prompt: str, model: str, cwd: str, runner=subprocess.run) -> dict:
    """One CLI call: {ok, result, cost, usage, duration_s, error}."""
    env = dict(os.environ)
    env.pop("ANTHROPIC_API_KEY", None)
    cmd = ["claude", "-p", prompt, "--model", model, "--output-format", "json",
           "--allowedTools", "Read", "--max-turns", "40"]
    t0 = time.time()
    try:
        cp = runner(cmd, cwd=cwd, env=env, capture_output=True, text=True, timeout=TIMEOUT_S)
    except subprocess.TimeoutExpired:
        return {"ok": False, "error": f"timeout after {TIMEOUT_S} s", "duration_s": TIMEOUT_S}
    except OSError as e:
        return {"ok": False, "error": str(e), "duration_s": 0.0}
    dur = time.time() - t0
    if cp.returncode != 0:
        return {"ok": False, "error": f"exit {cp.returncode}: {(cp.stderr or cp.stdout)[-400:]}",
                "duration_s": dur}
    try:
        out = json.loads(cp.stdout)
    except json.JSONDecodeError:
        return {"ok": False, "error": "CLI output is not JSON", "duration_s": dur,
                "result": cp.stdout[-2000:]}
    if out.get("is_error"):
        return {"ok": False, "error": str(out.get("result", "CLI error"))[-400:], "duration_s": dur}
    return {"ok": True, "result": out.get("result", ""), "cost": out.get("total_cost_usd"),
            "usage": out.get("usage"), "duration_s": dur}


def judge(prompt: str, lines: list, model: str, cwd: str, runner=subprocess.run,
          log=print) -> dict:
    """Calls the CLI (one retry on a failed call or an unusable answer). Returns
    {ok, lines, classify, error, calls: [...]}."""
    calls = []
    for attempt in (1, 2):
        c = call_claude(prompt, model, cwd, runner)
        calls.append({k: c.get(k) for k in ("ok", "error", "duration_s", "cost")})
        msg = f"  judge call {attempt}: {c.get('duration_s', 0):.0f} s"
        if c.get("cost") is not None:
            msg += f", ${c['cost']:.3f}"
        if c.get("usage"):
            u = c["usage"]
            msg += f", tokens in {u.get('input_tokens')} out {u.get('output_tokens')}"
        log(msg + ("" if c["ok"] else f", error: {c['error']}"))
        if not c["ok"]:
            continue
        parsed = parse_scores(c["result"], lines)
        if parsed is not None:
            return {"ok": True, **parsed, "error": "", "calls": calls, "raw": c["result"][-3000:]}
        calls[-1]["error"] = "invalid JSON scores"
        calls[-1]["raw"] = (c.get("result") or "")[-1500:]
        log("  judge answer had no valid JSON scores" + (", retrying" if attempt == 1 else ""))
    return {"ok": False, "lines": [], "classify": {}, "calls": calls,
            "error": calls[-1].get("error") or "judge failed"}
