"""Quality loop orchestrator (the automated quality loop). Run through tools/quality.sh.

  quality.sh                      every scenario whose requires_issue is done or in progress
  quality.sh triangle_12 tack_jibe
  quality.sh --issue 18           scenarios listed for GitHub issue 18 (their `issues`)
  quality.sh --no-judge           metrics and image checks only
  quality.sh --only behaviour     telemetry and metrics only (no renders, no judge)
  quality.sh --judge-dry-run      print each judge prompt and image list instead of calling claude
  quality.sh --reuse              reuse telemetry and renders already in tests/quality/out/
  quality.sh --accept             copy the last run in tests/quality/out/ into tests/quality/baseline/

Exit code 0 = gate passed, 1 = failed. Always writes tests/quality/out/report.html.
"""

from __future__ import annotations

import argparse
import json
import math
import os
import re
import shutil
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import audio_check  # noqa: E402
import baseline  # noqa: E402
import image_checks  # noqa: E402
import judge  # noqa: E402
import metrics  # noqa: E402
import plots  # noqa: E402
import report  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(HERE))
OUT = os.path.join(ROOT, "tests", "quality", "out")
BASELINE = os.path.join(ROOT, "tests", "quality", "baseline")
REFERENCE = os.path.join(ROOT, "tests", "quality", "reference")
RUBRIC = os.path.join(ROOT, "tests", "quality", "rubric.md")
REPO = "yoeun/poc-sailingsim"
GH_TIMEOUT_S = 60
RUNNER = "res://tests/quality/scenario_runner.tscn"
TELEMETRY_TIMEOUT_S = 1500
RENDER_TIMEOUT_S = 1800
DESCRIBE_TIMEOUT_S = 120
AUDIO_TIMEOUT_S = 900
CLIP_FPS = 30


def log(msg: str) -> None:
    print(msg, flush=True)


def find_godot() -> str | None:
    g = os.environ.get("GODOT")
    if g and (shutil.which(g) or os.path.exists(g)):
        return g
    if shutil.which("godot"):
        return "godot"
    mac = "/Applications/Godot.app/Contents/MacOS/Godot"
    return mac if os.path.exists(mac) else None


def run_godot(godot: str, args: list, timeout: int, log_path: str, env: dict | None = None,
              headless: bool = True) -> tuple[int, str]:
    cmd = [godot] + (["--headless"] if headless else []) + ["--path", ROOT] + args
    e = dict(os.environ)
    e.update(env or {})
    try:
        cp = subprocess.run(cmd, cwd=ROOT, env=e, capture_output=True, text=True,
                            timeout=timeout)
        out, rc = cp.stdout + cp.stderr, cp.returncode
    except subprocess.TimeoutExpired as ex:
        out = (ex.stdout or b"").decode(errors="replace") if isinstance(ex.stdout, bytes) else (ex.stdout or "")
        out += f"\nTIMEOUT after {timeout} s"
        rc = -9
    os.makedirs(os.path.dirname(log_path), exist_ok=True)
    with open(log_path, "w") as f:
        f.write(out)
    return rc, out


def parse_issue_status(text: str) -> dict:
    """`gh issue list --json number,state,labels` output -> {issue number: "done" | "doing" |
    "open"}. Done = closed; doing = open with the `in progress` label; open = anything else."""
    st = {}
    for it in json.loads(text):
        names = {lb.get("name") for lb in it.get("labels") or []}
        if str(it.get("state", "")).upper() == "CLOSED":
            st[int(it["number"])] = "done"
        elif "in progress" in names:
            st[int(it["number"])] = "doing"
        else:
            st[int(it["number"])] = "open"
    return st


