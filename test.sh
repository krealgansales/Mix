#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp="$(mktemp -d)"
# Check the installed Music dictionary without launching the player.
if [[ -d /System/Applications/Music.app ]]; then
    /usr/bin/sdef /System/Applications/Music.app > "$tmp/Music.sdef"
    grep 'name="sound volume" code="pVol"' "$tmp/Music.sdef"
fi
trap 'rm -rf "$tmp"' EXIT
clang -std=c11 -O1 -fsanitize=address,undefined -fno-sanitize-recover=all -Wall -Werror Sources/Render.c Tests/RenderTests.c -o "$tmp/gain"
"$tmp/gain"
clang -std=c11 -O2 -c Sources/Render.c -o "$tmp/Render.o"
swiftc -module-cache-path "${SWIFT_MODULECACHE_PATH:-$tmp/cache}" -import-objc-header Sources/Render.h Sources/{Hardware,Mixer,Localization,Music}.swift Tests/ModelTests.swift "$tmp/Render.o" -o "$tmp/check"
"$tmp/check"
app="$tmp/Mix.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
cp -R Resources/*.lproj "$app/Resources/"
cp Resources/Info.plist "$app/"
swiftc -module-cache-path "${SWIFT_MODULECACHE_PATH:-$tmp/cache}" Sources/Localization.swift Tests/LocalizationTests.swift -o "$app/MacOS/Mix"
"$app/MacOS/Mix"
