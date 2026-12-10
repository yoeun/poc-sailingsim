"""HTML report of a quality run (#93): tests/quality/out/report.html."""

from __future__ import annotations

import html
import math
import os

from PIL import Image

CSS = """
body{font:14px/1.45 -apple-system,system-ui,sans-serif;color:#1f2a36;margin:24px;max-width:1340px}
h1{font-size:22px;margin:0 0 4px} h2{font-size:18px;margin:28px 0 6px;border-top:1px solid #d5dbe1;
padding-top:16px} h3{font-size:14px;margin:14px 0 6px}
table{border-collapse:collapse;margin:6px 0 12px} td,th{border:1px solid #d5dbe1;padding:3px 8px;
text-align:left;vertical-align:top;font-size:13px} th{background:#f2f4f7}
.pass{color:#1d7a3e;font-weight:600} .fail{color:#b3261e;font-weight:600}
.skip{color:#6b7682} .reg{background:#fde8e7} .banner{background:#b3261e;color:#fff;padding:8px 12px;
border-radius:4px;margin:10px 0} .known{color:#8a5a00;font-weight:600}
.imgs{display:flex;flex-wrap:wrap;gap:8px} .imgs figure{margin:0} .imgs img{width:420px;
border:1px solid #d5dbe1} figcaption{font-size:12px;color:#4a5562}
.plots img{height:260px;border:1px solid #e3e7ec;margin-right:6px}
"""


def _e(x) -> str:
    return html.escape(str(x))


def _issue(m: dict) -> str:
    return _e(f"#{m['issue']}") if m.get("issue") else ""


def _group_order(key: str) -> tuple:
    """Gate groups: issues ("#N") by number, then scenario ids by name."""
    return (0, int(key[1:]), "") if key.startswith("#") else (1, 0, key)


def _v(x) -> str:
    if x is None:
        return "n/a"
    if isinstance(x, float):
        if not math.isfinite(x):
            return str(x)
        return f"{x:.3g}"
    return str(x)


def make_gif(frames: list, dst: str, every: int = 3, width: int = 640) -> bool:
    if not frames:
        return False
    imgs = []
    for p in frames[::every]:
        with Image.open(p) as im:
            im = im.convert("RGB")
            h = round(im.height * width / im.width)
            imgs.append(im.resize((width, h)).convert("P", palette=Image.Palette.ADAPTIVE))
    imgs[0].save(dst, save_all=True, append_images=imgs[1:], duration=100, loop=0)
    return True


