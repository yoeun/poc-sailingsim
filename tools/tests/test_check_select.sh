#!/usr/bin/env bash
# Selection rules of `tools/check.sh --changed` (#105), through `tools/check.sh --explain`.
# Exit 0 when every case selects what #105 section 5 says, 1 otherwise.
set -uo pipefail

cd "$(dirname "$0")/../.."

FAILS=0
OUTPUT=""

explain() {
	OUTPUT=$(tools/check.sh --explain "$@" 2>&1)
}

expect() { # description, grep -x pattern that must be in the output
	if ! printf '%s\n' "$OUTPUT" | grep -qx -- "$2"; then
		echo "FAIL $1: no line '$2' in:"
		printf '%s\n' "$OUTPUT" | sed 's/^/    /'
		FAILS=$((FAILS + 1))
	fi
}

reject() { # description, grep -x pattern that must not be in the output
	if printf '%s\n' "$OUTPUT" | grep -qx -- "$2"; then
		echo "FAIL $1: unexpected line '$2'"
		FAILS=$((FAILS + 1))
	fi
}

# A HUD script: lint it, run the HUD tests, no triangle races, no full check.
explain ui/hud/hud.gd
expect "hud" "SELECT full=0 triangle=0 pytest=0 lessons=0"
expect "hud" "SELECT lint ui/hud/hud.gd"
expect "hud" "SELECT gut tests/test_hud_layout.gd"
reject "hud" "SELECT gut tests/test_autopilot.gd"

# Boat physics: the races and the physics tests.
explain sim/boat_physics.gd
expect "physics" "SELECT full=0 triangle=1 pytest=0 lessons=0"
expect "physics" "SELECT gut tests/test_boat_physics.gd"
expect "physics" "SELECT lint sim/boat_physics.gd"

# The boat config resource: races and the tests that load it, nothing to lint.
explain data/boats/sloop32_physics.tres
expect "boat config" "SELECT full=0 triangle=1 pytest=0 lessons=0"
expect "boat config" "SELECT gut tests/test_boat_physics.gd"
reject "boat config" "SELECT lint .*"

# A test file alone: only that test (and lint).
explain tests/test_clock.gd
expect "test file" "SELECT full=0 triangle=0 pytest=0 lessons=0"
expect "test file" "SELECT gut tests/test_clock.gd"
expect "test file" "SELECT lint tests/test_clock.gd"
reject "test file" "SELECT gut tests/test_autopilot.gd"

# addons, GUT's config: full check.
for p in addons/gut/gut.gd .gutconfig.json; do
	explain "$p"
	expect "$p" "SELECT full=1 triangle=0 pytest=0 lessons=0"
done

# Quality loop python: pytest only.
explain tools/quality/metrics.py
expect "quality" "SELECT full=0 triangle=0 pytest=1 lessons=0"

# Audio tools python (#30): pytest and the audio tests.
explain tools/audio/add_sound.py
expect "audio tool" "SELECT full=0 triangle=0 pytest=1 lessons=0"
expect "audio tool" "SELECT gut tests/test_audio.gd"

# A triangle scenario: races.
explain tests/quality/scenarios/triangle_12.tres
expect "scenario" "SELECT full=0 triangle=1 pytest=0 lessons=0"

# #130: no selection by a name that many tests mention; hub files have their own rules.
explain world/sky/sky_controller.gd
expect "sky" "SELECT full=0 triangle=0 pytest=0 lessons=0"
expect "sky" "SELECT gut tests/test_sky_controller.gd"
explain world/island/rocky_fir_builder.gd
reject "scenery" "SELECT gut tests/test_auto_clear.gd"
reject "scenery" "SELECT gut tests/test_auto_clear_north.gd"
explain world/island/dock_builder.gd
expect "dock builder" "SELECT gut tests/test_auto_clear.gd"
expect "dock builder" "SELECT gut tests/test_auto_clear_north.gd"
explain ui/menus/pause_menu.gd
expect "pause menu" "SELECT full=0 triangle=0 pytest=0 lessons=0"
expect "pause menu" "SELECT gut tests/test_pause_menu.gd"
if [ "$(printf '%s\n' "$OUTPUT" | grep -c '^SELECT gut ')" -gt 6 ]; then
	echo "FAIL pause menu: more than 6 test files"
	FAILS=$((FAILS + 1))
fi
explain data/weather/stormy.tres
for t in weather squalls storm_beat; do
	expect "weather data" "SELECT gut tests/test_$t.gd"
done
explain world/weather/squalls.gd
expect "squalls" "SELECT gut tests/test_storm_beat.gd"
explain sim/boat_physics.gd
for t in boat_physics motor manual_docking triangle; do
	expect "physics hub" "SELECT gut tests/test_$t.gd"
done
reject "physics hub" "SELECT gut tests/test_hud_layout.gd"
reject "physics hub" "SELECT gut tests/test_lessons_.*"
explain learn/lesson_data.gd
expect "lesson code" "SELECT full=0 triangle=0 pytest=0 lessons=1"
expect "lesson code" "SELECT gut tests/test_lesson_runner.gd"
expect "lesson code" "SELECT gut tests/test_lessons_keelboat.gd"
explain autoload/learn_progress.gd
expect "learn progress" "SELECT full=0 triangle=0 pytest=0 lessons=0"
expect "learn progress" "SELECT gut tests/test_learn_progress.gd"

