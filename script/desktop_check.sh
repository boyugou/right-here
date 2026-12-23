#!/usr/bin/env bash
# EXPERIMENT, never merged: Right Here is removed and installed again while Finder goes on running. Is the extension there afterwards, and what brings it back?
# With 1.5.1, which repairs nothing, and with the app under test, whose window repairs it.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/desktop/common.sh"
ID=com.boyugou.righthere.FinderExtension
APPEX="$INSTALLED/Contents/PlugIns/FinderExtension.appex"
OLD="$(mktemp -d)/Right Here.app"
curl -fsSL -o "$OUT/old.dmg" https://github.com/boyugou/right-here/releases/download/v1.5.1/Right-Here.dmg
hdiutil attach -nobrowse -readonly -mountpoint "$HOME/old-image" "$OUT/old.dmg" > /dev/null && ditto "$HOME/old-image/Right Here.app" "$OLD"
hdiutil detach "$HOME/old-image" > /dev/null; rm "$OUT/old.dmg"
running() { pgrep -f FinderExtension.appex/Contents/MacOS > /dev/null; }
records() { pluginkit -m -A -D -v -p com.apple.FinderSync -i $ID | cut -c1-150; }
waits() { for ((i = 0; i < $1; i++)); do running && { echo "$2 after $i s"; return 0; }; sleep 1; done; echo "$2: NOT after $1 s"; return 1; }
setup() { "$RH" setup --terminal terminal --editor textedit --agents claude > /dev/null; }
now() { perl -MTime::HiRes=time -e 'printf "%.2f", time - $ARGV[0]' "$1"; }
follow() { local last=x pid; while :; do pid="$(pgrep -f FinderExtension.appex/Contents/MacOS | tr '\n' ' ')"; [[ "$pid" == "$last" ]] || echo "    $(now "$1") process: ${pid:-none}"; last="$pid"; sleep 0.1; done; }
install_agent
START="$(date '+%Y-%m-%d %H:%M:%S')"
BAD="$(mktemp)"; round=0
# Before the first round Right Here is there and Finder runs its extension.
ditto "$OLD" "$INSTALLED"; setup; waits 20 "at the start"; open "$HOME"; sleep 2
for turn in 1 2 3 4 5 6; do
  for which in old new; do
    round=$((round + 1))
    [[ "$which" == old ]] && app="$OLD" || app="$APP"
    # Finder has the extension, and has had it for some seconds.
    running || { echo "  (Finder starts again: no extension before round $round)"; killall Finder; sleep 6; }
    running || echo "  (still none)"
    killall RightHere 2>/dev/null; "$RH" uninstall > /dev/null 2>&1; rm -rf "$INSTALLED"; sleep 2
    ditto "$app" "$INSTALLED"; setup
    T0="$(perl -MTime::HiRes=time -e 'print time')"; follow "$T0" > "$OUT/follow.txt" & FOLLOW=$!
    open "$INSTALLED"; sleep 20
    kill $FOLLOW; wait $FOLLOW 2>/dev/null
    if running; then echo "ROUND $round $which: ok"; cat "$OUT/follow.txt"; continue; fi
    echo "$which" >> "$BAD"; echo "ROUND $round $which: NO EXTENSION at $(date +%H:%M:%S)"; cat "$OUT/follow.txt"; records; shot "round-$round-$which"
    pluginkit -a "$APPEX"; waits 8 "  REPAIR registered again, and nothing else" && continue
    pluginkit -e use -i $ID; waits 8 "  REPAIR then switched on" && continue
    pluginkit -a "$APPEX"; pluginkit -e use -i $ID; waits 8 "  REPAIR the pair" && continue
    pluginkit -e ignore -i $ID; sleep 1; pluginkit -e use -i $ID; waits 8 "  REPAIR then off and on"
  done
done
for which in old new; do echo "RESULT $which: $(grep -cx "$which" "$BAD") bad"; done
/usr/bin/log show --start "$START" --style compact --predicate '(process == "pkd" AND (eventMessage CONTAINS "INSTALLED;" OR eventMessage CONTAINS "termination")) OR (process == "Finder" AND (eventMessage CONTAINS "begin using" OR eventMessage CONTAINS "killing plugin" OR eventMessage CONTAINS "loaded and ready" OR eventMessage CONTAINS "uninstalled"))' 2>/dev/null | cut -c1-300 > "$OUT/log.txt"
exit 0