def issue_status(runner=subprocess.run) -> dict:
    """Issue number -> status from GitHub, in one `gh` call. When gh is missing, not logged in or
    offline: print a warning and return {} (every issue counts as open, so issue-gated scenarios
    and rubric clauses are skipped; the rest of the run is unaffected). Never raises."""
    cmd = ["gh", "issue", "list", "--repo", REPO, "--state", "all", "--limit", "500",
           "--json", "number,state,labels"]
    try:
        cp = runner(cmd, capture_output=True, text=True, timeout=GH_TIMEOUT_S)
        if cp.returncode != 0:
            raise RuntimeError(f"gh exited {cp.returncode}")
        return parse_issue_status(cp.stdout)
    except Exception:  # gh missing, logged out, offline, or unreadable output
        log("WARNING: issue status unavailable (gh): issue-gated scenarios and clauses are skipped")
        return {}


def select_scenarios(scenarios: dict, status: dict, names: list, wanted_issues: list) -> tuple:
    """(ids to run, {id: issue it waits for}). `names`: only these ids (empty = all);
    `wanted_issues`: only scenarios whose `issues` contain one of these. A scenario with
    requires_issue N runs once issue N is done or in progress."""
    wanted = {int(n) for n in wanted_issues}
    order, skipped = [], {}
    for sid in sorted(scenarios):
        sc = scenarios[sid]
        if names and sid not in names:
            continue
        if wanted and not (wanted & {int(x) for x in sc.get("issues") or []}):
            continue
        req = int(sc.get("requires_issue") or 0)
        if req and status.get(req) not in ("done", "doing"):
            skipped[sid] = req
            continue
        order.append(sid)
    return order, skipped


def script_errors(text: str) -> list:
    return [ln for ln in text.splitlines() if "SCRIPT ERROR" in ln or "Parse Error" in ln][:5]


# --- per scenario ---


def telemetry(godot: str, sc: dict, reuse: bool) -> list:
    sid = sc["id"]
    csv = os.path.join(OUT, sid + ".csv")
    if reuse and os.path.exists(csv):
        return []
    for ext in (".csv", ".json"):
        p = os.path.join(OUT, sid + ext)
        if os.path.exists(p):
            os.remove(p)
    t0 = time.time()
    rc, out = run_godot(godot, [RUNNER, "--", f"--scenario={sid}", "--mode=telemetry"],
                        TELEMETRY_TIMEOUT_S, os.path.join(OUT, sid, "telemetry.log"),
                        sc.get("env") or {})
    errs = script_errors(out)
    if not os.path.exists(csv):
        errs.append(f"telemetry run wrote no CSV (exit {rc})")
    log(f"  telemetry: {time.time() - t0:.0f} s{' ERRORS' if errs else ''}")
    return errs


def render(godot: str, sc: dict, reuse: bool) -> list:
    sid = sc["id"]
    d = os.path.join(OUT, sid)
    if reuse and os.path.exists(os.path.join(d, "render.json")):
        return []
    for sub in ("clip", "zfight"):
        shutil.rmtree(os.path.join(d, sub), ignore_errors=True)
    if os.path.isdir(d):
        for f in os.listdir(d):
            if f.endswith(".png") or f == "render.json":
                os.remove(os.path.join(d, f))
    t0 = time.time()
    rc, out = run_godot(godot, ["--fixed-fps", str(CLIP_FPS), "--resolution", "1280x800",
                                "--audio-driver", "Dummy", RUNNER, "--", f"--scenario={sid}",
                                "--mode=render"],
                        RENDER_TIMEOUT_S, os.path.join(d, "render.log"), sc.get("env") or {},
                        headless=False)
    errs = script_errors(out)
    if not os.path.exists(os.path.join(d, "render.json")):
        errs.append(f"render run did not finish (exit {rc}); see {sid}/render.log")
    log(f"  render: {time.time() - t0:.0f} s{' ERRORS' if errs else ''}")
    return errs


def audio(godot: str, sc: dict, reuse: bool) -> list:
    """#58: records the Master bus for audio_s real seconds (headless, Dummy driver)."""
    sid = sc["id"]
    wav = os.path.join(OUT, sid, "audio.wav")
    if reuse and os.path.exists(wav):
        return []
    if os.path.exists(wav):
        os.remove(wav)
    t0 = time.time()
    rc, out = run_godot(godot, ["--audio-driver", "Dummy", RUNNER, "--", f"--scenario={sid}",
                                "--mode=audio"],
                        AUDIO_TIMEOUT_S, os.path.join(OUT, sid, "audio.log"), sc.get("env") or {})
    errs = script_errors(out)
    if not os.path.exists(wav):
        errs.append(f"audio run wrote no recording (exit {rc}); see {sid}/audio.log")
    log(f"  audio: {time.time() - t0:.0f} s{' ERRORS' if errs else ''}")
    return errs


