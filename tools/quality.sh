#!/usr/bin/env bash
# Quality loop (ticket 68): scenarios, behaviour metrics, renders, image checks, the Claude judge
# (Claude Code CLI, the logged-in account; no API key), baseline comparison, HTML report.
# Usage: tools/quality.sh [scenario ...] [--ticket NN] [--no-judge] [--only behaviour]
#                         [--judge-dry-run] [--reuse] [--accept]
# Exit 0 = gate passed, 1 = failed. Report: tests/quality/out/report.html
set -euo pipefail

cd "$(dirname "$0")/.."

GODOT="${GODOT:-godot}"
if ! command -v "$GODOT" >/dev/null 2>&1 && [ -x /Applications/Godot.app/Contents/MacOS/Godot ]; then
	GODOT=/Applications/Godot.app/Contents/MacOS/Godot
fi
export GODOT

VENV=tools/quality/.venv
if [ ! -x "$VENV/bin/python" ]; then
	echo "== setting up $VENV"
	python3 -m venv "$VENV"
	"$VENV/bin/pip" install -q -r tools/quality/requirements.txt
fi
if ! "$VENV/bin/python" -c "import pyloudnorm, scipy" >/dev/null 2>&1; then
	echo "== installing the audio check's packages (ticket 26)"
	"$VENV/bin/pip" install -q -r tools/quality/requirements.txt
fi

if ! command -v claude >/dev/null 2>&1; then
	echo "WARNING: Judge not run: Claude Code CLI not available (claude is not on the PATH)"
fi

"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
exec "$VENV/bin/python" tools/quality/run.py "$@"
