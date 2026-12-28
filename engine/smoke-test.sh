#!/bin/bash
# Checks that the packaged engine starts, makes a bottle, and installs Steam.
set -euo pipefail

engine="$PWD/out/Engine"
wine="$engine/wine/bin/wine"
export WINEPREFIX="$RUNNER_TEMP/smoke-bottle"
export WINEDEBUG=-all
export WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d"
mkdir -p "$PWD/out/screens"

with_timeout() {
    local seconds="$1"
    shift
    perl -e 'alarm shift; exec @ARGV' "$seconds" "$@"
}

"$wine" --version
if [ ! -f "$WINEPREFIX/system.reg" ]; then
    with_timeout 600 "$wine" wineboot --init
    with_timeout 120 "$engine/wine/bin/wineserver" -w
fi
test -f "$WINEPREFIX/system.reg"
echo "Bottle created"

if [ "${1:-}" = "--steam" ]; then
    steam="$WINEPREFIX/drive_c/Program Files (x86)/Steam"
    curl -fsSL https://cdn.cloudflare.steamstatic.com/client/installer/SteamSetup.exe -o "$RUNNER_TEMP/SteamSetup.exe"
    "$wine" "$RUNNER_TEMP/SteamSetup.exe" /S > "$PWD/out/screens/installer.log" 2>&1 &
    installer=$!

    # Screenshots show any dialog the installer is waiting on.
    for i in $(seq 1 60); do
        sleep 10
        if [ $((i % 6)) -eq 1 ]; then screencapture -x "$PWD/out/screens/installer-$i.png" || true; fi
        if ! kill -0 "$installer" 2>/dev/null; then echo "Installer exited after $((i * 10))s"; break; fi
        if [ -f "$steam/steam.exe" ]; then echo "Steam appeared after $((i * 10))s"; sleep 10; break; fi
    done
    screencapture -x "$PWD/out/screens/installer-final.png" || true
    ls -la "$steam" || true
    "$engine/wine/bin/wineserver" -k || true
    test -f "$steam/steam.exe"
    echo "Steam installed"
fi