def clip_frames(sid: str) -> list:
    d = os.path.join(OUT, sid, "clip")
    if not os.path.isdir(d):
        return []
    return [os.path.join(d, f) for f in sorted(os.listdir(d)) if f.endswith(".png")]


def check_images(sc: dict, rend: dict) -> list:
    sid = sc["id"]
    out = []
    for s in rend.get("saved", []):
        if s["name"] == "clip":
            continue
        p = os.path.join(OUT, sid, s["name"] + ".png")
        z = os.path.join(OUT, sid, "zfight", s["name"] + ".png")
        if not os.path.exists(p):
            out.append({"image": s["name"], "check": "exists", "value": 0, "passed": False,
                        "detail": "still missing"})
            continue
        for c in image_checks.check_image(p, s.get("camera", ""), z if os.path.exists(z) else None):
            c["image"] = s["name"] + ".png"
            out.append(c)
        if s.get("checks") == "light_points":  # #91
            want = int(s.get("light_min", image_checks.LIGHT_MIN_POINTS))  # #12
            c = image_checks.check_light_points(image_checks.load(p), want)
            c["image"] = s["name"] + ".png"
            out.append(c)
        if s.get("checks") == "chart_atlas":  # #52
            extra = image_checks.check_chart_atlas(image_checks.load(p))
            if "bake_ms" in s:
                extra.append(image_checks.check_bake_ms(float(s["bake_ms"])))
            for c in extra:
                c["image"] = s["name"] + ".png"
                out.append(c)
    cam = str(sc.get("clip_camera") or "chase")
    for p in clip_frames(sid):
        for c in image_checks.check_image(p, cam):
            c["image"] = "clip/" + os.path.basename(p)
            out.append(c)
    return out


def judge_scenario(sc: dict, rend: dict, metric_rows: list, plot_paths: list, rubric: list,
                   done: set, model: str, max_frames: int, dry_run: bool) -> dict:
    sid = sc["id"]
    lines = judge.lines_for(rubric, sc, done)
    stills = [os.path.join(OUT, sid, s["name"] + ".png") for s in rend.get("saved", [])
              if s["name"] != "clip" and os.path.exists(os.path.join(OUT, sid, s["name"] + ".png"))]
    frames = clip_frames(sid)
    if frames and max_frames > 0:
        n = min(max_frames, len(frames))
        frames = [frames[round(i * (len(frames) - 1) / max(n - 1, 1))] for i in range(n)]
    refs = {ln["line"]: judge.references(REFERENCE, ln["line"]) for ln in lines}
    prompt = judge.build_prompt(sc, lines, stills, frames, plot_paths, refs, metric_rows)
    if dry_run:
        log("---- judge prompt for " + sid + " ----\n" + prompt + "\n---- end ----")
        return {"ok": False, "error": "dry run", "lines": [], "classify": {}}
    if not lines or not (stills or frames):  # behaviour-only scenarios: nothing to judge
        return {"ok": True, "lines": [], "classify": {}, "error": ""}
    res = judge.judge(prompt, lines, model, ROOT, log=log)
    want = sc.get("classify") or {}
    if res.get("ok") and want:
        got = res.get("classify") or {}
        wrong = [k for k, v in want.items() if str(got.get(k, "")).strip().lower() != v.lower()]
        res["classify_ok"] = not wrong
        res["classify_result"] = ", ".join(
            f"{k}: {got.get(k, '?')} ({'right' if k not in wrong else 'wrong, is ' + v})"
            for k, v in sorted(want.items()))
    return res


def line_issues(rubric: list) -> dict:
    return {r["line"]: r["issues"] for r in rubric}


