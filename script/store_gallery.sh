#!/usr/bin/env bash
#
# Make the pictures of the App Store page from the store edition's own window.
#
#   ./script/store_gallery.sh <folder for the cards>
#
# The window, the settings and the Finder menu are drawn offscreen with sample data (script/preview_store.sh). The lines of the menu are those that the extension makes.
# The words on the cards are in script/store_gallery/main.swift, and docs/appstore/METADATA.md says which card shows what.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:?usage: store_gallery.sh <folder for the cards>}"
PICTURES="$(mktemp -d)"
trap 'rm -rf "$PICTURES"' EXIT
"$ROOT/script/preview_store.sh" "$PICTURES/finder.png" en --show finder --card
"$ROOT/script/preview_store.sh" "$PICTURES/typed.png" en --show typed --card
"$ROOT/script/preview_store.sh" "$PICTURES/paths.png" en --show paths --card
"$ROOT/script/preview_store.sh" "$PICTURES/settings.png" en --show settings --card --minimum --dark
swift "$ROOT/script/store_gallery/main.swift" "$PICTURES" "$OUT"
