#!/bin/sh
# Tests and builds a release, and puts the zip and its checksum in dist/.
# It doesn't publish anything.
#   scripts/release.sh 1.2.0
#   scripts/release.sh 1.2.0-beta.1
#
# GitHub runs this when a version tag is pushed. If it has no free Mac, run it here on
# the tagged commit, and attach both files to a new release on the GitHub website.
set -eu

cd "$(dirname "$0")/.."
version="${1:-}"
name="westernwands-paintbrush-$version"
app="build/westernwand's Paintbrush.app"

if ! printf '%s\n' "$version" | grep -Eqx '[0-9]+\.[0-9]+\.[0-9]+(-beta\.[0-9]+)?'; then
  echo "Give a version such as 1.2.0 or 1.2.0-beta.1, without a \"v\"." >&2
  exit 1
fi
if [ -n "$(git status --porcelain)" ]; then
  echo "Commit or set aside your changes first, so that the release matches its source." >&2
  exit 1
fi
if ! git tag --points-at HEAD | grep -Fqx "v$version"; then
  echo "Note: this commit isn't tagged v$version, so treat the result as a trial."
fi

scripts/test.sh --package-path Packages/PaintCore
scripts/test.sh --package-path App
VERSION="$version" scripts/build-app.sh release

mkdir -p dist
rm -f "dist/$name.zip" "dist/$name.zip.sha256"
ditto -c -k --norsrc --keepParent "$app" "dist/$name.zip"

# Check what people will actually get, by unpacking it again.
check="$(mktemp -d)"
trap 'rm -rf "$check"' EXIT
ditto -x -k "dist/$name.zip" "$check"
unpacked="$check/westernwand's Paintbrush.app"
codesign --verify --strict "$unpacked"
test "$(lipo -archs "$unpacked/Contents/MacOS/Paintbrush")" = arm64
test "$(plutil -extract CFBundleShortVersionString raw "$unpacked/Contents/Info.plist")" = "$version"

(cd dist && shasum -a 256 "$name.zip" > "$name.zip.sha256")
echo "Ready in dist/:"
cat "dist/$name.zip.sha256"
