#!/usr/bin/env bash
# Selection rules of `tools/check.sh --changed` (ticket 81), through `tools/check.sh --explain`.
# Exit 0 when every case selects what ticket 81 section 5 says, 1 otherwise.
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
expect "hud" "SELECT full=0 triangle=0 pytest=0"
expect "hud" "SELECT lint ui/hud/hud.gd"
expect "hud" "SELECT gut tests/test_hud_layout.gd"
reject "hud" "SELECT gut tests/test_autopilot.gd"

# Boat physics: the races and the physics tests.
explain sim/boat_physics.gd
expect "physics" "SELECT full=0 triangle=1 pytest=0"
expect "physics" "SELECT gut tests/test_boat_physics.gd"
expect "physics" "SELECT lint sim/boat_physics.gd"

# The boat config resource: races and the tests that load it, nothing to lint.
explain data/boats/sloop32_physics.tres
expect "boat config" "SELECT full=0 triangle=1 pytest=0"
expect "boat config" "SELECT gut tests/test_boat_physics.gd"
reject "boat config" "SELECT lint .*"

# A test file alone: only that test (and lint).
explain tests/test_clock.gd
expect "test file" "SELECT full=0 triangle=0 pytest=0"
expect "test file" "SELECT gut tests/test_clock.gd"
expect "test file" "SELECT lint tests/test_clock.gd"
reject "test file" "SELECT gut tests/test_autopilot.gd"

# project.godot, addons, the check itself: full check.
for p in project.godot addons/gut/gut.gd tools/check.sh .gutconfig.json; do
	explain "$p"
	expect "$p" "SELECT full=1 triangle=0 pytest=0"
done

# Quality loop python: pytest only.
explain tools/quality/metrics.py
expect "quality" "SELECT full=0 triangle=0 pytest=1"

# Audio tools python (#30): pytest and the audio tests.
explain tools/audio/add_sound.py
expect "audio tool" "SELECT full=0 triangle=0 pytest=1"
expect "audio tool" "SELECT gut tests/test_audio.gd"

# A triangle scenario: races.
explain tests/quality/scenarios/triangle_12.tres
expect "scenario" "SELECT full=0 triangle=1 pytest=0"

# Docs only: nothing.
explain plans/issues/README.md
expect "docs" "SELECT full=0 triangle=0 pytest=0"
reject "docs" "SELECT (gut|lint) .*"

if [ $FAILS -gt 0 ]; then
	echo "$FAILS selection check(s) failed"
	exit 1
fi
echo "selection checks passed"
