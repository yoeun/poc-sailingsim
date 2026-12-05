#!/usr/bin/env bash
# Export builds (ticket 31): Steam Deck (Linux x86_64) into build/deck/, macOS universal into
# build/mac/. Runs tools/check.sh first and refuses to export if it fails. No upload, no network.
#
# Usage: tools/export.sh [--skip-checks]
#   --skip-checks  do not run tools/check.sh first (export straight away; run it yourself before
#                  merging or shipping)
set -euo pipefail

usage() {
	echo "Usage: tools/export.sh [--skip-checks]"
	echo "  --skip-checks  skip tools/check.sh and export straight away"
}

SKIP_CHECKS=0
for arg in "$@"; do
	case "$arg" in
	--skip-checks) SKIP_CHECKS=1 ;;
	-h | --help)
		usage
		exit 0
		;;
	*)
		echo "Unknown option: $arg"
		usage
		exit 2
		;;
	esac
done

cd "$(dirname "$0")/.."

GODOT="${GODOT:-godot}"
if ! command -v "$GODOT" >/dev/null 2>&1 && [ -x /Applications/Godot.app/Contents/MacOS/Godot ]; then
	GODOT=/Applications/Godot.app/Contents/MacOS/Godot
fi

# 1. Export templates for this exact Godot version must be installed.
VERSION_FULL="$("$GODOT" --version | tr -d '\r' | tail -n 1)"
TEMPLATE_VERSION="$(cut -d. -f1-4 <<<"$VERSION_FULL")" # e.g. 4.7.2.stable
case "$(uname -s)" in
Darwin) TEMPLATE_ROOT="$HOME/Library/Application Support/Godot/export_templates" ;;
*) TEMPLATE_ROOT="${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates" ;;
esac
TEMPLATE_DIR="$TEMPLATE_ROOT/$TEMPLATE_VERSION"
for t in linux_release.x86_64 macos.zip; do
	if [ ! -f "$TEMPLATE_DIR/$t" ]; then
		echo "EXPORT FAILED: Godot export templates $TEMPLATE_VERSION are not installed"
		echo "  (missing $TEMPLATE_DIR/$t)."
		echo "  Install them once: open the Godot editor, Editor > Manage Export Templates > Download"
		echo "  and Install, or download the $TEMPLATE_VERSION .tpz from the official Godot download"
		echo "  page and use Manage Export Templates > Install from File."
		exit 1
	fi
done

# 2. The project must pass its checks.
if [ "$SKIP_CHECKS" -eq 1 ]; then
	echo "== checks skipped (--skip-checks): tools/check.sh was not run"
elif ! tools/check.sh; then
	echo "EXPORT FAILED: tools/check.sh failed; not exporting"
	exit 1
fi

# 3. Version string shown in the main menu's corner.
# Written only for the export and restored afterwards, so the tracked file never shows as changed.
COMMITS="$(git rev-list --count HEAD)"
VERSION_BACKUP="$(mktemp)"
cp data/version.txt "$VERSION_BACKUP"
trap 'cp "$VERSION_BACKUP" data/version.txt; rm -f "$VERSION_BACKUP"' EXIT
echo "0.1.$COMMITS" >data/version.txt
echo "== version 0.1.$COMMITS"

# 4. Export both presets.
mkdir -p build/deck build/mac
touch build/.gdignore
rm -rf build/deck/* build/mac/*

export_preset() {
	local preset="$1" out="$2"
	local log
	echo "== export \"$preset\" -> $out"
	set +e
	log="$("$GODOT" --headless --path . --export-release "$preset" "$out" 2>&1)"
	local rc=$?
	set -e
	echo "$log"
	if [ $rc -ne 0 ] || [ ! -s "$out" ] || grep -q -e "SCRIPT ERROR" -e "Parse Error" <<<"$log"; then
		echo "EXPORT FAILED: \"$preset\" (exit code $rc)"
		exit 1
	fi
}

export_preset "Steam Deck (Linux x86_64)" "build/deck/sloop32.x86_64"
cp tools/deck/launch.sh build/deck/launch.sh
chmod +x build/deck/launch.sh build/deck/sloop32.x86_64
cp tools/deck/install_on_deck.md tools/deck/steam_input_template.vdf build/deck/

export_preset "macOS (universal)" "build/mac/Sloop 32.zip"

# 5. Outputs and sizes (each must stay under 400 MB).
echo "== outputs"
LIMIT_KB=$((400 * 1024))
for out in build/deck/sloop32.x86_64 "build/mac/Sloop 32.zip"; do
	kb="$(du -k "$out" | cut -f1)"
	echo "$out  $(du -h "$out" | cut -f1)"
	if [ "$kb" -ge "$LIMIT_KB" ]; then
		echo "EXPORT FAILED: $out is over 400 MB"
		exit 1
	fi
done
echo "EXPORT PASSED"
