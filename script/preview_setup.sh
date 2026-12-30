#!/usr/bin/env bash
#
# Render the setup window to a PNG without a screen, for looking at layout and translations.
#
#   ./script/preview_setup.sh out.png                       English, light, the first section (Overview), the state of this Mac
#   ./script/preview_setup.sh out.png de                    German
#   ./script/preview_setup.sh out.png en --dark             dark mode
#   ./script/preview_setup.sh out.png en --tab worktrees    one section: overview, menu, agents, config, checks, ai, worktrees or folders
#   ./script/preview_setup.sh out.png en --onboarding       the first-run card, as when the Finder extension is off
#   ./script/preview_setup.sh out.png en --first-run        the very first run: no config file yet, the choice of terminal, editor and agents
#   ./script/preview_setup.sh out.png en --set-up           just after the first setup: what it did, and the Finder extension still to switch on
#   ./script/preview_setup.sh out.png en --demo --older-copy  the strip an old copy shows when a newer one is installed
#   ./script/preview_setup.sh out.png en --demo --repairing  the header while Install or Repair runs (--repaired: when it has ended, with what it changed)
#   ./script/preview_setup.sh out.png en --failed-set-up    the first run after a Set Up that did not come out: the chooser, and what went wrong above it
#   ./script/preview_setup.sh out.png en --first-run --shell-silent  the first run when the login shell said nothing about the agents
#   ./script/preview_setup.sh out.png en --location         the app runs from a disk image: the card that says to move it, with Set Up off
#   ./script/preview_setup.sh out.png de --demo --long-notice  the sidebar's notice at its longest: setup refused in an older copy of the app
#   ./script/preview_setup.sh out.png de --demo --tab worktrees --worktrees-failed  git's refusal to list the worktrees, several lines long
#   ./script/preview_setup.sh out.png de --demo --tab config --config-unreadable  the Config page when the config cannot be read
#   ./script/preview_setup.sh out.png en --picks-not-applied  after a setup that kept a config that was there: the choices it could not apply, with the edits, and a warning
#   ./script/preview_setup.sh out.png en --demo             a healthy setup with canned checks, folders, worktrees and menu (screenshots)
#   ./script/preview_setup.sh out.png en --demo --tab folders
#   ./script/preview_setup.sh out.png en --demo --tab menu --sample oneFile  the preview with one file selected (also folder and twoFiles)
#   ./script/preview_setup.sh out.png en --demo --tab menu --edited  the menu after removing Copy Path, with the bar that takes it back
#   ./script/preview_setup.sh out.png en --demo --tab menu --page openWith  a page behind the menu's list (also newFile, copyPath and quickActions)
#   ./script/preview_setup.sh out.png en --demo --update available  the Overview with an update (also downloading, untrusted, offline, newest and ask, the question before the first check)
#   ./script/preview_setup.sh out.png en --demo --tab config  the Config page: the text, a change an assistant proposed, the recent changes
#   ./script/preview_setup.sh out.png en --demo --proposals   the Overview with the line that says a change an assistant proposed is waiting
#   ./script/preview_setup.sh out.png en --demo --tab agents  the Agents page: the list in the menu, the others, the permission switch (--switch-on: switched on; --edited: the note of a change)
#   ./script/preview_setup.sh out.png en --demo --tab agents --agent claude  the page of one agent's own options (claude, codex or lazygit in the demo)
#   ./script/preview_setup.sh out.png en --demo --tab agents --preset find-bugs  the page of one prompt preset (explain: built in; review: customized; find-bugs: the person's own)
#   ./script/preview_setup.sh out.png en --demo --tab agents --variant claude/opus  the page of one start option of an agent (the demo's own: opus)
#   ./script/preview_setup.sh out.png en --demo --tab menu --template notes  the page of one New File template (the demo's own templates: notes, script)
#   ./script/preview_setup.sh out.png en --demo --tab menu --app pulsar  the page of one app the config adds (the demo's own: tower, pulsar, tabby)
#   ./script/preview_setup.sh out.png en --panel list        the action panel (also query, file, request, refused, word, ask, askRefused, asking, notAllowed, nothing and noMatch)
#   ./script/preview_setup.sh out.png en --panel list --no-backdrop  the same on a transparent background (the website's and the README's pictures)
#   --long-titles gives the demo's presets, start option and templates titles that do not fit on one line, to look at how a line wraps.
#   --empty gives the demo no pinned or recent folders, no repository and no recent changes of the config, to look at the empty lists.
#   --wide draws a window 1400 points wide, where the header and the page stop growing and stand in the middle.
#   ./script/preview_setup.sh out.png de --gallery          every sentence the doctor can say, as rows of the checks
#   ./script/preview_setup.sh out.png ar --minimum --large-text  the smallest window, with large text
#   ./script/preview_setup.sh out.png ar --titlebar-ltr      a window in Arabic on a Mac whose language runs left to right (--titlebar-rtl: the reverse)
#   ./script/preview_setup.sh out.png en --demo --tab menu --default-window  the window at its default size, as a person sees it before scrolling (the website's screenshots)
#   --details is --tab checks.
#   --real-controls draws the controls that AppKit draws (switches, text fields, the segmented control, the config's text) instead of their
#     stand-ins, in a window that is never put on screen (`cacheDisplay`): what the app shows where the other pictures show a stand-in. It is for
#     looking at the app, not for the website: such a window draws its switches and its default button as a window in the background does.
#
# It builds a throwaway package under .build/preview that links the app's own window files and the package libraries, then
# renders SetupView with ImageRenderer. ImageRenderer draws nothing inside a ScrollView, so the window is compiled with its
# PREVIEW containers (a plain stack instead of a scroll view): the picture shows the whole section.
#
# Without --demo and --gallery the checks, folders and the Finder menu are the real ones for this machine, so the picture shows
# this Mac: its paths, its apps, its last action. --demo, --gallery, --first-run and --set-up show canned data and nothing from the machine that renders:
# the script stops if a canned text names the home folder or the account of that Mac. In those pictures an app's or a document's
# icon is a plain tile the preview draws (standInIcon), not its maker's artwork: they are the website's pictures.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:?usage: preview_setup.sh out.png [language] [--tab section] [--dark] [--onboarding] [--first-run] [--shell-silent] [--failed-set-up] [--location] [--set-up] [--picks-not-applied] [--demo] [--page name] [--gallery] [--minimum] [--large-text]}"
# The script changes folder before it renders, so a relative output path is resolved against where it was started.
case "$OUT" in /*) ;; *) OUT="$PWD/$OUT" ;; esac
LANGUAGE="en"
TAB="overview"
FLAGS=()
args=("${@:2}")
for ((i = 0; i < ${#args[@]}; i++)); do
  argument="${args[$i]}"
  case "$argument" in
    --tab)
      i=$((i + 1))
      TAB="${args[$i]:?preview_setup.sh: --tab needs a section}"
      ;;
    --sample)
      i=$((i + 1))
      case "${args[$i]:-}" in folder|oneFile|twoFiles) FLAGS+=(--sample "${args[$i]}") ;; *) echo "preview_setup.sh: --sample needs folder, oneFile or twoFiles" >&2; exit 2 ;; esac
      ;;
    --agent)
      i=$((i + 1))
      FLAGS+=(--agent "${args[$i]:?preview_setup.sh: --agent needs an agent id}")
      ;;
    --preset)
      i=$((i + 1))
      FLAGS+=(--preset "${args[$i]:?preview_setup.sh: --preset needs a preset id}")
      ;;
    --template)
      i=$((i + 1))
      FLAGS+=(--template "${args[$i]:?preview_setup.sh: --template needs a template id}")
      ;;
    --variant)
      i=$((i + 1))
      FLAGS+=(--variant "${args[$i]:?preview_setup.sh: --variant needs agent/id}")
      ;;
    --page)
      i=$((i + 1))
      case "${args[$i]:-}" in openWith|newFile|copyPath|quickActions) FLAGS+=(--page "${args[$i]}") ;; *) echo "preview_setup.sh: --page needs openWith, newFile, copyPath or quickActions" >&2; exit 2 ;; esac
      ;;
    --update)
      i=$((i + 1))
      case "${args[$i]:-}" in available|downloading|untrusted|offline|newest|ask) FLAGS+=(--update "${args[$i]}") ;; *) echo "preview_setup.sh: --update needs available, downloading, untrusted, offline, newest or ask" >&2; exit 2 ;; esac
      ;;
    --panel)
      i=$((i + 1))
      case "${args[$i]:-}" in list|query|file|request|refused|word|ask|askRefused|asking|notAllowed|nothing|noMatch) FLAGS+=(--panel "${args[$i]}") ;; *) echo "preview_setup.sh: --panel needs list, query, file, request, refused, word, ask, askRefused, asking, notAllowed, nothing or noMatch" >&2; exit 2 ;; esac
      ;;
    --app)
      i=$((i + 1))
      FLAGS+=(--app "${args[$i]:?preview_setup.sh: --app needs an app id}")
      ;;
    --details) TAB="checks" ;;
    --older-copy | --repairing | --repaired | --dark | --onboarding | --first-run | --shell-silent | --failed-set-up | --location | --set-up | --picks-not-applied | --demo | --long-titles | --empty | --wide | --proposals | --switch-on | --edited | --gallery | --long-notice | --worktrees-failed | --config-unreadable | --minimum | --default-window | --large-text | --titlebar-ltr | --titlebar-rtl | --real-controls | --no-backdrop) FLAGS+=("$argument") ;;
    --*) echo "preview_setup.sh: unknown option $argument" >&2; exit 2 ;;
    *) LANGUAGE="$argument" ;;
  esac
done
case "$TAB" in
  overview | menu | agents | config | checks | ai | worktrees | folders) ;;
  *) echo "preview_setup.sh: no section \"$TAB\" (overview, menu, agents, config, checks, ai, worktrees, folders)" >&2; exit 2 ;;
esac
FLAGS+=(--tab "$TAB")
# The window's files draw a stand-in of SwiftUI's own views for a control that AppKit draws (STANDINS), which ImageRenderer would show as a
# "not allowed" sign; --real-controls builds them without, in a folder of its own so that neither build undoes the other.
PREVIEW="$ROOT/.build/preview"
DEFINES='.define("PREVIEW"), .define("STANDINS")'
case " ${FLAGS[*]} " in
  *" --real-controls "*) PREVIEW="$ROOT/.build/preview-real"; DEFINES='.define("PREVIEW")' ;;
esac
# SwiftPM names a path dependency after its folder, which is not "right-here" in a worktree or a renamed clone.
PKG="$(basename "$ROOT")"

mkdir -p "$PREVIEW/Sources/preview"
# The off-screen renderer needs the newer SwiftUI control rendering. The shipped products still target Sequoia.
cat > "$PREVIEW/Package.swift" <<PACKAGE
// swift-tools-version: 6.2
import PackageDescription
let package = Package(
    name: "Preview",
    platforms: [.macOS(.v26)],
    dependencies: [.package(path: "$ROOT")],
    targets: [
        .executableTarget(
            name: "preview",
            dependencies: [.product(name: "RightHereCore", package: "$PKG"), .product(name: "RightHereKit", package: "$PKG"), .product(name: "RightHereUpdates", package: "$PKG")],
            path: "Sources/preview",
            swiftSettings: [.swiftLanguageMode(.v5), $DEFINES]
        )
    ]
)
PACKAGE
# Both preview modes compile the window's current sources. Remove old links so a previous checkout cannot supply a missing file.
for file in "$PREVIEW/Sources/preview/"*.swift; do
  if [[ -L "$file" ]]; then rm "$file"; fi
done
for file in "$ROOT/Apps/RightHere/"*.swift; do
  case "$(basename "$file")" in RightHereApp.swift | Intents.swift) continue ;; esac
  ln -sf "$file" "$PREVIEW/Sources/preview/$(basename "$file")"
done
for file in PanelModel PanelView; do
  ln -sf "$ROOT/Apps/Panel/$file.swift" "$PREVIEW/Sources/preview/$file.swift"
done
# The Finder menu's own glyphs, which main.swift registers by name (the app finds them in its asset catalog), and the
# icon the window's header shows (this executable has none of its own).
ln -sfn "$ROOT/Apps/FinderExtension/Assets.xcassets" "$PREVIEW/Assets.xcassets"
ln -sf "$ROOT/docs/images/icon.png" "$PREVIEW/icon.png"
ln -sf "$ROOT/Apps/RightHere/Assets.xcassets/AccentColor.colorset/Contents.json" "$PREVIEW/AccentColor.json"
# An app of the demo menu that this Mac does not have is drawn with the plain icon of an app that has none of its own. The
# bundle is made in a temporary folder: inside the hidden .build folder macOS draws a "prohibited" sign on it instead.
STANDIN="$(mktemp -d)"
trap 'rm -rf "$STANDIN"' EXIT
mkdir -p "$STANDIN/Generic.app/Contents/MacOS"
printf '#!/bin/sh\n' > "$STANDIN/Generic.app/Contents/MacOS/Generic"
chmod +x "$STANDIN/Generic.app/Contents/MacOS/Generic"
cat > "$STANDIN/Generic.app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>preview.generic</string>
<key>CFBundleExecutable</key><string>Generic</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
cp "$ROOT/script/preview/main.swift" "$ROOT/script/preview/panel.swift" "$PREVIEW/Sources/preview/"

cd "$PREVIEW"
if ! swift build ${JOBS:+-j $JOBS} > "$PREVIEW/build.log" 2>&1; then
  grep -E "error" "$PREVIEW/build.log" >&2 || tail -20 "$PREVIEW/build.log" >&2
  exit 1
fi
BIN="$(swift build ${JOBS:+-j $JOBS} --show-bin-path)/preview"
PREVIEW_GENERIC_APP="$STANDIN/Generic.app" "$BIN" "$OUT" ${FLAGS[@]+"${FLAGS[@]}"} -AppleLanguages "($LANGUAGE)"
