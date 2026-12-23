#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
target=arm64-apple-macos26.0
dest="${1:-$PWD/build}"
mkdir -p "$dest"
dest="$(cd "$dest" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cache="${SWIFT_MODULECACHE_PATH:-$tmp/cache}"
app="$dest/Mix.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$tmp/AppIcon.iconset"
cp -R Resources/*.lproj "$app/Contents/Resources/"
cp Resources/Info.plist "$app/Contents/"
clang -target "$target" -std=c11 -O3 -Wall -Werror -c Sources/Render.c -o "$tmp/Render.o"
swiftc -module-cache-path "$cache" -target "$target" -O -whole-module-optimization -import-objc-header Sources/Render.h Sources/*.swift "$tmp/Render.o" -o "$app/Contents/MacOS/Mix"
swiftc -module-cache-path "$cache" -target "$target" Tools/Icon.swift -o "$tmp/Icon"
"$tmp/Icon" "$tmp/AppIcon.iconset" "$app/Contents/Resources/AppIcon.icns"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --deep --strict --verbose=2 "$app"
echo "$app"
