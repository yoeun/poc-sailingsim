#!/usr/bin/env bash
# Project health check (#33, #93, #105): format, lint, pytest, GUT unit tests, headless scenes.
#
#   tools/check.sh [BASE]           only what the branch's changes can affect (BASE: main). The
#                                   default, and the check before every merge (#130).
#   tools/check.sh --full           everything except the lesson playthroughs. Rare: for changes
#                                   to the check itself or a Godot or GUT upgrade.
#   tools/check.sh --lessons        only the lesson playthroughs (with --full: everything).
#   tools/check.sh --jobs N         at most N Godot processes at once (env CHECK_JOBS; default
#                                   the performance cores, at most 8).
#   tools/check.sh --explain PATH.. print what the default check would select for these paths.
#
# Exit 0 with last line "CHECK PASSED" (or "CHECK PASSED (changed only)"), or exit 1 with last
# line "CHECK FAILED: <job>: <reason>". Per-job logs: tests/out/check/<job>.log. Jobs start
# longest first, by the times of earlier runs in tests/out/check_times.txt.
# The default check compares this file, tools/check_map.txt and project.godot with the merge base (#116): a new test name
# in a shard list, or a new rule for a test, selects that test; any other change the full check.
# Written for bash 3.2 (macOS /bin/bash): no associative arrays, no mapfile, no wait -n.
set -uo pipefail

cd "$(dirname "$0")/.."

GODOT="${GODOT:-godot}"
if ! command -v "$GODOT" >/dev/null 2>&1 && [ -x /Applications/Godot.app/Contents/MacOS/Godot ]; then
	GODOT=/Applications/Godot.app/Contents/MacOS/Godot
fi

OUT=tests/out/check
MAP=tools/check_map.txt
TIMES=tests/out/check_times.txt
# A class, autoload or res:// path named by more test files than this says nothing about which
# test covers a change (#130): such hub files get explicit rules in tools/check_map.txt instead.
HUB_MAX=8
# The lesson shards (#89) run with --lessons, or when the LESSONS rule matches a change; each is
# split into parts that run as separate jobs (LessonSuite.part_of).
LESSON_SHARDS="lessons_k lessons_c lessons_c13"
LESSON_PARTS_lessons_k=2
LESSON_PARTS_lessons_c=4
LESSON_PARTS_lessons_c13=1
TRIANGLE_CONDITIONS="06 12 18 23"

# GUT shards (#105). Every test file belongs in exactly one list; a file in no list runs in
# the default shard with a warning (add it to a list). Keep the shards roughly equal in time and
# shorter than triangle_06. Names are file names without .gd, found anywhere under tests/.
# The solo shard holds tests that assert on wall-clock time; it runs alone after every other job.
GUT_SHARDS="autopilot physics triangle misc ice_ferry ice_autosail ice_world big_seas boat_types
	lessons_k lessons_c lessons_c13 cast_off cast_off_n solo"
GUT_DEFAULT_SHARD=misc
GUT_SHARD_autopilot="test_autopilot test_save_game test_main_menu test_settings test_save_slots test_input_recording
	test_save_relocate test_storm_beat"
GUT_SHARD_physics="test_swell test_big_seas_region test_boat_physics test_wind_pattern test_island_flow test_waves_backends test_waves test_polars
	test_sail_coeffs test_motor test_anchor test_grounding test_hull_state test_boat_controls
	test_squalls test_wake_spray test_hull_mesh test_seabed test_wind test_sea_detail
	test_marine_life test_marine_mesh test_docking test_heave_to test_mob test_livery
	test_daysailer26 test_cruiser40 test_boatyard test_ice_drift test_ice_contact test_varied_wind_world
	test_ground_boost"
GUT_SHARD_triangle="test_triangle test_region test_island test_sky_controller test_sun test_skip_time test_tow
	test_lightning test_clock test_time_config test_geo_util test_snapshot test_weather
	test_northwest test_marks test_mark_lights test_marina test_mooring test_services test_passage
	test_lesson_runner test_time_warp test_traffic test_northern_traffic test_manual_docking test_command_wheel
	test_boat_systems test_emergencies"
GUT_SHARD_misc="test_hud_redraw test_hud_layout test_hud_overlaps test_hud_night test_event_bar
	test_fps_counter test_glyphs test_input_router test_pause_menu test_camera_rig
	test_first_person test_export test_resource_editor test_trimmer test_world_start
	test_chart_data test_shallow_alarm test_track test_nav_util test_full_chart test_forecast
	test_audio test_nav_lights test_tide test_light_char test_marina_gate test_market
	test_contracts test_hold test_save_rules test_hints test_remap test_autosave test_robustness
	test_heavy_weather test_learn_progress test_skill_checker test_learn_screens test_colregs
	test_channels test_plotting test_logbook test_fog test_quiz test_quiz_banks test_lesson_spots
	test_scale_region test_leg_planner test_route_buoys test_ice_field test_ice_stream
	test_ice_births test_ice_zone test_ice_chart test_ice_visuals test_ice_traffic"
