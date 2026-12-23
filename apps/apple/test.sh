#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
xcrun swiftc -parse-as-library -whole-module-optimization $(ls Sources/*.swift | grep -v /App.swift) Tests/Check.swift -o "$work/check"
"$work/check" "$@"
