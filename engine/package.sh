#!/bin/bash
# Builds Engine.tar.xz from upstream releases: Wine Staging (Gcenx's macOS
# builds) with DXMT installed as its Direct3D 11, DXVK-macOS as an
# alternative, and the steamwebhelper wrapper. The pinned versions are a pair
# known to run Steam on Apple Silicon.
set -euo pipefail

wine_version="${WINE_VERSION:-11.10}"
dxmt_version="${DXMT_VERSION:-0.74}"
root="$PWD"
work="$(mktemp -d)"
out="$root/out/Engine"
mkdir -p "$out"

escape() { printf '%s' "$1" | sed 's/[.]/\\\\./g'; }

# Prints the download URL of the first asset in a release that matches one of
# the patterns, tried in order. Tag "latest" means the newest release.
asset_url() {
    local repo="$1" tag="$2" endpoint pattern url
    shift 2
    if [ "$tag" = latest ]; then endpoint="repos/$repo/releases/latest"; else endpoint="repos/$repo/releases/tags/$tag"; fi
    for pattern in "$@"; do
        url="$(gh api "$endpoint" --jq "[.assets[] | select(.name | test(\"$pattern\")) | .browser_download_url] | first // empty")"
        if [ -n "$url" ]; then
            printf '%s' "$url"
            return 0
        fi
    done
    echo "No asset in $repo $tag matches: $*" >&2
    gh api "$endpoint" --jq '.assets[].name' >&2 || true
    return 1
}

unpack() {
    local url="$1" dest="$2"
    echo "Downloading $url"
    mkdir -p "$dest"
    curl -fsSL "$url" -o "$dest/archive"
    tar -xf "$dest/archive" -C "$dest"
    rm "$dest/archive"
}

v="$(escape "$wine_version")"
unpack "$(asset_url Gcenx/macOS_Wine_builds "$wine_version" \
    "^wine-staging-$v-macos-x64\\\\.tar\\\\.xz$" \
    "^wine-staging-$v-osx64\\\\.tar\\\\.xz$" \
    "^wine-staging-$v-.*\\\\.tar\\\\.xz$")" "$work/wine"

v="$(escape "$dxmt_version")"
unpack "$(asset_url 3Shain/dxmt "v$dxmt_version" \
    "^dxmt-v$v-builtin\\\\.tar\\\\.gz$" \
    "^dxmt-.*$v.*builtin.*\\\\.tar\\\\.(gz|xz)$")" "$work/dxmt"

dxvk_tag="none"
if dxvk_url="$(asset_url Gcenx/DXVK-macOS latest "\\\\.tar\\\\.(gz|xz)$")"; then
    unpack "$dxvk_url" "$work/dxvk"
    dxvk_tag="$(gh api repos/Gcenx/DXVK-macOS/releases/latest --jq .tag_name)"
fi

wine_bin="$(find "$work/wine" -path '*/bin/wine' -type f | head -n 1)"
cp -R "$(dirname "$(dirname "$wine_bin")")" "$out/wine"
lib="$out/wine/lib/wine"

# DXMT's builtin package replaces Wine's own d3d11, dxgi and d3d10core. Wine
# looks in its own lib folder first, so this is the only reliable place. The
# list of DLLs is kept so the app can mirror them into each bottle.
payload="$(dirname "$(find "$work/dxmt" -type d -name x86_64-unix | head -n 1)")"
mkdir -p "$out/dxmt"
for arch in x86_64-windows i386-windows x86_64-unix; do
    [ -d "$payload/$arch" ] || { echo "DXMT package has no $arch" >&2; exit 1; }
    mkdir -p "$lib/$arch"
    cp -f "$payload/$arch"/* "$lib/$arch/"
done
for arch in x86_64-windows i386-windows; do
    find "$payload/$arch" -name '*.dll' -exec basename {} \; | sort > "$out/dxmt/$arch.txt"
done

if [ -d "$work/dxvk" ]; then
    # Older packages use x64/x32 folders, the builtin repacks use Wine's names.
    for pair in x64:x86_64-windows x32:i386-windows; do
        found="$(find "$work/dxvk" \( -path "*/${pair%%:*}/d3d11.dll" -o -path "*/${pair#*:}/d3d11.dll" \) | head -n 1)"
        [ -n "$found" ] || { echo "DXVK package has no ${pair#*:} d3d11.dll" >&2; continue; }
        mkdir -p "$out/dxvk/${pair#*:}"
        cp "$(dirname "$found")"/*.dll "$out/dxvk/${pair#*:}/"
    done
fi

x86_64-w64-mingw32-gcc -O2 -municode -mwindows -o "$out/steamwebhelper.exe" "$root/engine/webhelper/wrapper.c"

cat > "$out/engine.json" <<JSON
{
  "build": ${ENGINE_BUILD:-0},
  "wine": "Wine Staging $wine_version",
  "dxmt": "DXMT $dxmt_version",
  "dxvk": "DXVK-macOS $dxvk_tag"
}
JSON

cat > "$out/NOTICE.txt" <<TXT
Kiln engine ${ENGINE_BUILD:-0}

Wine Staging $wine_version
  LGPL 2.1 or later. macOS build by Gcenx: https://github.com/Gcenx/macOS_Wine_builds
  Source: https://gitlab.winehq.org/wine/wine

DXMT $dxmt_version
  LGPL 2.1 or later. Source: https://github.com/3Shain/dxmt

DXVK-macOS $dxvk_tag
  zlib licence. Source: https://github.com/Gcenx/DXVK-macOS

steamwebhelper.exe
  Kiln's own wrapper, built from engine/webhelper/wrapper.c. The approach comes
  from https://github.com/ByMedion/macos-wine-steam (MIT).

Wine, DXMT and DXVK are unmodified upstream binaries.
TXT

(cd "$out" && find . -maxdepth 3 -not -path './wine/*' | sort)
du -sh "$out"

tar -C "$root/out" -cJf "$root/Engine.tar.xz" Engine
ls -lh "$root/Engine.tar.xz"