# #89: the lesson courses played by their bots (long; one shard each).
GUT_SHARD_lessons_k="test_lessons_keelboat"
GUT_SHARD_lessons_c="test_lessons_coastal"
GUT_SHARD_lessons_c13="test_lessons_coastal_c13"
# #130: the slowest files run as jobs of their own (times from the JUnit reports, 2026-12-16).
GUT_SHARD_ice_ferry="test_ice_ferry"
GUT_SHARD_ice_autosail="test_ice_autosail"
GUT_SHARD_ice_world="test_ice_world"
GUT_SHARD_big_seas="test_big_seas_world"
GUT_SHARD_boat_types="test_boat_types test_ice_brash_smooth"
# #109: cast off from every dock and mooring under auto-sail, one region per shard (long).
GUT_SHARD_cast_off="test_auto_clear"
GUT_SHARD_cast_off_n="test_auto_clear_north"
GUT_SHARD_solo="test_seabed_real test_birds test_wind_map test_region_format test_hull_contact test_ice_perf test_controls_speed"

ncpu() { sysctl -n hw.ncpu 2>/dev/null || nproc 2>/dev/null || echo 4; }
perf_cores() { sysctl -n hw.perflevel0.physicalcpu 2>/dev/null || echo $(($(ncpu) / 2)); }

MODE=changed
LESSONS=0
BASE=main
JOBS="${CHECK_JOBS:-}"
EXPLAIN_PATHS=""
while [ $# -gt 0 ]; do
	case "$1" in
		--changed) MODE=changed ;;
		--full) MODE=full ;;
		--lessons) LESSONS=1 ;;
		--jobs)
			JOBS="${2:-}"
			shift
			;;
		--jobs=*) JOBS="${1#--jobs=}" ;;
		--explain)
			MODE=explain
			shift
			EXPLAIN_PATHS="$*"
			break
			;;
		-h | --help)
			sed -n '2,18p' "$0"
			exit 0
			;;
		-*)
			echo "unknown argument: $1"
			echo "CHECK FAILED: usage"
			exit 1
			;;
		*) BASE="$1" ;;
	esac
	shift
done
if [ -z "$JOBS" ]; then
	JOBS=$(perf_cores)
	[ "$JOBS" -gt 8 ] && JOBS=8
fi
case "$JOBS" in '' | *[!0-9]*) JOBS=1 ;; esac
[ "$JOBS" -lt 1 ] && JOBS=1

# ---------------------------------------------------------------- file lists

gd_files() {
	git ls-files --cached --others --exclude-standard '*.gd' | grep -v -e '^addons/' -e '^poc/' |
		while IFS= read -r f; do [ -f "$f" ] && echo "$f"; done
}

# Every file GUT's .gutconfig.json collects: test_*.gd anywhere under tests/.
gut_test_files() {
	find tests -name 'test_*.gd' -not -path 'tests/out/*' | sort
}

shard_list() {
	eval "printf '%s\n' \${GUT_SHARD_$1}" | tr -s ' \t' '\n\n' | grep -v '^$'
}

# Prints "shard path" for every test file given on stdin; warns for files in no shard list.
assign_shards() {
	local f base s found
	while IFS= read -r f; do
		[ -n "$f" ] || continue
		base=$(basename "$f" .gd)
		found=""
		for s in $GUT_SHARDS; do
			if shard_list "$s" | grep -qx "$base"; then
				found=$s
				break
			fi
		done
		if [ -z "$found" ]; then
			echo "WARNING: $f is in no GUT shard list in tools/check.sh; running it in shard $GUT_DEFAULT_SHARD" >&2
			found=$GUT_DEFAULT_SHARD
		fi
		echo "$found $f"
	done
}

# ---------------------------------------------------------------- changed-files selection

map_rules() {
	grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' "$MAP" | awk '{print $1 " " $2}'
}

# Prints the targets (FULL, TRIANGLE, PYTEST or a test path) the map gives one path, with the rule.
map_targets() {
	local p="$1" target re
	while read -r target re; do
		if printf '%s\n' "$p" | grep -Eq -- "$re"; then
			echo "$target $re"
		fi
	done < <(map_rules)
}