# --- main ---


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    ap.add_argument("scenarios", nargs="*")
    ap.add_argument("--issue", action="append", default=[])
    ap.add_argument("--no-judge", action="store_true")
    ap.add_argument("--only", choices=["behaviour"], default=None)
    ap.add_argument("--judge-dry-run", action="store_true")
    ap.add_argument("--reuse", action="store_true")
    ap.add_argument("--accept", action="store_true")
    a = ap.parse_args()
    os.makedirs(OUT, exist_ok=True)
    open(os.path.join(OUT, ".gdignore"), "a").close()

    if a.accept:
        n = 0
        for sid in sorted(os.listdir(OUT)):
            if baseline.accept(OUT, BASELINE, sid):
                n += 1
                log(f"accepted {sid}")
        log(f"Baseline updated for {n} scenario(s) in {os.path.relpath(BASELINE, ROOT)}")
        return 0

    godot = find_godot()
    if godot is None:
        log("QUALITY FAILED: Godot not found (set GODOT)")
        return 1
    rc, out = run_godot(godot, [RUNNER, "--", "--mode=describe"], DESCRIBE_TIMEOUT_S,
                        os.path.join(OUT, "describe.log"))
    try:
        with open(os.path.join(OUT, "scenarios.json")) as f:
            scenarios = json.load(f)
        with open(os.path.join(OUT, "targets.json")) as f:
            qt = json.load(f)
        with open(os.path.join(OUT, "polars.json")) as f:
            polar = json.load(f)
    except (OSError, json.JSONDecodeError):
        log("QUALITY FAILED: could not describe the scenarios:\n" + out[-2000:])
        return 1
    status = issue_status()
    done = {n for n, st in status.items() if st == "done"}
    # The issue being built (status doing) already runs its own scenarios.
    for sc in scenarios.values():
        sc["issues"] = [int(x) for x in sc.get("issues") or []]
    order, skipped = select_scenarios(scenarios, status, a.scenarios, a.issue)
    unknown = [s for s in a.scenarios if s not in scenarios]
    for s in unknown:
        log(f"unknown scenario {s}")

    use_judge = not a.no_judge and a.only is None
    judge_available = judge.cli_available()
    if use_judge and not judge_available and not a.judge_dry_run:
        log("WARNING: Judge not run: Claude Code CLI not available")
    with open(RUBRIC) as f:
        rubric = judge.parse_rubric(f.read())
    li = line_issues(rubric)

    results = {}
    log(f"Quality run: {len(order)} scenario(s): {', '.join(order)}")
    for sid in order:
        sc = scenarios[sid]
        log(f"== {sid}")
        res = {"errors": [], "known_issue": sc.get("known_issue", "")}
        res["errors"] += telemetry(godot, sc, a.reuse)
        if a.only is None and (sc.get("stills") or sc.get("clip_at") or sc.get("clip_start_s", -1) >= 0):
            res["errors"] += render(godot, sc, a.reuse)
        if a.only is None and float(sc.get("audio_s") or 0) > 0:
            res["errors"] += audio(godot, sc, a.reuse)
        results[sid] = res

    runs = {sid: metrics.load_run(OUT, sid) for sid in scenarios}
    runs = {k: v for k, v in runs.items() if v is not None}
    runs["polar"] = polar
    rows = metrics.evaluate(qt.get("targets", []), runs, set(order))

    for sid in order:
        sc, res = scenarios[sid], results[sid]
        res["metrics"] = [m for m in rows if m["scenario"] == sid]
        if a.only is None and float(sc.get("audio_s") or 0) > 0:
            arows, aerrs = audio_check.rows(sid, OUT)
            res["metrics"] += arows
            res["errors"] += aerrs
        run = runs.get(sid)
        res["plots"] = plots.plot_run(run, polar, os.path.join(OUT, sid, "plots")) if run else []
        rend = {}
        rp = os.path.join(OUT, sid, "render.json")
        if a.only is None and os.path.exists(rp):
            with open(rp) as f:
                rend = json.load(f)
            for s in rend.get("skipped", []):
                res["errors"].append(f"shot {s} skipped: its marker is not in the telemetry run")
        res["stills"] = [s for s in rend.get("saved", []) if s["name"] != "clip"]
        res["image_checks"] = check_images(sc, rend) if rend else []
        frames = clip_frames(sid)
        if frames and a.only is None:
            gif = os.path.join(OUT, sid, "clip.gif")
            if report.make_gif(frames, gif):
                res["gif"] = gif
        if (use_judge and judge_available) or a.judge_dry_run:
            log(f"== judge {sid}")
            res["judge"] = judge_scenario(sc, rend, res["metrics"], res["plots"], rubric, done,
                                          qt.get("judge_model", "claude-sonnet-5-5"),
                                          int(qt.get("max_judge_frames_per_scenario", 16)),
                                          a.judge_dry_run)
        bm, bs = baseline.load(BASELINE, sid)
        scores = res.get("judge", {}).get("lines", []) if res.get("judge", {}).get("ok") else []
        res["regressions"] = baseline.compare(res["metrics"], scores, bm, bs)
        with open(os.path.join(OUT, sid, "result.json"), "w") as f:
            json.dump(res, f, indent=2, default=str)

    gate = decide(order, scenarios, results, li, qt, use_judge and judge_available, done)
    run_info = {
        "started": time.strftime("%Y-%m-%d %H:%M"), "order": order, "results": results,
        "skipped": skipped, "gate": gate, "issues": gate["issues"],
        "judge_available": judge_available, "no_judge": not use_judge,
        "judge_model": qt.get("judge_model", ""), "min_line_score": int(qt.get("min_line_score", 3)),
    }
    report.write(os.path.join(OUT, "report.html"), run_info)
    summary(order, results, gate, skipped)
    return 0 if gate["passed"] else 1


