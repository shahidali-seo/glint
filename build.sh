#!/bin/sh
# Builds build/Glint.app for Apple Silicon. Needs only the Xcode Command Line Tools.
set -e
cd "$(dirname "$0")"
# Assemble and sign in a temp folder: Finder and iCloud tag files under ~/Documents, and codesign rejects the tags.
stage=$(mktemp -d "${TMPDIR:-/tmp}/glint.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/Glint.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" build
cp -X Info.plist "$app/Contents/"
cp -X Resources/Glint.icns LICENSE "$app/Contents/Resources/"
swiftc -O -swift-version 6 -target arm64-apple-macos14.0 Sources/*.swift -o "$app/Contents/MacOS/Glint"
codesign --force --sign - "$app"
rm -rf build/Glint.app
cp -R "$app" build/
echo "Built build/Glint.app"
