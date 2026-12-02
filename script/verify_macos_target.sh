#!/usr/bin/env bash
# Check what will actually ship, including embedded extensions and the direct edition's CLI.
set -euo pipefail

minimum=15.0
for product in "$@"; do
  executable="$product"
  if [[ -d "$product" ]]; then
    info="$product/Contents/Info.plist"
    declared="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$info")"
    [[ "$declared" == "$minimum" ]] || {
      echo "error: $product declares macOS $declared in Info.plist; expected $minimum." >&2
      exit 1
    }
    executable="$product/Contents/MacOS/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$info")"
  fi
  architecture="$(lipo -archs "$executable")"
  [[ "$architecture" == arm64 ]] || {
    echo "error: $executable has architecture $architecture; expected arm64." >&2
    exit 1
  }
  version="$(xcrun vtool -show-build "$executable" | awk '$1 == "minos" {print $2}')"
  [[ "$version" == "$minimum" ]] || {
    echo "error: $executable targets macOS $version; expected $minimum." >&2
    exit 1
  }
done