def decide(order: list, scenarios: dict, results: dict, li: dict, qt: dict, judged: bool,
           done: set | None = None) -> dict:
    """The gate. A rubric line in qt deferred_lines does not gate until its art-pass issue is
    done, and the issue-average rule waits for every issue in qt average_rule_after (done = None:
    everything counts as done). Results are grouped per issue ("#N"); a target with issue 0 and a
    scenario with no `issues` are grouped under the scenario id. `li`: rubric line -> its issues."""
    min_line = int(qt.get("min_line_score", 3))
    min_avg = float(qt.get("min_issue_average", 4.0))
    deferred = {k: int(v) for k, v in (qt.get("deferred_lines") or {}).items()}
    if done is not None:
        deferred = {k: v for k, v in deferred.items() if v not in done}
        if not {int(t) for t in qt.get("average_rule_after") or []} <= done:
            min_avg = 0.0
    else:
        deferred = {}
    reasons, known = [], []
    groups: dict = {}

    def gr(key: str) -> dict:
        return groups.setdefault(key, {"targets": 0, "targets_passed": 0, "images_failed": 0,
                                       "scores": [], "passed": True, "low": None,
                                       "low_line": ""})

    def keys(sid: str, issues: list) -> list:
        return [f"#{n}" for n in issues] or [sid]

    for sid in order:
        sc, res = scenarios[sid], results[sid]
        is_known = bool(sc.get("known_issue"))
        mine = keys(sid, sc["issues"])
        for k in mine:
            gr(k)
        for e in res.get("errors", []):
            # A known issue's missing shots (triangle_23 stalls before its markers) are part of it.
            if is_known and e.startswith("shot "):
                known.append(f"{sid}: {e} [known issue]")
                continue
            reasons.append(f"{sid}: {e}")
            for k in mine:
                gr(k)["passed"] = False
        for m in res.get("metrics", []):
            r = gr(keys(sid, [m["issue"]] if m.get("issue") else [])[0])
            r["targets"] += 1
            if m["passed"]:
                r["targets_passed"] += 1
                continue
            msg = (f"{sid}: target {m['id']} = {metrics_fmt(m.get('value'))} {m.get('unit', '')}"
                   f" outside {m['min']:g}-{m['max']:g}" + (f" ({m['error']})" if m.get("error") else ""))
            if is_known:
                known.append(msg + " [known issue]")
            else:
                reasons.append(msg)
                r["passed"] = False
        bad = [c for c in res.get("image_checks", []) if not c["passed"]]
        if bad:
            reasons.append(f"{sid}: {len(bad)} image check(s) failed, e.g. {bad[0]['image']} "
                           f"{bad[0]['check']}: {bad[0]['detail']}")
            for k in mine:
                gr(k)["images_failed"] += len(bad)
                gr(k)["passed"] = False
        j = res.get("judge")
        if j is not None and judged:
            if not j.get("ok"):
                reasons.append(f"{sid}: judge failed: {j.get('error')}")
                for k in mine:
                    gr(k)["passed"] = False
            for s in j.get("lines", []):
                if is_known and s["score"] < min_line:
                    known.append(f"{sid}: rubric {s['line']} scored {s['score']} [known issue]")
                    continue
                if s["line"] in deferred:
                    if s["score"] < min_line:
                        known.append(f"{sid}: rubric {s['line']} scored {s['score']} "
                                     f"[deferred to #{deferred[s['line']]}]")
                    continue
                owned = set(li.get(s["line"], [])) & set(sc["issues"])
                owners = keys(sid, sorted(owned) if owned else sc["issues"])
                for k in owners:
                    r = gr(k)
                    r["scores"].append(s["score"])
                    if r["low"] is None or s["score"] < r["low"]:
                        r["low"], r["low_line"] = s["score"], f"{sid}/{s['line']}"
                if s["score"] < min_line:
                    reasons.append(f"{sid}: rubric {s['line']} scored {s['score']} "
                                   f"(under {min_line}): {s['reason']}")
                    for k in owners:
                        gr(k)["passed"] = False
            if j.get("classify_ok") is False:
                reasons.append(f"{sid}: judge classification wrong: {j.get('classify_result')}")
                for k in mine:
                    gr(k)["passed"] = False
        for rg in res.get("regressions", []):
            reasons.append(f"{sid}: regression {rg} (accept with --accept if intended)")
    for k, r in groups.items():
        r["avg"] = sum(r["scores"]) / len(r["scores"]) if r["scores"] else None
        if r["avg"] is not None and r["avg"] < min_avg:
            reasons.append(f"{k}: rubric average {r['avg']:.2f} under {min_avg:g}")
            r["passed"] = False
        del r["scores"]
    return {"passed": not reasons, "reasons": reasons, "known": known, "issues": groups}