# Words a test file may use to refer to a changed path: its res:// path ("F"), and for a script
# its class_name and autoload name ("W", whole word). A deleted script is read at the merge base.
refer_words() {
	local p="$1" src cls esc
	p="${p%.uid}"
	echo "F res://$p"
	case "$p" in
		*.gd)
			if [ -f "$p" ]; then
				src=$(cat "$p")
			else
				src=$(git show "${MERGE_BASE:-HEAD}:$p" 2>/dev/null || true)
			fi
			cls=$(printf '%s\n' "$src" | sed -n 's/^class_name[[:space:]]\{1,\}\([A-Za-z0-9_]\{1,\}\).*/\1/p' | head -1)
			[ -n "$cls" ] && echo "W $cls"
			esc=$(printf '%s' "$p" | sed 's/[.\/]/\\&/g')
			sed -n 's/^\([A-Za-z0-9_]\{1,\}\)="\*\{0,1\}res:\/\/'"$esc"'"$/W \1/p' project.godot
			;;
	esac
	return 0
}

# The check's own two files (#116). Each function compares an old and a new version and prints one
# line per result: "FULL <reason>", or "<test path> <reason>". No output: nothing to run.

# tools/check.sh: only the test names inside the GUT_SHARD_* lists may differ.
check_sh_change() { # old version, new version
	gut_test_files | python3 -c '
import os, re, sys

def parse(path):
    text = open(path, encoding="utf-8").read()
    shards = {}
    def blank(m):
        names = m.group(2).split()
        if m.group(1) in shards or not all(re.fullmatch(r"\w+", n) for n in names):
            raise ValueError("odd shard list")
        shards[m.group(1)] = set(names)
        return m.group(1) + "=<names>"
    rest = re.sub(r"^(GUT_SHARD_\w+)=\"([^\"]*)\"", blank, text, flags=re.M)
    if not shards:
        raise ValueError("no shard lists")
    return rest, shards

try:
    old_rest, old = parse(sys.argv[1])
    new_rest, new = parse(sys.argv[2])
except (OSError, ValueError):
    print("FULL tools/check.sh cannot be compared with its old version")
    sys.exit()
if old_rest != new_rest:
    print("FULL tools/check.sh changed outside the shard lists")
    sys.exit()
before = set().union(*old.values())
added = set().union(*(new[s] - old[s] for s in new))
for path in sys.stdin.read().split():
    name = os.path.basename(path)[:-len(".gd")]
    if name in added:
        print(path, "moved to another shard list" if name in before else "added to a shard list")
' "$1" "$2" || echo "FULL tools/check.sh cannot be compared with its old version"
}

# tools/check_map.txt: only comments and the rules for single tests may differ.
check_map_change() { # old version, new version
	python3 -c '
import re, sys

def parse(path):
    rules = set()
    for line in open(path, encoding="utf-8"):
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        target, regex = line.split()
        if not re.fullmatch(r"FULL|TRIANGLE|PYTEST|LESSONS|tests/\S+", target):
            raise ValueError("unknown target")
        rules.add((target, regex))
    if not rules:
        raise ValueError("no rules")
    return rules

try:
    old, new = parse(sys.argv[1]), parse(sys.argv[2])
except (OSError, ValueError):
    print("FULL tools/check_map.txt cannot be compared with its old version")
    sys.exit()
if any(not target.startswith("tests/") for target, _ in old ^ new):
    print("FULL tools/check_map.txt changed a FULL, TRIANGLE, PYTEST or LESSONS rule")
    sys.exit()
for target in sorted({target for target, _ in new - old}):
    print(target, "its rule in tools/check_map.txt is new or changed")
' "$1" "$2" || echo "FULL tools/check_map.txt cannot be compared with its old version"
}

# project.godot (#130): only [rendering], [display] or [shader_globals] changed runs the tests
# below; any other section, or no old version to compare with, the full check.
project_change() {
	local old="${CHECK_OLD_PROJECT:-}" new="${CHECK_NEW_PROJECT:-project.godot}"
	if [ -z "$old" ]; then
		old="$SEL/old_project"
		if [ -z "${MERGE_BASE:-}" ] || ! git show "$MERGE_BASE:project.godot" >"$old" 2>/dev/null; then
			echo "FULL project.godot has no old version to compare with"
			return 0
		fi
	fi
	python3 - "$old" "$new" <<'PY' || echo "FULL project.godot cannot be compared with its old version"
import re, sys

def sections(path):
    out, name = {}, ""
    for line in open(path, encoding="utf-8"):
        m = re.match(r"\[(\w+)\]\s*$", line)
        if m:
            name = m.group(1)
            continue
        if line.strip() and not line.startswith(";"):
            out.setdefault(name, []).append(line.rstrip("\n"))
    return out

old, new = sections(sys.argv[1]), sections(sys.argv[2])
changed = sorted(k for k in set(old) | set(new) if old.get(k) != new.get(k))
if not changed:
    sys.exit()
if not set(changed) <= {"rendering", "display", "shader_globals"}:
    print("FULL project.godot changed [%s]" % "], [".join(changed))
    sys.exit()
why = "project.godot changed [%s] only" % "], [".join(changed)
print("tests/test_robustness.gd", why)
if "display" in changed:
    for t in ("test_hud_layout", "test_hud_overlaps", "test_hud_night", "test_hud_redraw"):
        print("tests/%s.gd %s" % (t, why))
PY
}

