#!/bin/sh
# Runs `swift test`, passing any arguments through.
#   scripts/test.sh --package-path Packages/PaintCore
#
# With the Command Line Tools (Swift 6.4.2), plain `swift test` intermittently
# fails with "plugin for module 'TestingMacros' not found", although the plugin
# is installed. Naming its folder explicitly avoids that. Xcode doesn't need it.
set -eu

developer_dir="${DEVELOPER_DIR:-$(xcode-select -p)}"
plugins="$developer_dir/usr/lib/swift/host/plugins/testing"

case "$developer_dir" in
  */CommandLineTools|*/CommandLineTools/)
    if [ -d "$plugins" ]; then
      set -- -Xswiftc -plugin-path -Xswiftc "$plugins" "$@"
    fi
    ;;
esac

exec swift test "$@"