def metrics_fmt(v) -> str:
    if v is None:
        return "n/a"
    return f"{v:.3g}" if isinstance(v, float) and math.isfinite(v) else str(v)


def summary(order: list, results: dict, gate: dict, skipped: dict) -> None:
    log("")
    for sid in order:
        res = results[sid]
        mp = sum(1 for m in res.get("metrics", []) if m["passed"])
        mt = len(res.get("metrics", []))
        ip = sum(1 for c in res.get("image_checks", []) if c["passed"])
        it = len(res.get("image_checks", []))
        sk = sum(1 for c in res.get("image_checks", []) if c.get("skipped"))
        j = res.get("judge")
        js = ""
        if j and j.get("ok"):
            js = " judge " + ", ".join(f"{s['line']} {s['score']}" for s in j["lines"])
        elif j:
            js = f" judge FAILED ({j.get('error')})"
        skipped_txt = f" ({sk} horizon checks skipped: occluded)" if sk else ""
        log(f"{sid}: targets {mp}/{mt}, images {ip}/{it}{skipped_txt}{js}")
    for s, n in skipped.items():
        log(f"{s}: not yet (needs issue #{n})")
    for r in gate["reasons"]:
        log("  FAIL " + r)
    for r in gate.get("known", []):
        log("  KNOWN " + r)
    log(f"Report: {os.path.relpath(os.path.join(OUT, 'report.html'), ROOT)}")
    log("QUALITY PASSED" if gate["passed"] else "QUALITY FAILED")


if __name__ == "__main__":
    sys.exit(main())
