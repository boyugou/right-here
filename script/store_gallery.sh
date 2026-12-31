#!/usr/bin/env bash
#
# Make the pictures of the App Store page from the store edition's own window.
#
#   ./script/store_gallery.sh <folder for the cards> [en|zh-Hans]
#
# The window, the settings and the Finder menu are drawn offscreen with sample data (script/preview_store.sh). The lines of the menu are those that the extension makes.
# The words on the cards are in script/store_gallery/main.swift, and docs/appstore/METADATA.md says which card shows what.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:?usage: store_gallery.sh <folder for the cards> [en|zh-Hans]}"
LANGUAGE_CODE="${2:-en}"
case "$LANGUAGE_CODE" in en|zh-Hans) ;; *) echo "Expected en or zh-Hans" >&2; exit 2 ;; esac
PICTURES="$(mktemp -d)"
trap 'rm -rf "$PICTURES"' EXIT
"$ROOT/script/preview_store.sh" "$PICTURES/finder.png" "$LANGUAGE_CODE" --show finder --card
"$ROOT/script/preview_store.sh" "$PICTURES/typed.png" "$LANGUAGE_CODE" --show typed --card
"$ROOT/script/preview_store.sh" "$PICTURES/paths.png" "$LANGUAGE_CODE" --show paths --card
"$ROOT/script/preview_store.sh" "$PICTURES/settings.png" "$LANGUAGE_CODE" --show settings --card --minimum --dark
swift "$ROOT/script/store_gallery/main.swift" "$PICTURES" "$OUT" "$LANGUAGE_CODE"
