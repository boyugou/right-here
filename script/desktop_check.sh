#!/usr/bin/env bash
#
# Take pictures of Right Here in the real Finder, on the desktop of a CI machine that is thrown away afterwards.
#
#   ./script/desktop_check.sh <Right Here.app> <folder for the pictures>
#
# It installs the app in /Applications, sets it up, switches the Finder extension on, right-clicks in Finder and opens the window. It moves the
# pointer and takes over the desktop, so it refuses to run anywhere but on a machine that GitHub hosts. It sends no Apple events: `open` shows
# the folder, and the place to click comes from the list of windows. It checks what can be read (the doctor finds the extension well); the pictures are for a
# person to look at. docs/development/MANUAL_CHECKS.md says how to start it.

set -euo pipefail

if [[ "${GITHUB_ACTIONS:-}" != true || "${RUNNER_ENVIRONMENT:-}" != github-hosted ]]; then
  echo "desktop_check.sh: only on a machine that GitHub hosts. It would take over this Mac's desktop." >&2
  exit 2
fi
APP="${1:?usage: desktop_check.sh <Right Here.app> <folder for the pictures>}"
OUT="${2:?usage: desktop_check.sh <Right Here.app> <folder for the pictures>}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALLED="/Applications/Right Here.app"
RH="$INSTALLED/Contents/Helpers/rh"
POINTER="$(mktemp -d)/pointer"
mkdir -p "$OUT"

log() { printf '\n==> %s\n' "$1"; }
shot() { screencapture -x "$OUT/$1.png" || echo "no picture $1"; }

log "Installing"
swiftc -O "$ROOT/script/desktop/pointer.swift" -o "$POINTER"
ditto "$APP" "$INSTALLED"
"$RH" --version
# Setup ends with the doctor's checks, and some of them need a person: its exit code says so and is not a failure here.
"$RH" setup --terminal terminal --editor xcode --agents none || echo "setup exit $?"

log "A folder to click in"
DEMO="$HOME/Right Here Demo"
mkdir -p "$DEMO/Sources"
printf 'Notes\n' > "$DEMO/Notes.txt"
printf '# Read me\n' > "$DEMO/README.md"
# Rows of a list are at known places.
defaults write com.apple.finder FXPreferredViewStyle -string Nlsv
killall Finder || true
sleep 5
open "$DEMO"
# The extension starts with the first look at a folder, and warms up.
sleep 8
shot 01-finder
read -r X Y WIDTH HEIGHT < <("$POINTER" window Finder)
echo "Finder window: $X $Y $WIDTH $HEIGHT"

log "Right-click on the background"
"$POINTER" right-click $((X + WIDTH - 160)) $((Y + HEIGHT - 60))
sleep 3
shot 02-menu-background
"$POINTER" key 53
sleep 1

log "Right-click on a file"
"$POINTER" right-click $((X + 300)) $((Y + 95))
sleep 3
shot 03-menu-file
"$POINTER" key 53
sleep 1

PANEL_LOG='subsystem == "com.boyugou.righthere.Panel"'
press_panel_key() { "$POINTER" chord 37 cmd+shift; }
type_keys() { for code in "$@"; do "$POINTER" key "$code"; done; }
# macOS's question whether Right Here may control Finder: "Don't Allow" is on the left, "Allow" on the right.
answer() { # left or right
  local x y width height
  read -r x y width height < <("$POINTER" panel UserNotificationCenter || "$POINTER" window UserNotificationCenter) || { echo "macOS asked nothing"; return 0; }
  echo "macOS's question: $x $y $width $height"
  if [[ "$1" == left ]]; then "$POINTER" click $((x + width / 4)) $((y + height - 30)); else "$POINTER" click $((x + width * 3 / 4)) $((y + height - 30)); fi
}

# A published version may be from before the panel.
if [[ -d "$INSTALLED/Contents/Helpers/RightHerePanel.app" ]]; then
  log "The action panel, refused by the person"
  "$POINTER" click $((X + WIDTH - 160)) $((Y + HEIGHT - 60))
  sleep 1
  press_panel_key
  sleep 4
  shot 04-panel-question
  answer left
  sleep 2
  shot 05-panel-refused
  "$POINTER" key 53
  sleep 1

  log "The action panel for the folder: a new text file"
  tccutil reset AppleEvents
  press_panel_key
  sleep 4
  answer right
  sleep 2
  shot 06-panel-folder
  # t e x t
  type_keys 17 14 7 17
  sleep 1
  shot 07-panel-typed
  "$POINTER" key 36
  sleep 4
  ls "$DEMO" | tee "$OUT/folder.txt"

  log "The action panel for a file: its path"
  open "$DEMO"
  sleep 2
  "$POINTER" click $((X + 300)) $((Y + 95))
  sleep 1
  press_panel_key
  sleep 3
  shot 08-panel-file
  # a b s
  type_keys 0 11 1
  sleep 1
  shot 09-panel-file-typed
  "$POINTER" key 36
  sleep 3
  pbpaste | tee "$OUT/copied.txt"
  echo
  /usr/bin/log show --last 5m --style compact --predicate "$PANEL_LOG" | tee "$OUT/panel-log.txt"
  pgrep -l RightHerePanel && echo "the panel still runs"
fi

log "The window"
open "$INSTALLED"
sleep 6
shot 10-window

log "What the doctor says"
"$RH" doctor > "$OUT/doctor.txt" || echo "doctor exit $?"
cat "$OUT/doctor.txt"
# With -D, every record: Launch Services adds one of its own when the app opens.
pluginkit -m -A -D -v -p com.apple.FinderSync -i com.boyugou.righthere.FinderExtension | tee "$OUT/extension.txt"
grep -qF '[ok] Finder extension: ' "$OUT/doctor.txt" || { echo "error: the doctor finds a fault with the Finder extension of a new installation" >&2; exit 1; }
