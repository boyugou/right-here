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
  local n="$1" find="$2" parameter="$3" value="$4" second="${5:-}"
  echo "== $n"
  open -a Shortcuts; sleep 2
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
  # A system action after ours: it takes what ours gave back
  if [[ -n "$second" ]]; then
    if read -r x y _ < <(words "$n-1-new" "Search"); then
      "$POINTER" click "$x" "$y"; sleep 1; "$POINTER" chord 0 cmd; sleep 1; "$POINTER" type "${second%?}"; sleep 3; shot "$n-3b-found"
      # The field holds only the beginning, so the whole name is the row
      if read -r x y _ < <(words "$n-3b-found" "$second"); then "$POINTER" double-click "$x" "$y"; sleep 4; else echo "RESULT $n: no $second"; fi
      shot "$n-3c-two"
    fi
  fi
  # Runs with nothing chosen: it asks for one thing after the other, and each answer is a row and Done.
  "$POINTER" chord 15 cmd; sleep 6
  local step answered=""
  for step in 1 2 3 4 5 6 7; do
    shot "$n-7-step-$step"
    local hit=""
    for w in "Claude Code" "Markdown" "Pinned Demo"; do
      [[ "$answered" == *"|$w|"* ]] && continue
      if read -r x y _ < <(words "$n-7-step-$step" "$w"); then
        "$POINTER" click "$x" "$y"; sleep 1; shot "$n-7-step-$step-picked"; answered="$answered|$w|"; hit=yes; echo "$n: chose $w"
        if read -r x y _ < <(words "$n-7-step-$step-picked" "Done"); then "$POINTER" click "$x" "$y"; fi
        break
      fi
    done
    if [[ -z "$hit" ]]; then for w in "Always Allow" Allow Continue Done; do if read -r x y _ < <(words "$n-7-step-$step" "$w"); then echo "$n: clicked $w"; "$POINTER" click "$x" "$y"; hit=yes; break; fi; done; fi
    # A long card has its button below the screen
    if [[ -z "$hit" ]] && read -r x y _ < <(words "$n-7-step-$step" "Path copied"); then echo "$n: Return for the message"; "$POINTER" key 36; fi
    sleep 4
  done
  [[ -z "$second" ]] || { sleep 3; shot "$n-8-shown"; echo "== shown after $n:"; "$POINTER" text "$OUT/$n-8-shown.png" "untitled" 2>/dev/null; "$POINTER" text "$OUT/$n-8-shown.png" "Pinned Demo" 2>/dev/null; }
  echo "clipboard: $(pbpaste | head -c 200)"; ls "$PINNED"; cat "$STARTED" 2>/dev/null
}
pbcopy < /dev/null
# The path of the new file on the clipboard says that Copy Path was given the file.
try file "Create New" "" "" "Copy Path"
pbcopy < /dev/null
SHOW="Show Content"; [[ "$(sw_vers -productVersion)" != 15.* ]] || SHOW="Show Result"
try path "Copy Path" "" "" "$SHOW"
# The saved folder in the sentence instead of the plain one
"$RH" recents; tail -5 "$HOME/Library/Logs/right-here/rh.log"
/usr/bin/log show --last 12m --style compact --predicate '(process == "RightHere" OR process == "BackgroundShortcutRunner" OR process == "Shortcuts" OR process == "linkd" OR process == "siriactionsd" OR process == "amfid" OR process == "launchservicesd" OR process == "runningboardd" OR process == "kernel") AND (eventMessage CONTAINS[c] "righthere" OR eventMessage CONTAINS[c] "right here" OR process == "BackgroundShortcutRunner")' 2>/dev/null | cut -c1-420 | tail -4000 > "$OUT/log.txt"
codesign -dv "$INSTALLED" 2>&1 | grep -E "Signature|TeamIdentifier|flags"
ls "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null
exit 0
