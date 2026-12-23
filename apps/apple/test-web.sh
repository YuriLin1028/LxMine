#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ ! -d AppleResources ]]; then ./prepare-resources.sh; fi
./verify-assets.sh "$PWD/AppleResources"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp -R AppleResources "$work/"
xcrun swiftc -parse-as-library -whole-module-optimization $(ls Sources/*.swift | grep -v /App.swift) Tests/WebCheck.swift -o "$work/WebCheck"
cd "$work"
./WebCheck "$@" | tee "$work/window.log"
grep -q "PASS web checks complete" "$work/window.log"
if [[ -n "${LX_PREVIEWS:-}" ]]; then
    mkdir -p "$LX_PREVIEWS"
    for file in home-*.png library-*.png more.png dock-*.png dial*.png sources-*.png page-*.png panel-*.png glass-*.png scroll-*.png; do
        if [[ -f "$file" ]]; then cp "$file" "$LX_PREVIEWS/"; fi
    done
fi
