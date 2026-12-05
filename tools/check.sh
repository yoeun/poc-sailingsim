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

echo "== 2b. quality loop unit tests (pytest, ticket 68)"
if [ -x tools/quality/.venv/bin/python ]; then
	tools/quality/.venv/bin/python -m pytest -q -p no:cacheprovider tools/quality/tests
else
	echo "(skipped: tools/quality/.venv is set up by the first tools/quality.sh run)"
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
# Each scene prints "<NAME> PASSED" as its last verdict and exits 0, or exits 1. Godot may abort
# on exit after a long run (libc++ recursive_mutex, engine issue); that is accepted only when the
# scene already printed its PASSED line.
for name in triangle smoke; do
	if [ -f "tests/$name.tscn" ]; then
		echo "-- tests/$name.tscn"
		set +e
		SC_OUT="$("$GODOT" --headless --path . "res://tests/$name.tscn" -- --ci 2>&1)"
		SC_RC=$?
		set -e
		echo "$SC_OUT"
		if grep -q -e "SCRIPT ERROR" -e "Parse Error" <<<"$SC_OUT"; then
			echo "CHECK FAILED: script or parse error in tests/$name.tscn"
			exit 1
		fi
		if ! grep -q -E "^[A-Z]+ PASSED$" <<<"$SC_OUT"; then
			echo "CHECK FAILED: tests/$name.tscn did not pass (exit code $SC_RC)"
			exit 1
		fi
		if [ $SC_RC -ne 0 ]; then
			if grep -q "recursive_mutex lock failed" <<<"$SC_OUT"; then
				echo "(tests/$name.tscn passed; Godot aborted on exit, known engine issue)"
			else
				echo "CHECK FAILED: tests/$name.tscn exit code $SC_RC"
				exit 1
			fi
		fi
	fi
done

echo "CHECK PASSED"
