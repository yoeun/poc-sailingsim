#!/usr/bin/env bash
# Steam Deck launcher (ticket 31). Add this file to Steam as a non-Steam game. It lets SDL see
# Steam Input's virtual gamepad (so the Deck controls arrive as a standard gamepad) and runs
# the game binary that sits next to it.
cd "$(dirname "$0")" || exit 1
export SDL_GAMECONTROLLER_ALLOW_STEAM_VIRTUAL_GAMEPAD=1
exec ./sloop32.x86_64 "$@"
