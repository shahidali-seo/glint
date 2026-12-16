#!/bin/sh
# Compiles the overlay with a synthetic-event test and runs it. Needs a logged-in desktop session.
set -e
cd "$(dirname "$0")"
mkdir -p build
swiftc -swift-version 6 -target arm64-apple-macos14.0 Sources/Annotation.swift Sources/OverlayView.swift Sources/Welcome.swift Tests/main.swift -o build/glint-tests
./build/glint-tests
