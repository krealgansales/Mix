#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
clang -std=c11 -O2 -Wall -Werror Sources/Render.c Tests/RenderTests.c -o "$tmp/gain"
"$tmp/gain"
clang -std=c11 -O2 -c Sources/Render.c -o "$tmp/Render.o"
swiftc -module-cache-path "${SWIFT_MODULECACHE_PATH:-$tmp/cache}" -import-objc-header Sources/Render.h Sources/{Hardware,Mixer}.swift Tests/ModelTests.swift "$tmp/Render.o" -o "$tmp/check"
"$tmp/check"
