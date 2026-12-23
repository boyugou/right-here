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
  fresh; setup; sleep 4; open "$INSTALLED"; sleep 6; killall RightHere; sleep 2
  running || { echo "  (no extension before the replacement: off and on)"; pluginkit -e ignore -i $ID; sleep 1; pluginkit -e use -i $ID; sleep 3; }
  ditto "$APP" "$INSTALLED.new"; mv "$INSTALLED" "$HOME/old-$1.app"; mv "$INSTALLED.new" "$INSTALLED"
  # A second copy that Launch Services knows would change what is measured.
  rm -rf "$HOME/old-$1.app"
}
now() { perl -MTime::HiRes=time -e 'printf "%.2f", time - $ARGV[0]' "$1"; }
# Says each change of the extension's process, in seconds after the opening.
follow() { local last=x pid; while :; do pid="$(pgrep -f FinderExtension.appex/Contents/MacOS | tr '\n' ' ')"; [[ "$pid" == "$last" ]] || echo "    $(now "$1") process: ${pid:-none}"; last="$pid"; sleep 0.1; done; }
START="$(date '+%Y-%m-%d %H:%M:%S')"
BAD="$(mktemp)"; round=0
WAYS="setup-open launchservices-setup-open window-update setup-open rh-update-open"
for turn in 1 2 3 4; do
  for way in $WAYS; do
    round=$((round + 1))
    case "$way" in
      setup-open) fresh; setup ;;
      launchservices-setup-open) fresh; $LSREGISTER -f "$INSTALLED"; setup ;;
      window-update) replaced $round ;;
      rh-update-open) replaced $round; "$RH" update --finish ;;
    esac
    T0="$(perl -MTime::HiRes=time -e 'print time')"; follow "$T0" > "$OUT/follow.txt" & FOLLOW=$!
    if [[ "$way" == window-update ]]; then open -n "$INSTALLED" --args --updated-from 1.5.0; else open "$INSTALLED"; fi
    # As in the first experiment, the app is open for seven seconds.
    sleep 7; killall RightHere; sleep 1; open "$DEMO"; sleep 2
    kill $FOLLOW; wait $FOLLOW 2>/dev/null
    if running; then echo "ROUND $round $way: ok"; cat "$OUT/follow.txt"; continue; fi
    echo "$way" >> "$BAD"; echo "ROUND $round $way: NO EXTENSION at $(date +%H:%M:%S)"; cat "$OUT/follow.txt"; records
    # What the product's own repair does: it keeps the person's choice.
    pluginkit -a "$APPEX"; waits 8 "  REPAIR registered again, and nothing else" && continue
    pluginkit -e use -i $ID; waits 8 "  REPAIR then switched on" && continue
    pluginkit -e ignore -i $ID; sleep 1; pluginkit -e use -i $ID; waits 8 "  REPAIR then off and on"
  done
done
for way in setup-open launchservices-setup-open window-update rh-update-open; do echo "RESULT $way: $(grep -cx "$way" "$BAD") bad"; done
/usr/bin/log show --start "$START" --style compact --predicate '(process == "pkd" AND (eventMessage CONTAINS "INSTALLED;" OR eventMessage CONTAINS "termination")) OR (process == "Finder" AND (eventMessage CONTAINS "begin using" OR eventMessage CONTAINS "killing plugin" OR eventMessage CONTAINS "loaded and ready" OR eventMessage CONTAINS "uninstalled"))' 2>/dev/null | cut -c1-300 > "$OUT/log.txt"
exit 0
