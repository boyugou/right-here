#!/usr/bin/env bash
# EXPERIMENT, never merged: Right Here's actions in the Shortcuts app
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/desktop/common.sh"
swiftc -O "$ROOT/script/desktop/pointer.swift" -o "$POINTER"
ditto "$APP" "$INSTALLED"; install_agent
"$RH" setup --terminal terminal --editor textedit --agents claude > /dev/null
PINNED="$HOME/Pinned Demo"; RECENT="$HOME/Plain Demo"; mkdir -p "$PINNED" "$RECENT"
"$RH" pin "$PINNED"
open "$INSTALLED"; sleep 8; killall RightHere; sleep 2
words() { "$POINTER" text "$OUT/$1.png" "$2" 2>/dev/null; }
open -a Shortcuts; sleep 12; shot 00-open
for w in Continue "Get Started" OK; do if read -r x y _ < <(words 00-open "$w"); then echo "clicked $w"; "$POINTER" click "$x" "$y"; sleep 4; break; fi; done
# name of the pictures, what to look for in the list, the parameter that is not the folder, its value
try() {
  local n="$1" find="$2" parameter="$3" value="$4"
  echo "== $n"
  "$POINTER" chord 45 cmd; sleep 5
  click_words "$n-1-new" "Search" click || return
  sleep 1; "$POINTER" type "Right Here"; sleep 3; shot "$n-2-found"
  read -r x y _ < <(words "$n-2-found" "$find") || { echo "RESULT $n: not in the list"; return; }
  "$POINTER" double-click "$x" "$y"; sleep 4; shot "$n-3-card"
  # What stands under the arrow
  if read -r x y _ < <(words "$n-3-card" "Show More"); then "$POINTER" click "$x" "$y"; sleep 2; shot "$n-4-more"; fi
  if [[ -n "$parameter" ]]; then
    if read -r x y _ < <(words "$n-3-card" "$parameter"); then "$POINTER" click "$x" "$y"; sleep 5; shot "$n-5-choices"
      if read -r x y _ < <(words "$n-5-choices" "$value"); then "$POINTER" click "$x" "$y"; sleep 2; else "$POINTER" key 53; fi
    fi
    shot "$n-6-chosen"
  fi
  # Runs without a folder: it asks for a saved one.
  "$POINTER" chord 15 cmd; sleep 6; shot "$n-7-asks"
  if read -r x y _ < <(words "$n-7-asks" "Pinned Demo"); then "$POINTER" click "$x" "$y"; sleep 1; shot "$n-8-picked"
    if read -r x y _ < <(words "$n-8-picked" "Done"); then "$POINTER" click "$x" "$y"; fi
  fi
  for i in 1 2 3; do sleep 4; shot "$n-9-after-$i"; for w in Allow "Always Allow" Done; do if read -r x y _ < <(words "$n-9-after-$i" "$w"); then echo "$n: clicked $w"; "$POINTER" click "$x" "$y"; break; fi; done; done
  echo "clipboard: $(pbpaste | head -c 200)"; ls "$PINNED"; cat "$STARTED" 2>/dev/null
}
try terminal "Open in Terminal" "" ""
killall Terminal; sleep 1
try agent "Start" "Agent" "Claude"
killall Terminal; sleep 1
try file "Create New" "Template" "Markdown"
try path "Copy Path" "" ""
# The saved folder in the sentence instead of the plain one
"$RH" recents; tail -5 "$HOME/Library/Logs/right-here/rh.log"
/usr/bin/log show --last 12m --style compact --predicate '(process == "RightHere" OR process == "BackgroundShortcutRunner" OR process == "Shortcuts" OR process == "linkd" OR process == "siriactionsd" OR process == "amfid" OR process == "launchservicesd" OR process == "runningboardd" OR process == "kernel") AND (eventMessage CONTAINS[c] "righthere" OR eventMessage CONTAINS[c] "right here" OR process == "BackgroundShortcutRunner")' 2>/dev/null | cut -c1-420 | tail -4000 > "$OUT/log.txt"
codesign -dv "$INSTALLED" 2>&1 | grep -E "Signature|TeamIdentifier|flags"
ls "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null
exit 0
