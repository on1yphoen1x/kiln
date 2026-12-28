#!/bin/bash
# Checks that the packaged engine starts, makes a bottle, and installs Steam.
set -euo pipefail

engine="$PWD/out/Engine"
wine="$engine/wine/bin/wine"
export WINEPREFIX="$RUNNER_TEMP/smoke-bottle"
export WINEDEBUG=-all
export WINEDLLOVERRIDES="mscoree,mshtml="

with_timeout() {
    local seconds="$1"
    shift
    perl -e 'alarm shift; exec @ARGV' "$seconds" "$@"
}

"$wine" --version
with_timeout 600 "$wine" wineboot --init
with_timeout 120 "$engine/wine/bin/wineserver" -w
test -f "$WINEPREFIX/system.reg"
echo "Bottle created"

if [ "${1:-}" = "--steam" ]; then
    curl -fsSL https://cdn.cloudflare.steamstatic.com/client/installer/SteamSetup.exe -o "$RUNNER_TEMP/SteamSetup.exe"
    with_timeout 900 "$wine" "$RUNNER_TEMP/SteamSetup.exe" /S
    with_timeout 300 "$engine/wine/bin/wineserver" -w || true
    ls "$WINEPREFIX/drive_c/Program Files (x86)/Steam"
    test -f "$WINEPREFIX/drive_c/Program Files (x86)/Steam/steam.exe"
    echo "Steam installed"
fi
