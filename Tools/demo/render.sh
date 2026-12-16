#!/bin/sh
# Makes docs/glint-overlay.png. Needs Google Chrome to draw the sample desktop.
set -e
cd "$(dirname "$0")/../.."
mkdir -p build docs
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new --hide-scrollbars --user-data-dir="$(mktemp -d)" \
  --force-device-scale-factor=2 --window-size=1440,900 --screenshot="$PWD/build/desktop.png" "file://$PWD/Tools/demo/desktop.html"
swiftc -swift-version 6 -target arm64-apple-macos14.0 $(ls Sources/*.swift | grep -v main.swift) Tools/demo/main.swift -o build/demo
./build/demo build/desktop.png docs/glint-overlay.png
