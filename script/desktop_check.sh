#!/usr/bin/env bash
# EXPERIMENT, never merged: does Finder still have the extension after each way in which a new version comes to a Mac, and what prevents or repairs it?
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/desktop/common.sh"
swiftc -O "$ROOT/script/desktop/pointer.swift" -o "$POINTER"
DEMO="$HOME/Right Here Demo"; mkdir -p "$DEMO"; printf 'n\n' > "$DEMO/Notes.txt"
defaults write com.apple.finder FXPreferredViewStyle -string Nlsv
install_agent
ID=com.boyugou.righthere.FinderExtension
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
APPEX="$INSTALLED/Contents/PlugIns/FinderExtension.appex"
running() { pgrep -f FinderExtension.appex/Contents/MacOS > /dev/null; }
records() { pluginkit -m -A -D -v -p com.apple.FinderSync -i $ID | cut -c1-150; }
waits() { for ((i = 0; i < $1; i++)); do running && { echo "$2 after $i s"; return 0; }; sleep 1; done; echo "$2: NOT after $1 s"; return 1; }
fresh() { "$RH" uninstall > /dev/null 2>&1; rm -rf "$INSTALLED" "$HOME/.config/right-here"; sleep 1; killall Finder; sleep 4; ditto "$APP" "$INSTALLED"; }
setup() { "$RH" setup --terminal terminal --editor textedit --agents claude > /dev/null; }
# A Mac on which everything has worked for a while, then the app is replaced by another copy, as an update does.
replaced() {
  fresh; setup; sleep 5; open "$INSTALLED"; sleep 6; killall RightHere; sleep 2
  running || echo "  (no extension before the replacement)"
  ditto "$APP" "$INSTALLED.new"; mv "$INSTALLED" "$HOME/old-$1.app"; mv "$INSTALLED.new" "$INSTALLED"
}
START="$(date '+%Y-%m-%d %H:%M:%S')"
BAD="$(mktemp)"
round=0
for turn in 1 2 3 4 5; do
  for way in setup-open launchservices-setup-open replaced-open window-update rh-update-open; do
    round=$((round + 1))
    case "$way" in
      setup-open) fresh; setup; open "$INSTALLED" ;;
      launchservices-setup-open) fresh; $LSREGISTER -f "$INSTALLED"; setup; open "$INSTALLED" ;;
      replaced-open) replaced $round; open "$INSTALLED" ;;
      window-update) replaced $round; open -n "$INSTALLED" --args --updated-from 1.5.0 ;;
      rh-update-open) replaced $round; "$RH" update --finish; open "$INSTALLED" ;;
    esac
    sleep 12; open "$DEMO"; sleep 2
    if running; then echo "ROUND $round $way: ok"; killall RightHere; sleep 1; continue; fi
    echo "$way" >> "$BAD"; echo "ROUND $round $way: NO EXTENSION at $(date +%H:%M:%S)"; records
    waits 15 "  by itself, with the window open" && { killall RightHere; continue; }
    killall RightHere
    # What the product's own restore does: it keeps the person's choice.
    pluginkit -a "$APPEX"; waits 8 "  registered again, and nothing else" && continue
    pluginkit -e use -i $ID; waits 8 "  then switched on" && continue
    pluginkit -e ignore -i $ID; sleep 1; pluginkit -e use -i $ID; waits 8 "  then off and on"
  done
done
for way in setup-open launchservices-setup-open replaced-open window-update rh-update-open; do echo "RESULT $way: $(grep -cx "$way" "$BAD") of 5 bad"; done
/usr/bin/log show --start "$START" --style compact --predicate 'process == "pkd" OR process == "Finder" AND (eventMessage CONTAINS[c] "righthere" OR eventMessage CONTAINS[c] "FinderSync")' 2>/dev/null | cut -c1-330 | tail -6000 > "$OUT/log.txt"
exit 0
