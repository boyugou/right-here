#!/usr/bin/env bash
#
# Take pictures of Right Here in the real Finder, on the desktop of a CI machine that is thrown away afterwards.
#
#   ./script/desktop_check.sh <Right Here.app> <folder for the pictures>
#
# It installs the app in /Applications, sets it up, switches the Finder extension on, right-clicks in Finder and opens the window. It moves the
# pointer and takes over the desktop, so it refuses to run anywhere but on a machine that GitHub hosts. It sends no Apple events: `open` shows
# the folder, and the place to click comes from the list of windows. It checks what can be read (the doctor finds no fault, the action panel makes a file
# and copies a path); the pictures are for a person to look at. docs/development/MANUAL_CHECKS.md says how to start it.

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
# Takes a picture and clicks the words where they stand in it, so that no place of a button is written down here. Waits for them: the first start of the panel
# took 0.7 seconds on one machine and 2.8 on another, and macOS asks its question after that.
click_words() { # picture, words
  local x y
  for _ in {1..10}; do
    shot "$1"
    if read -r x y < <("$POINTER" text "$OUT/$1.png" "$2" 2>/dev/null); then
      "$POINTER" click "$x" "$y"
      return 0
    fi
    sleep 2
  done
  echo "no \"$2\" to click in $1"
  return 1
}
FAULTS=()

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
# A published version may be from before the panel.
if [[ -d "$INSTALLED/Contents/Helpers/RightHerePanel.app" ]]; then
  log "The action panel, refused by the person"
  "$POINTER" click $((X + WIDTH - 160)) $((Y + HEIGHT - 60))
  sleep 1
  press_panel_key
  sleep 4
  # The end of "Don't Allow", whichever apostrophe macOS writes.
  click_words 04-panel-question "t Allow" || FAULTS+=("macOS did not ask whether the action panel may control Finder")
  sleep 2
  shot 05-panel-refused
  "$POINTER" key 53
  sleep 1
  if pgrep -q RightHerePanel; then
    FAULTS+=("Escape did not put the refused action panel away")
    sample RightHerePanel 2 -file "$OUT/05-panel-sample.txt" > /dev/null 2>&1 || true
    pkill RightHerePanel || true
    sleep 1
  fi

  log "The action panel for the folder: a new text file"
  tccutil reset AppleEvents
  press_panel_key
  sleep 4
  click_words 05b-panel-question "Allow" || FAULTS+=("macOS did not ask again after the permission was reset")
  sleep 2
  shot 06-panel-folder
  # t e x t
  type_keys 17 14 7 17
  sleep 1
  shot 07-panel-typed
  "$POINTER" key 36
  sleep 4
  ls "$DEMO" | tee "$OUT/folder.txt"
  [[ "$(find "$DEMO" -maxdepth 1 -name '*.txt' ! -name Notes.txt | wc -l)" -eq 1 ]] || FAULTS+=("the action panel made no text file in the open folder")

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
  ! pgrep -l RightHerePanel || FAULTS+=("the action panel still runs after its action")

  log "The action panel is put away: with its key, and with a click elsewhere"
  press_panel_key
  sleep 3
  pgrep -q RightHerePanel || FAULTS+=("the action panel did not open again")
  press_panel_key
  sleep 2
  ! pgrep -l RightHerePanel || FAULTS+=("the key did not put the open action panel away")
  press_panel_key
  sleep 3
  "$POINTER" click $((X + WIDTH - 160)) $((Y + HEIGHT - 20))
  sleep 2
  if pgrep -l RightHerePanel; then
    FAULTS+=("a click elsewhere did not put the action panel away")
    shot 09b-panel-stays
    pkill RightHerePanel || true
  fi
  /usr/bin/log show --last 5m --style compact --predicate "$PANEL_LOG" | tee "$OUT/panel-log.txt"
  [[ "$(cat "$OUT/copied.txt")" == "$DEMO/"* ]] || FAULTS+=("the action panel did not copy the path of the selected file")
fi

# A published version that has a newer one after it is updated from its window, as a person does it.
NEWEST="$("$RH" update --check --json | plutil -extract newest raw -o - - || true)"
[[ "$NEWEST" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || NEWEST=""
[[ -z "$NEWEST" ]] || "$RH" config set updates.check true

log "The window"
open "$INSTALLED"
sleep 10
shot 10-window

if [[ -n "$NEWEST" ]]; then
  log "An update from the window to $NEWEST"
  click_words 11-update-offered "Install Update" || FAULTS+=("the window offers no update to $NEWEST")
  for _ in {1..60}; do [[ "$("$RH" --version 2>/dev/null)" == "$NEWEST" ]] && break; sleep 3; done
  [[ "$("$RH" --version)" == "$NEWEST" ]] || FAULTS+=("the update from the window did not install $NEWEST")
  sleep 10
  shot 12-updated
  open "$DEMO"
  sleep 5
  "$POINTER" right-click $((X + WIDTH - 160)) $((Y + HEIGHT - 60))
  sleep 3
  shot 13-menu-after-update
  "$POINTER" key 53
fi

log "What the doctor says"
"$RH" doctor > "$OUT/doctor.txt" || echo "doctor exit $?"
cat "$OUT/doctor.txt"
# With -D, every record: Launch Services adds one of its own when the app opens.
pluginkit -m -A -D -v -p com.apple.FinderSync -i com.boyugou.righthere.FinderExtension | tee "$OUT/extension.txt"
grep -qF '[ok] Finder extension: ' "$OUT/doctor.txt" || FAULTS+=("the doctor finds a fault with the Finder extension of a new installation")
if [[ -d "$INSTALLED/Contents/Helpers/RightHerePanel.app" ]]; then
  grep -qF '[ok] Action panel: ' "$OUT/doctor.txt" || FAULTS+=("the doctor finds a fault with the action panel of a new installation")
fi
for fault in ${FAULTS[@]+"${FAULTS[@]}"}; do echo "error: $fault" >&2; done
[[ ${#FAULTS[@]} -eq 0 ]]