def write(path: str, run: dict) -> None:
    out_dir = os.path.dirname(path)
    rel = lambda p: os.path.relpath(p, out_dir)  # noqa: E731
    h = ["<!doctype html><meta charset=utf-8><title>Quality report</title>",
         f"<style>{CSS}</style>", "<h1>Quality report</h1>",
         f"<p>{_e(run['started'])} · scenarios: {_e(', '.join(run['order']) or 'none')} · "
         f"judge model {_e(run['judge_model'])}</p>"]
    gate = run["gate"]
    h.append(f"<p>Gate: <span class={'pass' if gate['passed'] else 'fail'}>"
             f"{'PASSED' if gate['passed'] else 'FAILED'}</span></p>")
    if not run["judge_available"]:
        h.append("<div class=banner>Judge not run: Claude Code CLI not available</div>")
    elif run.get("no_judge"):
        h.append("<div class=banner>Judge not run (--no-judge)</div>")
    if gate["reasons"]:
        h.append("<ul>" + "".join(f"<li class=fail>{_e(r)}</li>" for r in gate["reasons"])
                 + "</ul>")
    if gate.get("known"):
        h.append("<p>Known issues (reported, not gating):</p><ul>"
                 + "".join(f"<li class=known>{_e(r)}</li>" for r in gate["known"]) + "</ul>")
    h.append("<h3>Gate per issue</h3><table><tr><th>issue</th><th>targets</th>"
             "<th>image checks</th><th>rubric average</th><th>lowest line</th><th>result</th></tr>")
    for t in sorted(run["issues"], key=_group_order):
        r = run["issues"][t]
        avg = _v(r["avg"]) if r["avg"] is not None else "not scored"
        low = f"{r['low_line']} {r['low']}" if r.get("low") is not None else ""
        h.append(f"<tr><td>{_e(t)}</td><td>{r['targets_passed']}/{r['targets']}</td>"
                 f"<td>{r['images_failed']} failed</td><td>{_e(avg)}</td><td>{_e(low)}</td>"
                 f"<td class={'pass' if r['passed'] else 'fail'}>"
                 f"{'pass' if r['passed'] else 'FAIL'}</td></tr>")
    h.append("</table>")
    if run["skipped"]:
        h.append("<p class=skip>Not yet: " + ", ".join(
            f"{_e(s)} (needs issue #{_e(n)})" for s, n in run["skipped"].items()) + "</p>")

    for sid in run["order"]:
        res = run["results"][sid]
        h.append(f"<h2 id='{_e(sid)}'>{_e(sid)}</h2>")
        if res.get("known_issue"):
            h.append(f"<p class=known>Known issue: {_e(res['known_issue'])}</p>")
        for err in res.get("errors", []):
            h.append(f"<p class=fail>{_e(err)}</p>")
        if res.get("stills"):
            h.append("<div class=imgs>")
            for s in res["stills"]:
                p = os.path.join(out_dir, sid, s["name"] + ".png")
                h.append(f"<figure><a href='{_e(rel(p))}'><img src='{_e(rel(p))}'></a>"
                         f"<figcaption>{_e(s['name'])} · {_e(s.get('camera', ''))} · "
                         f"t {_v(s.get('t'))} s</figcaption></figure>")
            if res.get("gif"):
                h.append(f"<figure><img src='{_e(rel(res['gif']))}'>"
                         f"<figcaption>clip (every 3rd frame)</figcaption></figure>")
            h.append("</div>")
        if res.get("plots"):
            h.append("<div class=plots>" + "".join(
                f"<a href='{_e(rel(p))}'><img src='{_e(rel(p))}'></a>" for p in res["plots"])
                + "</div>")
        if res.get("metrics"):
            h.append("<h3>Behaviour</h3><table><tr><th>target</th><th>issue</th><th>value</th>"
                     "<th>range</th><th>result</th><th>baseline</th><th>delta</th>"
                     "<th>what</th></tr>")
            for m in res["metrics"]:
                cls = "reg" if m.get("regression") else ""
                ok = "pass" if m["passed"] else ("FAIL" + (f" ({m['error']})" if m.get("error") else ""))
                h.append(f"<tr class='{cls}'><td>{_e(m['id'])}</td><td>{_issue(m)}</td>"
                         f"<td>{_v(m.get('value'))} {_e(m.get('unit', ''))}</td>"
                         f"<td>{m['min']:g} – {m['max']:g}</td>"
                         f"<td class={'pass' if m['passed'] else 'fail'}>{_e(ok)}</td>"
                         f"<td>{_v(m.get('baseline'))}</td><td>{_v(m.get('delta'))}</td>"
                         f"<td>{_e(m.get('text', ''))}</td></tr>")
            h.append("</table>")
        bad = [c for c in res.get("image_checks", []) if not c["passed"]]
        n = len(res.get("image_checks", []))
        h.append(f"<h3>Image checks</h3><p>{n - len(bad)}/{n} passed</p>")
        if bad:
            h.append("<table><tr><th>image</th><th>check</th><th>value</th><th>detail</th></tr>")
            for c in bad[:40]:
                h.append(f"<tr><td>{_e(c['image'])}</td><td>{_e(c['check'])}</td>"
                         f"<td>{_v(c['value'])}</td><td>{_e(c['detail'])}</td></tr>")
            h.append("</table>")
        j = res.get("judge")
        if j is not None:
            h.append("<h3>Judge</h3>")
            if not j.get("ok"):
                h.append(f"<p class=fail>Judge failed: {_e(j.get('error', ''))}</p>")
            else:
                h.append("<table><tr><th>line</th><th>score</th><th>baseline</th><th>reason</th>"
                         "<th>frame</th></tr>")
                for s in j["lines"]:
                    cls = "reg" if s.get("regression") else ""
                    sc = "pass" if s["score"] >= run["min_line_score"] else "fail"
                    h.append(f"<tr class='{cls}'><td>{_e(s['line'])}</td>"
                             f"<td class={sc}>{s['score']}</td><td>{_v(s.get('baseline'))}</td>"
                             f"<td>{_e(s['reason'])}</td><td>{_e(s['frame'])}</td></tr>")
                h.append("</table>")
                if j.get("classify_result"):
                    h.append(f"<p>Classification: {_e(j['classify_result'])}</p>")
        if res.get("regressions"):
            h.append("<h3 class=fail>Regressions</h3><ul>" + "".join(
                f"<li class=fail>{_e(r)}</li>" for r in res["regressions"]) + "</ul>")
    with open(path, "w") as f:
        f.write("\n".join(h))
