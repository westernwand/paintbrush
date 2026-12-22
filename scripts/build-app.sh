#!/bin/sh
# Builds the app, and puts it in build/ as "westernwand's Paintbrush.app".
#   scripts/build-app.sh            an optimized build
#   scripts/build-app.sh debug      a debug build
# Set VERSION to give the app that version number, such as VERSION=1.2.0.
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
if [ -n "${VERSION:-}" ]; then
  plutil -replace CFBundleShortVersionString -string "$VERSION" "$app/Contents/Info.plist"
  # This one may only hold numbers, so "1.2.0-beta.1" becomes "1.2.0".
  plutil -replace CFBundleVersion -string "${VERSION%%-*}" "$app/Contents/Info.plist"
fi
cp LICENSE CREDITS.md App/Support/AppIcon.icns "$app/Contents/Resources/"
plutil -lint -s "$app/Contents/Info.plist"

# An ad-hoc signature. It's free, and Apple silicon requires one.
codesign --force --sign - "$app"
echo "Built $app"
