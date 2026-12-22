#!/bin/sh
# Builds the app, and puts it in build/ as "westernwand's Paintbrush.app".
#   scripts/build-app.sh            an optimized build
#   scripts/build-app.sh debug      a debug build
set -eu

cd "$(dirname "$0")/.."
configuration="${1:-release}"
app="build/westernwand's Paintbrush.app"

swift build --package-path App --configuration "$configuration" --product Paintbrush
products="$(swift build --package-path App --configuration "$configuration" --show-bin-path)"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$products/Paintbrush" "$app/Contents/MacOS/Paintbrush"
cp App/Support/Info.plist "$app/Contents/Info.plist"
cp LICENSE CREDITS.md "$app/Contents/Resources/"
plutil -lint -s "$app/Contents/Info.plist"

# An ad-hoc signature. It's free, and Apple silicon requires one.
codesign --force --sign - "$app"
echo "Built $app"