# Compares one of the two files with the merge base. CHECK_OLD_* and CHECK_NEW_* name other
# versions to compare; only tools/tests/test_check_select.sh sets them.
own_file_change() { # tools/check.sh or tools/check_map.txt
	local old new
	case "$1" in
		tools/check.sh) old="${CHECK_OLD_SH:-}" new="${CHECK_NEW_SH:-$1}" ;;
		*) old="${CHECK_OLD_MAP:-}" new="${CHECK_NEW_MAP:-$1}" ;;
	esac
	if [ -z "$old" ]; then
		old="$SEL/old_version"
		if [ -z "${MERGE_BASE:-}" ] || ! git show "$MERGE_BASE:$1" >"$old" 2>/dev/null; then
			echo "FULL $1 has no old version to compare with"
			return 0
		fi
	fi
	case "$1" in
		tools/check.sh) check_sh_change "$old" "$new" ;;
		*) check_map_change "$old" "$new" ;;
	esac
}

# Reads changed paths on stdin; writes the selection under directory $1 (paths, gd, tests) and
# prints why each piece was selected. Sets SEL_FULL, SEL_TRIANGLE, SEL_PYTEST, SEL_LESSONS to 1 or 0.
# The lesson playthroughs (tests/test_lessons_*) are selected only by the LESSONS rule.
select_changed() {
	SEL="$1"
	rm -rf "$SEL"
	mkdir -p "$SEL"
	: >"$SEL/paths"
	: >"$SEL/gd"
	: >"$SEL/tests"
	SEL_FULL=0
	SEL_TRIANGLE=0
	SEL_PYTEST=0
	SEL_LESSONS=0
	local p target re tests kind w t why hits n
	while IFS= read -r p; do
		[ -n "$p" ] || continue
		case "$p" in poc/* | tests/out/*) continue ;; esac
		echo "$p" >>"$SEL/paths"
	done
	sort -u -o "$SEL/paths" "$SEL/paths"
	tests=$(gut_test_files)
	while IFS= read -r p; do
		case "$p" in
			addons/*) ;;
			*.gd) [ -f "$p" ] && echo "$p" >>"$SEL/gd" ;;
		esac
		case "$p" in
			tools/check.sh | tools/check_map.txt | project.godot)
				while read -r target why; do
					if [ "$target" = FULL ]; then
						[ $SEL_FULL = 0 ] && echo "  full check: $why"
						SEL_FULL=1
					elif [ -f "$target" ] && ! grep -qx "$target" "$SEL/tests"; then
						echo "$target" >>"$SEL/tests"
						echo "  GUT $target: $why"
					fi
				done < <(if [ "$p" = project.godot ]; then project_change; else own_file_change "$p"; fi)
				;;
		esac
		while read -r target re; do
			case "$target" in
				FULL)
					[ $SEL_FULL = 0 ] && echo "  full check: $p matches $re"
					SEL_FULL=1
					;;
				TRIANGLE)
					[ $SEL_TRIANGLE = 0 ] && echo "  triangle races: $p matches $re"
					SEL_TRIANGLE=1
					;;
				PYTEST)
					[ $SEL_PYTEST = 0 ] && echo "  pytest: $p matches $re"
					SEL_PYTEST=1
					;;
				LESSONS)
					[ $SEL_LESSONS = 0 ] && echo "  lesson playthroughs: $p matches $re"
					SEL_LESSONS=1
					;;
				*)
					if [ -f "$target" ] && ! grep -qx "$target" "$SEL/tests"; then
						echo "$target" >>"$SEL/tests"
						echo "  GUT $target: $p matches $re"
					fi
					;;
			esac
		done < <(map_targets "$p")
		if printf '%s\n' "$tests" | grep -qx -- "$p" && ! grep -qx -- "$p" "$SEL/tests"; then
			echo "$p" >>"$SEL/tests"
			echo "  GUT $p: changed"
		fi
		while read -r kind w; do
			hits=""
			for t in $tests; do
				[ "$t" = "$p" ] && continue
				if [ "$kind" = W ]; then
					grep -qw -- "$w" "$t" || continue
				else
					grep -qF -- "$w" "$t" || continue
				fi
				hits="$hits $t"
			done
			n=$(printf '%s\n' $hits | grep -c .)
			if [ "$n" -gt "$HUB_MAX" ]; then
				echo "  ($n test files name $w: its rules in $MAP decide)"
				continue
			fi
			for t in $hits; do
				grep -qx "$t" "$SEL/tests" && continue
				echo "$t" >>"$SEL/tests"
				echo "  GUT $t: refers to $w ($p)"
			done
		done < <(refer_words "$p")
	done <"$SEL/paths"
	grep -v '^tests/test_lessons_' "$SEL/tests" >"$SEL/tests.tmp"
	mv "$SEL/tests.tmp" "$SEL/tests"
	if [ $SEL_LESSONS = 1 ]; then
		gut_test_files | grep '^tests/test_lessons_' >>"$SEL/tests"
	fi
	if [ -s "$SEL/gd" ]; then
		echo "  gdformat, gdlint: $(grep -c . "$SEL/gd" | tr -d ' ') changed .gd file(s)"
	fi
	return 0
}

changed_paths() {
	MERGE_BASE=$(git merge-base "$BASE" HEAD) || return 1
	{
		git diff --name-only --no-renames "$MERGE_BASE"
		git ls-files --others --exclude-standard
	} | sort -u
}

known_issue_conditions() {
	local c
	for c in $TRIANGLE_CONDITIONS; do
		if grep -Eq '^known_issue = ".+"' "tests/quality/scenarios/triangle_$c.tres" 2>/dev/null; then
			echo "$c"
		fi
	done
}

if [ "$MODE" = explain ]; then
	MERGE_BASE=$(git merge-base "$BASE" HEAD 2>/dev/null) || MERGE_BASE=""
	mkdir -p "$OUT"
	# shellcheck disable=SC2086
	printf '%s\n' $EXPLAIN_PATHS >"$OUT/explain_paths.txt"
	select_changed "$OUT/explain" <"$OUT/explain_paths.txt"
	echo "SELECT full=$SEL_FULL triangle=$SEL_TRIANGLE pytest=$SEL_PYTEST lessons=$SEL_LESSONS"
	sort "$OUT/explain/tests" | sed 's/^/SELECT gut /'
	sort "$OUT/explain/gd" | sed 's/^/SELECT lint /'
	exit 0
fi

# ---------------------------------------------------------------- job table

# Parallel arrays (bash 3.2). TYPE: plain (exit code), gut (GUT rules), scene (PASSED-line rules).
J_NAME=()
J_TYPE=()
J_GODOT=()
J_CMD=()
J_SOLO=()
add_job() { # name type godot(0/1) command [solo(0/1)]
	J_SOLO+=("${5:-0}")
	J_NAME+=("$1")
	J_TYPE+=("$2")
	J_GODOT+=("$3")
	J_CMD+=("$4")
}

add_triangle_job() {
	add_job "triangle_$1" scene 1 "\"\$GODOT\" --headless --path . res://tests/triangle.tscn -- --ci --condition=$1"
}

add_gut_job() { # job name, file with test paths, [command prefix, e.g. LESSON_PART=1/2], [extra GUT args]
	local cfg="$OUT/gut_$1.json"
	python3 - "$2" "$cfg" <<'PY' || return 1
import json, sys
cfg = json.load(open(".gutconfig.json"))
cfg["dirs"] = []
cfg["tests"] = ["res://" + l.strip() for l in open(sys.argv[1]) if l.strip()]
json.dump(cfg, open(sys.argv[2], "w"))
PY
	local solo=0
	[ "$1" = solo ] && solo=1
	add_job "gut_$1" gut 1 "${3:-}\"\$GODOT\" --headless --path . -s addons/gut/gut_cmdln.gd -gconfig=res://$cfg -gexit -gjunit_xml_file=res://$OUT/gut_$1.xml ${4:-}" $solo
}

add_gut_shards() { # file with "shard path" lines
	local s
	for s in $GUT_SHARDS; do
		awk -v s="$s" '$1 == s {print $2}' "$1" >"$OUT/shard_$s.txt"
		[ -s "$OUT/shard_$s.txt" ] || continue
		case " $LESSON_SHARDS :$s" in
			*" $s "*:*)
				local k n
				n=$(eval echo "\${LESSON_PARTS_$s:-1}")
				for ((k = 1; k <= n; k++)); do
					add_gut_job "${s}_$k" "$OUT/shard_$s.txt" "LESSON_PART=$k/$n " || gut_config_failed "$s"
				done
				;;
			*:cast_off)
				# The two halves of test_auto_clear (docks, moorings) run as two jobs.
				add_gut_job cast_off_docks "$OUT/shard_$s.txt" "" "-gunit_test_name=every_dock" ||
					gut_config_failed "$s"
				add_gut_job cast_off_moorings "$OUT/shard_$s.txt" "" "-gunit_test_name=every_mooring" ||
					gut_config_failed "$s"
				;;
			*) add_gut_job "$s" "$OUT/shard_$s.txt" || gut_config_failed "$s" ;;
		esac
	done
}

gut_config_failed() {
	echo "CHECK FAILED: gut_$1: cannot write its GUT config"
	exit 1
}

# Puts the job table in start order: plain jobs first, then the Godot jobs longest first by
# their last recorded time (tests/out/check_times.txt; unknown jobs count as long, in table order).
order_jobs() {
	local i order idx
	order=$(for ((i = 0; i < N; i++)); do
		t=$(awk -v n="${J_NAME[$i]}" '$1 == n {print $2}' "$TIMES" 2>/dev/null | tail -1)
		echo "${J_GODOT[$i]} ${t:-100000} $i"
	done | sort -k1,1n -k2,2nr -k3,3n | awk '{print $3}')
	local n2=() t2=() g2=() c2=() s2=()
	for idx in $order; do
		n2+=("${J_NAME[$idx]}")
		t2+=("${J_TYPE[$idx]}")
		g2+=("${J_GODOT[$idx]}")
		c2+=("${J_CMD[$idx]}")
		s2+=("${J_SOLO[$idx]}")
	done
	J_NAME=("${n2[@]}")
	J_TYPE=("${t2[@]}")
	J_GODOT=("${g2[@]}")
	J_CMD=("${c2[@]}")
	J_SOLO=("${s2[@]}")
}

# Keeps each finished job's time for the next run's order.
save_times() {
	local i tmp="$TIMES.tmp"
	mkdir -p "$(dirname "$TIMES")"
	touch "$TIMES"
	cp "$TIMES" "$tmp"
	for ((i = 0; i < N; i++)); do
		[ -f "$OUT/${J_NAME[$i]}.time" ] && echo "${J_NAME[$i]} $(cat "$OUT/${J_NAME[$i]}.time")" >>"$tmp"
	done
	# Last line per job wins.
	awk '{t[$1] = $2} END {for (n in t) print n, t[n]}' "$tmp" | sort >"$TIMES"
	rm -f "$tmp"
}

add_lint_jobs() { # file with .gd paths
	[ -s "$1" ] || return 0
	add_job gdformat plain 0 "xargs gdformat --check <$1"
	add_job gdlint plain 0 "xargs gdlint <$1"
}

# #31: no old ticket numbers anywhere (stdlib Python only, so it runs without the venvs).
add_guard_job() {
	add_job no_ticket_numbers plain 0 "python3 tools/tests/test_no_ticket_numbers.py"
}

add_pytest_job() {
	if [ -x tools/quality/.venv/bin/python ]; then
		add_job pytest plain 0 "tools/quality/.venv/bin/python -m pytest -q -p no:cacheprovider tools/quality/tests"
	else
		echo "(pytest skipped: tools/quality/.venv is set up by the first tools/quality.sh run)"
	fi
	# #30: the audio tools (add_sound.py) have their own venv (tools/audio/requirements.txt).
	if [ -x tools/audio/.venv/bin/python ]; then
		add_job pytest_audio plain 0 "tools/audio/.venv/bin/python -m pytest -q -p no:cacheprovider tools/audio/tests"
	else
		echo "(audio pytest skipped: python3 -m venv tools/audio/.venv && tools/audio/.venv/bin/pip install -r tools/audio/requirements.txt)"
	fi
}

T_START=$(date +%s)
rm -rf "$OUT"
mkdir -p "$OUT"
touch "$OUT/.gdignore"

if [ "$MODE" = changed ] && [ $LESSONS = 1 ]; then
	MODE=lessons
fi
if [ "$MODE" = changed ]; then
	if ! changed_paths >"$OUT/changed.txt"; then
		echo "CHECK FAILED: no merge base with $BASE"
		exit 1
	fi
	echo "== changed since $(git rev-parse --short "$MERGE_BASE") ($BASE): $(grep -c . "$OUT/changed.txt" | tr -d ' ') path(s)"
	select_changed "$OUT/sel" <"$OUT/changed.txt"
	if [ $SEL_FULL = 1 ]; then
		echo "== falling back to the full check"
		MODE=full
	fi
fi

if [ "$MODE" = full ]; then
	gd_files >"$OUT/gd.txt"
	add_lint_jobs "$OUT/gd.txt"
	add_pytest_job
	add_job select_tests plain 0 "bash tools/tests/test_check_select.sh"
	add_guard_job
	if [ $LESSONS = 1 ]; then
		gut_test_files | assign_shards >"$OUT/shards.txt"
	else
		gut_test_files | grep -v '^tests/test_lessons_' | assign_shards >"$OUT/shards.txt"
	fi
	for c in $TRIANGLE_CONDITIONS; do
		add_triangle_job "$c"
	done
	add_gut_shards "$OUT/shards.txt"
	[ -f tests/smoke.tscn ] && add_job smoke scene 1 "\"\$GODOT\" --headless --path . res://tests/smoke.tscn -- --ci"
elif [ "$MODE" = lessons ]; then
	gut_test_files | grep '^tests/test_lessons_' | assign_shards >"$OUT/shards.txt"
	add_gut_shards "$OUT/shards.txt"
else
	add_lint_jobs "$OUT/sel/gd"
	add_guard_job
	[ $SEL_PYTEST = 1 ] && add_pytest_job
	if [ $SEL_TRIANGLE = 1 ]; then
		skip=" $(known_issue_conditions | tr '\n' ' ')"
		for c in $TRIANGLE_CONDITIONS; do
			case "$skip" in
				*" $c "*) echo "  triangle_$c skipped: known issue (--full runs it)" ;;
				*) add_triangle_job "$c" ;;
			esac
		done
	else
		echo "  triangle races skipped: no sailing path changed"
	fi
	if [ -s "$OUT/sel/tests" ]; then
		sort "$OUT/sel/tests" | assign_shards >"$OUT/shards.txt"
		add_gut_shards "$OUT/shards.txt"
	else
		echo "  GUT skipped: no test file selected"
	fi
	[ -s "$OUT/sel/gd" ] || echo "  gdformat, gdlint skipped: no .gd file changed"
	[ $SEL_PYTEST = 1 ] || echo "  pytest skipped: no quality loop or audio tool file changed"
fi

N=${#J_NAME[@]}
[ "$N" -gt 0 ] && order_jobs
if [ "$N" -eq 0 ]; then
	echo "Nothing to run."
	echo "CHECK PASSED (changed only)"
	exit 0
fi

# ---------------------------------------------------------------- run

NEED_GODOT=0
for ((i = 0; i < N; i++)); do
	[ "${J_GODOT[$i]}" = 1 ] && NEED_GODOT=1
done
if [ $NEED_GODOT = 1 ]; then
	echo "== godot --import"
	t_import=$(date +%s)
	"$GODOT" --headless --path . --import >"$OUT/import.log" 2>&1 || true
	echo "   ($(($(date +%s) - t_import)) s)"
fi

echo "== running $N job(s), at most $JOBS Godot process(es) at once ($(($(date +%s) - T_START)) s of setup)"
export GODOT
J_PID=()
J_STATE=() # pending, running, done
for ((i = 0; i < N; i++)); do
	J_PID+=("")
	J_STATE+=(pending)
done

launch() {
	local i=$1 name="${J_NAME[$1]}"
	(
		start=$(date +%s)
		eval "${J_CMD[$i]}" >"$OUT/$name.log" 2>&1
		rc=$?
		echo $(($(date +%s) - start)) >"$OUT/$name.time"
		echo "$rc" >"$OUT/$name.rc"
	) &
	J_PID[i]=$!
	J_STATE[i]=running
}

kill_all() {
	local i
	for ((i = 0; i < N; i++)); do
		if [ "${J_STATE[$i]}" = running ]; then
			pkill -TERM -P "${J_PID[$i]}" 2>/dev/null
			kill "${J_PID[$i]}" 2>/dev/null
		fi
	done
	wait 2>/dev/null
}
trap 'kill_all; echo "CHECK FAILED: interrupted"; exit 1' INT TERM

ESC=$(printf '\033')
# Echoes nothing when the job passed, or the reason it failed. Same rules as the serial check.
verdict() {
	local i=$1 name="${J_NAME[$1]}" rc log
	rc=$(cat "$OUT/$name.rc")
	log="$OUT/$name.log"
	sed -i '' "s/$ESC\[[0-9;]*m//g" "$log" 2>/dev/null || sed -i "s/$ESC\[[0-9;]*m//g" "$log"
	case "${J_TYPE[$i]}" in
		plain)
			[ "$rc" -ne 0 ] && echo "exit code $rc"
			;;
		gut)
			if [ "$rc" -ne 0 ]; then
				echo "GUT exit code $rc"
			elif grep -q -e "SCRIPT ERROR" -e "Parse Error" "$log"; then
				echo "script or parse error in GUT output"
			elif ! grep -q "^Totals" "$log"; then
				echo "no GUT totals in the output"
			fi
			;;
		scene)
			# Godot may abort on exit after a long run (libc++ recursive_mutex, engine issue);
			# accepted only when the scene already printed its PASSED line.
			if grep -q -e "SCRIPT ERROR" -e "Parse Error" "$log"; then
				echo "script or parse error"
			elif ! grep -q -E "^[A-Z]+ PASSED$" "$log"; then
				echo "did not pass (exit code $rc)"
			elif [ "$rc" -ne 0 ] && ! grep -q "recursive_mutex lock failed" "$log"; then
				echo "exit code $rc"
			fi
			;;
	esac
	return 0
}

T0=$(date +%s)
FAILED=""
REASON=""
while :; do
	running_godot=0
	running=0
	left=0
	others_left=0
	for ((i = 0; i < N; i++)); do
		if [ "${J_STATE[$i]}" = running ]; then
			if [ -f "$OUT/${J_NAME[$i]}.rc" ]; then
				wait "${J_PID[$i]}" 2>/dev/null
				J_STATE[i]=done
				REASON=$(verdict "$i")
				t=$(cat "$OUT/${J_NAME[$i]}.time")
				if [ -n "$REASON" ]; then
					FAILED=$i
					printf '  FAIL %-18s %4s s  %s\n' "${J_NAME[$i]}" "$t" "$REASON"
					break 2
				fi
				printf '  ok   %-18s %4s s\n' "${J_NAME[$i]}" "$t"
			else
				running=$((running + 1))
				[ "${J_GODOT[$i]}" = 1 ] && running_godot=$((running_godot + 1))
			fi
		fi
		if [ "${J_STATE[$i]}" != done ]; then
			left=$((left + 1))
			[ "${J_SOLO[$i]}" = 0 ] && others_left=$((others_left + 1))
		fi
	done
	[ $left -eq 0 ] && break
	for ((i = 0; i < N; i++)); do
		[ "${J_STATE[$i]}" = pending ] || continue
		if [ "${J_SOLO[$i]}" = 1 ]; then
			# Alone: after every other job, one at a time.
			if [ $others_left -eq 0 ] && [ $running -eq 0 ]; then
				launch "$i"
				running=1
			fi
		elif [ "${J_GODOT[$i]}" = 0 ]; then
			launch "$i"
		elif [ $running_godot -lt "$JOBS" ]; then
			launch "$i"
			running_godot=$((running_godot + 1))
		fi
	done
	sleep 1
done

save_times
if [ -n "$FAILED" ]; then
	kill_all
	name="${J_NAME[$FAILED]}"
	echo "== $name log ($OUT/$name.log)"
	cat "$OUT/$name.log"
	echo "CHECK FAILED: $name: $REASON"
	exit 1
fi

# ---------------------------------------------------------------- summary

for ((i = 0; i < N; i++)); do
	case "${J_NAME[$i]}" in
		triangle_*) grep -E -e '^triangle_[0-9]+:' -e '^  (FAIL|KNOWN ISSUE|NOTE) ' "$OUT/${J_NAME[$i]}.log" ;;
	esac
done
gut_logs=$(ls "$OUT"/gut_*.log 2>/dev/null)
if [ -n "$gut_logs" ]; then
	# shellcheck disable=SC2086
	awk '
		/^Scripts / {s += $NF}
		/^Tests / {t += $NF}
		/^Passing Tests / {p += $NF}
		/^Failing Tests / {f += $NF}
		/^Risky\/Pending / {r += $NF}
		/^Asserts / {a += $NF}
		END {printf "GUT totals: %d scripts, %d tests, %d passing, %d failing, %d risky/pending, %d asserts\n", s, t, p, f, r, a}
	' $gut_logs
fi
echo "== all $N job(s) passed in $(($(date +%s) - T0)) s (logs in $OUT/)"
case "$MODE" in
	changed) echo "CHECK PASSED (changed only)" ;;
	lessons) echo "CHECK PASSED (lessons only)" ;;
	*) echo "CHECK PASSED" ;;
esac
