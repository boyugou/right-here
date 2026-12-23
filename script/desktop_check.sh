#!/usr/bin/env bash
# EXPERIMENT, never merged: does Finder lose the menu when the app is opened for the first time after rh setup?
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/desktop/common.sh"
swiftc -O "$ROOT/script/desktop/pointer.swift" -o "$POINTER"
DEMO="$HOME/Right Here Demo"; mkdir -p "$DEMO"; printf 'n\n' > "$DEMO/Notes.txt"
defaults write com.apple.finder FXPreferredViewStyle -string Nlsv; killall Finder; sleep 5
ditto "$APP" "$INSTALLED"; install_agent
look() {
  echo "-- $1 at $(date +%H:%M:%S)"; pluginkit -m -A -D -v -p com.apple.FinderSync -i com.boyugou.righthere.FinderExtension; pgrep -lf FinderExtension.appex | cut -c1-120
  open "${2:-$DEMO}"; sleep 3; click_words "$1-item" "${3:-Notes.txt}" right-click; sleep 2; shot "$1"
  if "$POINTER" text "$OUT/$1.png" "Open in Terminal" > /dev/null 2>&1; then echo "RESULT $1: menu"; else echo "RESULT $1: NO MENU"; fi
  "$POINTER" key 53; sleep 1
}
places() {
  look "$1-desktop" "$HOME/Desktop/Desk Demo" Desk.txt; look "$1-downloads" "$HOME/Downloads/Loads Demo" Loads.txt; look "$1-documents" "$HOME/Documents/Docs Demo" Docs.txt
}
for p in Desktop/Desk Downloads/Loads Documents/Docs; do mkdir -p "$HOME/$p Demo"; printf 'n\n' > "$HOME/$p Demo/${p#*/}.txt"; done
START="$(date '+%Y-%m-%d %H:%M:%S')"
state() { echo "-- state $1 at $(date +%H:%M:%S)"; pluginkit -m -A -D -v -p com.apple.FinderSync -i com.boyugou.righthere.FinderExtension | cut -c1-150; pgrep -lf FinderExtension.appex | cut -c1-120; }
# Exactly what left Finder without the menu once (run 51350977868)
"$RH" setup --terminal terminal --editor textedit --agents claude > /dev/null; state setup
open "$INSTALLED"; sleep 8; state open; killall RightHere; sleep 2; state killed
look 20-desktop "$HOME/Desktop/Desk Demo" Desk.txt
look 21-downloads "$HOME/Downloads/Loads Demo" Loads.txt
look 22-home
"$RH" doctor > "$OUT/doctor-1.txt"; grep -i "extension\|finder" "$OUT/doctor-1.txt"
sleep 60; look 23-later
open "$INSTALLED"; sleep 10; shot 24-window; killall RightHere; sleep 2; look 25-app-opened-again
"$RH" setup > /dev/null; sleep 3; look 26-setup-again
killall Finder; sleep 6; look 27-finder-again
"$RH" doctor > "$OUT/doctor-2.txt"
/usr/bin/log show --start "$START" --style compact --predicate 'subsystem BEGINSWITH "com.boyugou.righthere" OR process == "pkd" OR (process == "Finder" OR process == "RightHere" OR process == "FinderExtension" OR process == "runningboardd" OR process == "ExtensionFoundation") AND (eventMessage CONTAINS[c] "righthere" OR eventMessage CONTAINS[c] "FinderSync")' 2>/dev/null | cut -c1-360 | tail -1500 > "$OUT/log.txt"
exit 0