# Docs only: nothing.
explain docs/building.md
expect "docs" "SELECT full=0 triangle=0 pytest=0 lessons=0"
reject "docs" "SELECT (gut|lint) .*"

# ---- The check's own two files (#116): compared with their old version, not always a full check.
# Old and new versions are made from the current files, so no case depends on the git history.

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
NONE="SELECT full=0 triangle=0 pytest=0 lessons=0"
FULL="SELECT full=1 triangle=0 pytest=0 lessons=0"

edited() { # source file, sed script, output name: an edited copy that must differ from the source
	sed -e "$2" "$1" >"$TMP/$3"
	if cmp -s "$1" "$TMP/$3"; then
		echo "FAIL test setup: '$2' changes nothing in $1"
		FAILS=$((FAILS + 1))
	fi
}

explain_sh() { # old version, new version
	OUTPUT=$(CHECK_OLD_SH="$1" CHECK_NEW_SH="$2" tools/check.sh --explain tools/check.sh 2>&1)
}

explain_map() { # old version, new version
	OUTPUT=$(CHECK_OLD_MAP="$1" CHECK_NEW_MAP="$2" tools/check.sh --explain tools/check_map.txt 2>&1)
}

only_gut() { # description, the one test file that must be selected
	expect "$1" "$NONE"
	expect "$1" "SELECT gut $2"
	if [ "$(printf '%s\n' "$OUTPUT" | grep -c '^SELECT gut ')" != 1 ]; then
		echo "FAIL $1: more than one test selected"
		FAILS=$((FAILS + 1))
	fi
}

nothing() { # description
	expect "$1" "$NONE"
	reject "$1" "SELECT gut .*"
}

SH=tools/check.sh
RULES=tools/check_map.txt
edited $SH 's/ test_clock / /' sh_without
edited "$TMP/sh_without" 's/^GUT_SHARD_misc="/&test_clock /' sh_moved
edited $SH 's/ test_clock /  test_clock\
		/' sh_wrapped
edited $SH 's/^OUT=.*/OUT=tests\/out\/other/' sh_logic
edited "$TMP/sh_without" 's/^OUT=.*/OUT=tests\/out\/other/' sh_both
edited $SH 's/^GUT_SHARDS="/&extra /' sh_shards
edited $SH 's/^GUT_SHARD_misc="/&$(date) /' sh_code_in_list

explain_sh "$TMP/sh_without" $SH
only_gut "shard name added" tests/test_clock.gd
expect "shard name added" "  GUT tests/test_clock.gd: added to a shard list"
explain_sh $SH "$TMP/sh_moved"
only_gut "shard name moved" tests/test_clock.gd
explain_sh $SH "$TMP/sh_without"
nothing "shard name removed"
explain_sh $SH "$TMP/sh_wrapped"
nothing "shard list rewrapped"
explain_sh $SH "$TMP/sh_logic"
expect "check logic" "$FULL"
expect "check logic" "  full check: tools/check.sh changed outside the shard lists"
for v in sh_both sh_shards sh_code_in_list missing; do
	explain_sh $SH "$TMP/$v"
	expect "new check.sh: $v" "$FULL"
done
explain_sh "$TMP/missing" $SH
expect "old check.sh missing" "$FULL"

edited $RULES '/^tests\/test_audio\.gd /d' map_without
edited $RULES 's/^\(tests\/test_audio\.gd .*\)(audio/\1(sounds|audio/' map_regex
edited $RULES 's/^# One rule per line/# A rule per line/' map_comment
edited $RULES 's/^PYTEST .*quality\/$/&\
TRIANGLE  ^new_folder\//' map_triangle
edited $RULES '/^FULL .*addons/d' map_no_full
edited $RULES 's/^tests\/test_audio\.gd .*/tests\/test_audio.gd/' map_broken

explain_map "$TMP/map_without" $RULES
only_gut "map rule added" tests/test_audio.gd
explain_map $RULES "$TMP/map_regex"
only_gut "map regex changed" tests/test_audio.gd
explain_map $RULES "$TMP/map_without"
nothing "map test rule removed"
explain_map $RULES "$TMP/map_comment"
nothing "map comment"
for v in map_triangle map_no_full map_broken missing; do
	explain_map $RULES "$TMP/$v"
	expect "new check_map.txt: $v" "$FULL"
done
explain_map "$TMP/missing" $RULES
expect "old check_map.txt missing" "$FULL"

# #130: project.godot is compared by section with its old version.
explain_project() { # new version
	OUTPUT=$(CHECK_OLD_PROJECT=project.godot CHECK_NEW_PROJECT="$1" tools/check.sh --explain project.godot 2>&1)
}
python3 - project.godot "$TMP/proj_render" "$TMP/proj_physics" <<'PY'
import sys
s = open(sys.argv[1]).read()
open(sys.argv[2], "w").write(s.replace("[rendering]\n", "[rendering]\n\nextra/test_setting=1\n", 1))
open(sys.argv[3], "w").write(s.replace("[physics]\n", "[physics]\n\nextra/test_setting=1\n", 1))
PY
explain_project "$TMP/proj_render"
expect "project rendering" "$NONE"
expect "project rendering" "SELECT gut tests/test_robustness.gd"
explain_project "$TMP/proj_physics"
expect "project physics" "$FULL"
explain_project project.godot
expect "project unchanged" "$NONE"

if [ $FAILS -gt 0 ]; then
	echo "$FAILS selection check(s) failed"
	exit 1
fi
echo "selection checks passed"
