#!/bin/sh
# Points the Homebrew cask at a published release, in a local clone of the tap.
# It doesn't commit or push.
#   scripts/update-cask.sh 1.2.0
# Set TAP if the clone isn't in ~/homebrew-tap.
set -eu

version="${1:-}"
cask="${TAP:-$HOME/homebrew-tap}/Casks/westernwands-paintbrush.rb"
name="westernwands-paintbrush-$version.zip"
url="${RELEASES:-https://github.com/westernwand/paintbrush/releases/download}/v$version"

# Test versions such as 1.2.0-beta.1 aren't offered through Homebrew.
if ! printf '%s\n' "$version" | grep -Eqx '[0-9]+\.[0-9]+\.[0-9]+'; then
  echo "Give a version such as 1.2.0, without a \"v\"." >&2
  exit 1
fi

files="$(mktemp -d)"
trap 'rm -rf "$files"' EXIT
cd "$files"
curl --fail --silent --show-error --location --remote-name-all "$url/$name" "$url/$name.sha256"
shasum -a 256 --check "$name.sha256"
sum="$(shasum -a 256 "$name" | cut -d ' ' -f 1)"

sed -i '' -E \
  -e "s/^  version \".*\"$/  version \"$version\"/" \
  -e "s/^  sha256 \".*\"$/  sha256 \"$sum\"/" "$cask"
grep -Fqx "  version \"$version\"" "$cask"
grep -Fqx "  sha256 \"$sum\"" "$cask"
echo "Updated $cask to $version. Check it, then commit and push the tap."
