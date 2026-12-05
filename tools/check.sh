#!/usr/bin/env bash
# Project health check: format, lint, unit tests, headless scenario tests.
set -euo pipefail

cd "$(dirname "$0")/.."

GODOT="${GODOT:-godot}"
if ! command -v "$GODOT" >/dev/null 2>&1 && [ -x /Applications/Godot.app/Contents/MacOS/Godot ]; then
	GODOT=/Applications/Godot.app/Contents/MacOS/Godot
fi

mapfile_gd() {
	git ls-files --cached --others --exclude-standard '*.gd' | grep -v '^addons/' | grep -v '^poc/' || true
}
GD_FILES=()
while IFS= read -r f; do
	[ -f "$f" ] && GD_FILES+=("$f")
done < <(mapfile_gd)

echo "== 1. gdformat --check"
if [ ${#GD_FILES[@]} -gt 0 ]; then
	gdformat --check "${GD_FILES[@]}"
fi

echo "== 2. gdlint"
if [ ${#GD_FILES[@]} -gt 0 ]; then
	gdlint "${GD_FILES[@]}"
fi

echo "== 3. GUT unit tests"
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
set +e
GUT_OUT="$("$GODOT" --headless --path . -s addons/gut/gut_cmdln.gd -gconfig=.gutconfig.json -gexit 2>&1)"
GUT_RC=$?
set -e
echo "$GUT_OUT"
if [ $GUT_RC -ne 0 ]; then
	echo "CHECK FAILED: GUT exit code $GUT_RC"
	exit 1
fi
if grep -q -e "SCRIPT ERROR" -e "Parse Error" <<<"$GUT_OUT"; then
	echo "CHECK FAILED: script or parse error in GUT output"
	exit 1
fi

echo "== 4. Headless scenario tests"
for name in triangle smoke; do
	if [ -f "tests/$name.tscn" ]; then
		echo "-- tests/$name.tscn"
		"$GODOT" --headless --path . "res://tests/$name.tscn" -- --ci
	fi
done

echo "CHECK PASSED"
