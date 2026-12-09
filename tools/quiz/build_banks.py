#!/usr/bin/env python3
"""Writes the quiz banks (ticket 63) from tools/quiz/bank_text.py:

    python3 tools/quiz/build_banks.py

- data/quiz/<bank>.tres: a QuizBank of QuizQuestion sub-resources (text keys only);
- data/text/quiz_en.csv: every key with its English text (stems and explanations per
  question, options shared by text), plus the generated questions' texts (GEN_TEXT below).

The generator-only banks (points_of_sail, forecast) and the chart bank's generator are added
here. Edit the question text in bank_text.py, then run this again (and Godot's import).
"""

from __future__ import annotations

import csv
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from bank_text import BANKS  # noqa: E402

QUIZ_DIR = os.path.join(ROOT, "data", "quiz")
CSV_PATH = os.path.join(ROOT, "data", "text", "quiz_en.csv")
GEN_DIR = "res://learn/quiz/generators/"

# Banks whose questions a generator makes (fixed questions, if any, come after).
GENERATORS = {
    "points_of_sail": "point_of_sail_gen.gd",
    "forecast": "forecast_gen.gd",
    "chart": "chart_gen.gd",
}
GEN_TITLES = {
    "points_of_sail": "Points of sail",
    "forecast": "The forecast",
}

# Texts of the generated questions (format arguments filled in by the generators).
GEN_TEXT = {
    "QZ_GEN_POS_STEM": "Which point of sail is this?",
    "QZ_GEN_POS_CLOSE_HAULED_EXPLAIN": "Close-hauled: as close to the wind as the sails will draw, about 45 degrees off it, sails pulled in tight.",
    "QZ_GEN_POS_CLOSE_REACH_EXPLAIN": "Close reach: between close-hauled and a beam reach, the wind forward of the beam, sails eased a little.",
    "QZ_GEN_POS_BEAM_REACH_EXPLAIN": "Beam reach: the wind comes across the boat at right angles, sails eased about halfway.",
    "QZ_GEN_POS_BROAD_REACH_EXPLAIN": "Broad reach: the wind comes from behind the beam over a quarter, sails eased well out.",
    "QZ_GEN_POS_RUN_EXPLAIN": "Running: the wind comes from nearly dead astern and the sails are let all the way out.",
    "QZ_GEN_WIND": "%s %s",
    "QZ_GEN_FORECAST_WIND": "What wind does the forecast give for %s?",
    "QZ_GEN_FORECAST_WIND_EXPLAIN": "The board's block for %s reads %s: the direction is where the wind blows from.",
    "QZ_GEN_FORECAST_WORST": "What is the worst weather forecast for the next 12 hours?",
    "QZ_GEN_FORECAST_WORST_EXPLAIN": "Read every block of the next 12 hours: the worst of them is %s. Plan for the worst block, not the first.",
    "QZ_GEN_CHART_BEARING": "From the red dot, what is the magnetic bearing of the ringed mark?",
    "QZ_GEN_CHART_BEARING_EXPLAIN": "Lay the plotter from the dot to the mark and read the compass rose: %s. Magnetic = true minus east variation.",
    "QZ_GEN_CHART_DISTANCE": "How far is the ringed mark from the red dot?",
    "QZ_GEN_CHART_DISTANCE_EXPLAIN": "Set the dividers on the two and read them on the latitude scale: %s (1 minute of latitude = 1 nm).",
}


def slug(text: str) -> str:
    s = re.sub(r"[^A-Za-z0-9]+", "_", text).strip("_").upper()
    return s[:48].rstrip("_")


def esc(s: str) -> str:
    return s.replace("\\", "\\\\").replace('"', '\\"')


def main() -> int:
    rows: dict[str, str] = {}
    option_keys: dict[str, str] = {}

    def add(key: str, text: str) -> str:
        if key in rows and rows[key] != text:
            raise SystemExit(f"key {key} has two texts: {rows[key]!r} / {text!r}")
        rows[key] = text
        return key

    def option_key(text: str) -> str:
        if text in option_keys:
            return option_keys[text]
        base = "QZ_OPT_" + slug(text)
        key, n = base, 2
        while key in rows:
            key, n = f"{base}_{n}", n + 1
        option_keys[text] = add(key, text)
        return key

    os.makedirs(QUIZ_DIR, exist_ok=True)
    bank_ids = list(BANKS) + [b for b in GENERATORS if b not in BANKS]
    for bank in bank_ids:
        data = BANKS.get(bank, {"title": GEN_TITLES.get(bank, bank), "questions": []})
        b = bank.upper()
        title_key = add(f"QZ_{b}_TITLE", data["title"])
        ext = [
            '[ext_resource type="Script" path="res://learn/quiz/quiz_bank.gd" id="1_bank"]',
            '[ext_resource type="Script" path="res://learn/quiz/quiz_question.gd" id="2_q"]',
        ]
        gen = GENERATORS.get(bank)
        if gen:
            ext.append(f'[ext_resource type="Script" path="{GEN_DIR}{gen}" id="3_gen"]')
        subs = []
        ids = []
        for i, q in enumerate(data["questions"]):
            qid = q["id"]
            k = f"QZ_{b}_{qid.upper()}"
            stem = add(k + "_STEM", q["stem"])
            expl = add(k + "_EXPLAIN", q["explain"])
            opts = [option_key(o) for o in q["options"]]
            kind, arg = q.get("image", ["", ""])
            tags = ", ".join(f'&"{t}"' for t in q.get("tags", []))
            sid = f"Q_{i + 1}"
            ids.append(f'SubResource("{sid}")')
            subs.append(
                "\n".join(
                    [
                        f'[sub_resource type="Resource" id="{sid}"]',
                        'script = ExtResource("2_q")',
                        f'id = &"{esc(qid)}"',
                        f"tags = Array[StringName]([{tags}])",
                        f'stem_key = "{stem}"',
                        "option_keys = Array[String]([" + ", ".join(f'"{o}"' for o in opts) + "])",
                        f'explain_key = "{expl}"',
                        f'image_kind = &"{esc(kind)}"',
                        f'image_arg = &"{esc(arg)}"',
                        f'source = "{esc(q["source"])}"',
                    ]
                )
            )
        body = [
            f'[gd_resource type="Resource" script_class="QuizBank" load_steps={len(ext) + len(subs) + 1} format=3]',
            "",
            "\n".join(ext),
            "",
        ]
        for s in subs:
            body += [s, ""]
        res = [
            "[resource]",
            'script = ExtResource("1_bank")',
            f'id = &"{bank}"',
            f'title_key = "{title_key}"',
            'questions = Array[ExtResource("2_q")]([' + ", ".join(ids) + "])",
        ]
        if gen:
            res.append('generator = ExtResource("3_gen")')
        body += res
        with open(os.path.join(QUIZ_DIR, bank + ".tres"), "w", encoding="utf-8") as f:
            f.write("\n".join(body) + "\n")
        print(f"data/quiz/{bank}.tres: {len(subs)} questions" + (" + generator" if gen else ""))
    for k, v in GEN_TEXT.items():
        add(k, v)
    with open(CSV_PATH, "w", encoding="utf-8", newline="") as f:
        w = csv.writer(f, lineterminator="\n")
        w.writerow(["keys", "en"])
        for k, v in rows.items():
            w.writerow([k, v])
    print(f"data/text/quiz_en.csv: {len(rows)} keys")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
