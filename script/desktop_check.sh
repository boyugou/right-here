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
  open "$DEMO"; sleep 2; click_words "$1-item" Notes.txt right-click; sleep 2; shot "$1"
  if "$POINTER" text "$OUT/$1.png" "Copy Path" > /dev/null 2>&1; then echo "RESULT $1: menu"; else echo "RESULT $1: NO MENU"; fi
  "$POINTER" key 53; sleep 1
}
START="$(date '+%Y-%m-%d %H:%M:%S')"
if [[ "$(sw_vers -productVersion)" == 15* ]] || true; then
  "$RH" setup --terminal terminal --editor textedit --agents claude > /dev/null
  open "$DEMO"; sleep 6; look 01-after-setup
  open "$INSTALLED"; sleep 10; look 02-app-open
  sleep 15; look 03-app-open-later
  killall RightHere; sleep 3; look 04-app-killed
  sleep 40; look 05-later
  open "$INSTALLED"; sleep 10; killall RightHere; sleep 3; look 06-opened-again
  killall Finder; sleep 6; look 07-finder-again
fi
echo "== without a look before the app opens"
"$RH" uninstall > /dev/null; rm -rf "$HOME/.config/right-here"; sleep 3; look 10-uninstalled
"$RH" setup --terminal terminal --editor textedit --agents claude > /dev/null; open "$INSTALLED"; sleep 8; killall RightHere; sleep 2; look 11-setup-open-kill
sleep 60; look 12-a-minute-later
"$RH" doctor | grep -i "extension\|finder"
log show --start "$START" --style compact --predicate '(process == "Finder" OR process == "pkd" OR process == "RightHere" OR process == "FinderExtension") AND (eventMessage CONTAINS[c] "righthere" OR eventMessage CONTAINS[c] "FinderSync")' 2>/dev/null | cut -c1-330 | tail -150 > "$OUT/log.txt"
exit 0
