#!/usr/bin/env bash
# EXPERIMENT, never merged: how often does Finder end up without the extension when the app is opened right after rh setup, and what brings it back?
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/desktop/common.sh"
swiftc -O "$ROOT/script/desktop/pointer.swift" -o "$POINTER"
DEMO="$HOME/Right Here Demo"; mkdir -p "$DEMO"; printf 'n\n' > "$DEMO/Notes.txt"
defaults write com.apple.finder FXPreferredViewStyle -string Nlsv
install_agent
ID=com.boyugou.righthere.FinderExtension
running() { pgrep -f FinderExtension.appex/Contents/MacOS > /dev/null; }
records() { pluginkit -m -A -D -v -p com.apple.FinderSync -i $ID | cut -c1-150; }
waits() { for ((i = 0; i < $1; i++)); do running && { echo "$2 after $i s"; return 0; }; sleep 1; done; echo "$2: NOT after $1 s"; return 1; }
START="$(date '+%Y-%m-%d %H:%M:%S')"; BAD=0
for round in $(seq 1 24); do
  "$RH" uninstall > /dev/null 2>&1; rm -rf "$INSTALLED" "$HOME/.config/right-here"; sleep 1
  killall Finder; sleep 4
  ditto "$APP" "$INSTALLED"
  "$RH" setup --terminal terminal --editor textedit --agents claude > /dev/null
  # 0 to 3.5 seconds between the setup and the first start of the app
  pause="$(python3 -c "print(($round - 1) % 8 * 0.5)")"; sleep "$pause"
  running && first=yes || first=no
  open "$INSTALLED"; sleep 7; killall RightHere; sleep 1
  open "$DEMO"; sleep 2
  if running; then echo "ROUND $round pause $pause, running after setup: $first: ok"; continue; fi
  BAD=$((BAD + 1)); echo "ROUND $round pause $pause, running after setup: $first: NO EXTENSION at $(date +%H:%M:%S)"; records
  click_words "bad-$round-item" Notes.txt right-click; sleep 2; shot "bad-$round"; "$POINTER" key 53
  waits 20 "  by itself" && continue
  case $((BAD % 3)) in
    1) pluginkit -e ignore -i $ID; sleep 1; pluginkit -e use -i $ID; waits 8 "  off and on" && continue ;;
    2) pluginkit -a "$INSTALLED/Contents/PlugIns/FinderExtension.appex"; pluginkit -e use -i $ID; waits 8 "  registered again" && continue ;;
    0) open "$INSTALLED"; waits 8 "  app opened again" && { killall RightHere; continue; } ;;
  esac
  killall Finder; sleep 3; open "$DEMO"; waits 8 "  Finder again"
done
echo "RESULT bad rounds: $BAD of 24"
/usr/bin/log show --start "$START" --style compact --predicate 'process == "pkd" OR process == "lsd" AND eventMessage CONTAINS[c] "righthere" OR process == "Finder" AND (eventMessage CONTAINS[c] "righthere" OR eventMessage CONTAINS[c] "FinderSync" OR eventMessage CONTAINS[c] "PlugIn")' 2>/dev/null | cut -c1-330 | tail -6000 > "$OUT/log.txt"
exit 0
