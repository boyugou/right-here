#!/usr/bin/env bash
#
# Draw the store edition's window or its settings to a PNG, with sample data and without a screen.
#
#   ./script/preview_store.sh out.png                        English, light, one file selected
#   ./script/preview_store.sh out.png de --show empty        nothing selected (also folder, several, typed, refused, settings, folders, templates, finder and paths)
#   ./script/preview_store.sh out.png ar --dark              dark mode
#   ./script/preview_store.sh out.png en --minimum           the smallest window
#   ./script/preview_store.sh out.png en --extension-off     before the Finder extension is switched on
#   ./script/preview_store.sh out.png en --no-folder         before a folder is chosen that the app may open
#   ./script/preview_store.sh out.png en --card              four pixels to the point, for the App Store page (script/store_gallery.sh)
#
# It builds a throwaway package under .build/preview-store that links the app's own files. The window is never put on the screen, and is drawn as the one
# in use. The apps are those of a short list that this Mac has; names, folders and settings are made up.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:?usage: preview_store.sh out.png [language] [--show empty|file|folder|several|typed|refused|settings|folders|templates|finder|paths] [--dark] [--minimum] [--extension-off] [--no-folder] [--card]}"
case "$OUT" in /*) ;; *) OUT="$PWD/$OUT" ;; esac
LANGUAGE="en"
FLAGS=()
shift
while [[ $# -gt 0 ]]; do
  case "$1" in
    --show)
      case "${2:-}" in empty|file|folder|several|typed|refused|settings|folders|templates|finder|paths) FLAGS+=(--show "$2") ;; *) echo "preview_store.sh: no such thing to show: ${2:-}" >&2; exit 2 ;; esac
      shift ;;
    --dark | --minimum | --extension-off | --no-folder | --card) FLAGS+=("$1") ;;
    --*) echo "preview_store.sh: unknown option $1" >&2; exit 2 ;;
    *) LANGUAGE="$1" ;;
  esac
  shift
done

PREVIEW="$ROOT/.build/preview-store"
PKG="$(basename "$ROOT")"
mkdir -p "$PREVIEW/Sources/preview"
cat > "$PREVIEW/Package.swift" <<PACKAGE
// swift-tools-version: 6.2
import PackageDescription
let package = Package(
    name: "PreviewStore",
    platforms: [.macOS(.v26)],
    dependencies: [.package(path: "$ROOT")],
    targets: [
        .executableTarget(
            name: "preview",
            dependencies: [.product(name: "RightHereCore", package: "$PKG"), .product(name: "RightHereKit", package: "$PKG")],
            path: "Sources/preview"
        )
    ]
)
PACKAGE
for file in "$PREVIEW/Sources/preview/"*.swift; do
  if [[ -L "$file" ]]; then rm "$file"; fi
done
for file in "$ROOT/Apps/StoreApp/"*.swift "$ROOT/Apps/RightHere/WindowDesign.swift"; do
  case "$(basename "$file")" in StoreApp.swift | StoreIntents.swift) continue ;; esac
  ln -sf "$file" "$PREVIEW/Sources/preview/$(basename "$file")"
done
cp "$ROOT/script/preview_store/"*.swift "$PREVIEW/Sources/preview/"
cd "$PREVIEW"
if ! swift build ${JOBS:+-j $JOBS} > "$PREVIEW/build.log" 2>&1; then
  grep -E "error" "$PREVIEW/build.log" >&2 || tail -20 "$PREVIEW/build.log" >&2
  exit 1
fi
"$(swift build ${JOBS:+-j $JOBS} --show-bin-path)/preview" "$OUT" ${FLAGS[@]+"${FLAGS[@]}"} -AppleLanguages "($LANGUAGE)"
