#!/usr/bin/env bash
#
# Take pictures of Right Here in the real Finder, on the desktop of a CI machine that is thrown away afterwards.
#
#   ./script/desktop_check.sh <Right Here.app> <folder for the pictures>
#
# It does what a new person does: installs the app in /Applications, presses Set Up in its window, right-clicks in Finder and chooses from the menu, answers
# macOS's questions, and uses the action panel. It moves the pointer and takes over the desktop, so it refuses to run anywhere but on a machine that GitHub
# hosts. It sends no Apple events: `open` shows the folder, and the place to click comes from the list of windows and the words on the screen. It checks what can be
# read: a terminal and an agent start in the folder, files are made, a path is copied, the doctor finds no fault. The pictures are for a person to look at.
# docs/development/MANUAL_CHECKS.md says how to start it.

set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/desktop/common.sh"

log "Installing"
swiftc -O "$ROOT/script/desktop/pointer.swift" -o "$POINTER"
ditto "$APP" "$INSTALLED"
"$RH" --version

# The registration says that the extension is on also when macOS stopped it (docs/decisions/0049).
extension_runs() { pgrep -f "$INSTALLED/Contents/PlugIns/FinderExtension.appex/" > /dev/null; }

# Says when the process comes and goes, in seconds from now, for so many seconds.
watch_extension() {
  local begin="$SECONDS" was="" now
  while [[ $((SECONDS - begin)) -lt "$1" ]]; do
    if extension_runs; then now="runs"; else now="does not run"; fi
    [[ "$now" == "$was" ]] || echo "  after $((SECONDS - begin)) s the extension $now"
    was="$now"
    sleep 0.2
  done
}

log "A folder to click in, and an agent"
DEMO="$HOME/Right Here Demo"
mkdir -p "$DEMO/Sources"
printf 'Notes\n' > "$DEMO/Notes.txt"
printf '# Read me\n' > "$DEMO/README.md"
install_agent
# Rows of a list are at known places.
defaults write com.apple.finder FXPreferredViewStyle -string Nlsv
killall Finder || true
sleep 5

log "The first run: Set Up in the window"
open "$INSTALLED"
sleep 8
click_words 00-first-run "Set Up" || FAULTS+=("the window of a new installation has no Set Up button")
# The machines have no other editor. On macOS 15 a pop-up button of macOS showed "Tex..." here.
"$POINTER" text "$OUT/00-first-run.png" TextEdit > /dev/null || FAULTS+=("the first run does not show the whole name of the editor")
for _ in {1..20}; do [[ -f "$HOME/.config/right-here/config.toml" ]] && break; sleep 2; done
sleep 10
shot 00b-set-up
[[ -f "$HOME/.config/right-here/config.toml" ]] || FAULTS+=("Set Up made no config file")
grep -v '^#' "$HOME/.config/right-here/config.toml" | grep . | tee "$OUT/config.txt" || true
"$RH" config get general.terminal || true
# The window shows the names of the menu's entries too, and they are to be found in the menu.
killall RightHere || FAULTS+=("Right Here did not run after its first setup")
sleep 1

open "$DEMO"
# The extension starts with the first look at a folder, and warms up.
sleep 8
shot 01-finder
read -r X Y WIDTH HEIGHT < <("$POINTER" window Finder)
echo "Finder window: $X $Y $WIDTH $HEIGHT"

# Goes through the open menu: rests on each entry, which opens its submenu, and clicks the last one.
through_menu() { # picture, entry, entry of its submenu...
  local picture="$1" step=1 parent=""
  shift
  while [[ $# -gt 1 ]]; do
    click_words "$picture-$step" "$1" move "$parent" || { close_menu; return 1; }
    # The submenu opens beside its entry, on the side where there is room, and can have an entry of the same name as the menu.
    parent="$COLUMN"
    sleep 1
    step=$((step + 1))
    shift
  done
  click_words "$picture-$step" "$1" click "$parent" || { close_menu; return 1; }
}
close_menu() { for _ in 1 2 3; do "$POINTER" key 53; done; }
# Right-clicks the empty part of the folder's window and chooses.
FOLDER="$DEMO"
choose() { # picture, entries
  open "$FOLDER"
  sleep 2
  "$POINTER" right-click $((X + WIDTH - 160)) $((Y + HEIGHT - 60))
  sleep 2
  through_menu "$@"
}
# The same on an item of the folder.
choose_on() { # name of the item, picture, entries
  local item="$1"
  shift
  open "$FOLDER"
  sleep 2
  click_words "$1-item" "$item" right-click || return 1
  sleep 2
  through_menu "$@"
}
agent_started() { for _ in {1..20}; do [[ ! -f "$STARTED" ]] || return 0; sleep 1; done; return 1; }
quit_terminal() { killall Terminal sleep || true; sleep 2; rm -f "$STARTED"; }
# Whether a shell has the folder as its own, some seconds after it was asked for.
shell_in_folder() {
  local folders
  for _ in {1..15}; do
    # lsof fails when one of the two shells does not run at all.
    folders="$(/usr/sbin/lsof -a -c zsh -c bash -d cwd -Fn 2>/dev/null || true)"
    [[ $'\n'"$folders"$'\n' != *$'\n'"n$FOLDER"$'\n'* ]] || return 0
    sleep 1
  done
  return 1
}

log "The Finder menu: a terminal in the folder"
choose 02-menu-background "Open in Terminal" || FAULTS+=("the Finder menu has no Open in Terminal")
shell_in_folder || FAULTS+=("Open in Terminal started no shell in the folder")
shot 02b-terminal
killall Terminal || true
sleep 2

log "The Finder menu: a new file, from a submenu"
choose 02c-menu-new "New File" "Text Document" || FAULTS+=("the Finder menu has no New File with a Text Document")
sleep 4
shot 02d-new-file
MADE="$(find "$DEMO" -maxdepth 1 -name '*.txt' ! -name Notes.txt)"
echo "made: $MADE"
[[ -f "$MADE" ]] || FAULTS+=("New File in the Finder menu made no text file")
[[ ! -f "$MADE" ]] || rm "$MADE"

log "The Finder menu: an agent, and macOS's question"
choose 02e-menu-agent "Claude Code Here" || FAULTS+=("the Finder menu has no Claude Code Here")
sleep 3
click_words 02f-agent-question "Allow" || FAULTS+=("macOS did not ask whether the terminal may be controlled")
for _ in {1..20}; do [[ -f "$STARTED" ]] && break; sleep 1; done
shot 02g-agent
[[ "$(head -n 1 "$STARTED" 2>/dev/null)" == "$DEMO" ]] || FAULTS+=("Claude Code Here did not start the agent in the folder")
WINDOWS="$("$POINTER" windows Terminal)"
[[ "$WINDOWS" == 1 ]] || FAULTS+=("Terminal has $WINDOWS windows after one agent was started in it")
[[ "$("$POINTER" front)" == Terminal ]] || FAULTS+=("the window of the agent is not in front")
killall Terminal || true
sleep 2

log "The Finder menu in Documents, which macOS protects"
FOLDER="$HOME/Documents/Right Here Demo"
mkdir -p "$FOLDER"
choose 02h-menu-documents "Open in Terminal" || FAULTS+=("the Finder menu has no Open in Terminal in Documents")
sleep 3
shot 02i-documents-terminal
shell_in_folder || FAULTS+=("Open in Terminal started no shell in a folder in Documents")
choose 02j-menu-documents-new "New File" "Text Document" || FAULTS+=("the Finder menu has no New File in Documents")
sleep 4
shot 02k-documents-new-file
[[ -n "$(find "$FOLDER" -name '*.txt')" ]] || FAULTS+=("New File made no text file in a folder in Documents")
tail -n 5 "$HOME/Library/Logs/right-here/rh.log" || true
quit_terminal

for place in Desktop Downloads; do
  log "The Finder menu in $place, which macOS protects"
  FOLDER="$HOME/$place/Right Here Demo"
  mkdir -p "$FOLDER"
  choose "02l-menu-$place" "Open in Terminal" || FAULTS+=("the Finder menu has no Open in Terminal in $place")
  shell_in_folder || FAULTS+=("Open in Terminal started no shell in a folder in $place")
  shot "02m-$place-terminal"
  quit_terminal
  choose "02n-menu-$place-agent" "Claude Code Here" || FAULTS+=("the Finder menu has no Claude Code Here in $place")
  agent_started || FAULTS+=("Claude Code Here started no agent in $place")
  shot "02o-$place-agent"
  [[ "$(head -n 1 "$STARTED" 2>/dev/null)" == "$FOLDER" ]] || FAULTS+=("Claude Code Here did not start the agent in the folder in $place")
  quit_terminal
done
FOLDER="$DEMO"
open "$DEMO"
sleep 2

log "The Finder menu of a file: a prompt for the agent"
rm -f "$STARTED"
choose_on Notes.txt 03-menu-file "More Agent Options" "Agent Presets" Review || FAULTS+=("the Finder menu of a file has no Review among the Agent Presets")
agent_started || FAULTS+=("an agent preset started no agent")
cat "$STARTED" || true
shot 03b-preset
[[ "$(head -n 1 "$STARTED" 2>/dev/null)" == "$DEMO" ]] && grep -qF Notes.txt "$STARTED" || FAULTS+=("the agent preset does not name the selected file")
quit_terminal

log "The Finder menu of a folder has no presets, which are for files"
! choose_on Sources 03c-menu-folder "More Agent Options" "Agent Presets" Review || FAULTS+=("the Finder menu of a folder offers the Agent Presets")
quit_terminal

# macOS leaves a new Quick Action out until it is switched on, which setup does. The menu itself has a line of the same name.
log "A Quick Action that starts an agent"
QUICK="$(plutil -extract NSServices.0.NSMenuItem.default raw "$HOME/Library/Services/Right Here - Claude Code Here.workflow/Contents/Info.plist" || true)"
choose_on Sources 03d-quick-action "Quick Actions" "${QUICK:-Claude Code Here}" || FAULTS+=("Finder shows no Quick Action for the agent")
sleep 3
# Another program runs it, so macOS may ask again.
if ! agent_started; then click_words 03e-quick-action-question Allow || true; fi
agent_started || FAULTS+=("the Quick Action started no agent")
shot 03f-quick-action
[[ "$(head -n 1 "$STARTED" 2>/dev/null)" == "$DEMO/Sources" ]] || FAULTS+=("the Quick Action did not start the agent in the folder")
quit_terminal
open "$DEMO"
sleep 2

PANEL_LOG='subsystem == "com.boyugou.righthere.Panel"'
press_panel_key() { "$POINTER" chord 37 cmd+shift; }
type_keys() { for code in "$@"; do "$POINTER" key "$code"; done; }
# A published version may be from before the panel.
if [[ -d "$INSTALLED/Contents/Helpers/RightHerePanel.app" ]]; then
  # Before the panel may control Finder: the menu says what is selected.
  log "Ask an Agent in the Finder menu of a file"
  rm -f "$STARTED"
  choose_on Notes.txt 03g-menu-ask "Ask an Agent" || FAULTS+=("the Finder menu of a file has no Ask an Agent")
  sleep 4
  # e x p l a i n: one word is enough here
  type_keys 14 7 35 37 0 34 45
  sleep 1
  shot 03h-ask-typed
  "$POINTER" key 36
  sleep 3
  # The menu may control the terminal already, and macOS has not asked again for the panel so far.
  if ! agent_started; then click_words 03i-ask-question Allow || true; fi
  agent_started || FAULTS+=("Ask an Agent in the Finder menu started no agent")
  shot 03j-ask-agent
  tee "$OUT/ask.txt" < "$STARTED" || true
  [[ "$(sed -n 2p "$STARTED" 2>/dev/null)" == "explain @Notes.txt" ]] || FAULTS+=("the agent did not get the request of Ask an Agent with the selected file")
  quit_terminal
  open "$DEMO"
  sleep 2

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

  log "The key of the action panel, held down"
  open "$DEMO"
  sleep 2
  "$POINTER" chord 37 cmd+shift 2
  sleep 1
  shot 07b-panel-key-held
  # One that was closed and opened again is there too, so the log says whether it stayed.
  if pgrep -q RightHerePanel; then "$POINTER" key 53; else FAULTS+=("the action panel is gone after its key was held down"); fi
  ! /usr/bin/log show --last 8s --style compact --predicate "$PANEL_LOG" | grep "closed by its key" || FAULTS+=("the key of the action panel closed it when it was held down")
  sleep 1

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

  log "The action panel remembers a choice: another text file, twice"
  text_files() { find "$DEMO" -maxdepth 1 -name '*.txt' | wc -l; }
  BEFORE="$(text_files)"
  press_panel_key
  sleep 3
  # f i l e: File Name is the first row, and Text Document of New File the second.
  type_keys 3 34 37 14
  sleep 1
  shot 09c-panel-first-choice
  "$POINTER" key 125
  sleep 1
  "$POINTER" key 36
  sleep 4
  press_panel_key
  sleep 3
  type_keys 3 34 37 14
  sleep 1
  shot 09d-panel-remembered
  "$POINTER" key 36
  sleep 4
  cat "$HOME/.config/right-here/panel.json" | tee "$OUT/panel.json" || true
  echo
  [[ "$(text_files)" -eq $((BEFORE + 2)) ]] || FAULTS+=("the action panel did not remember the choice for the same letters")

  log "The action panel asks an agent about a file"
  quit_terminal
  open "$DEMO"
  sleep 2
  "$POINTER" click $((X + 300)) $((Y + 95))
  sleep 1
  press_panel_key
  sleep 3
  # w h a t   i s   t h i s
  type_keys 13 4 0 17 49 34 1 49 17 4 34 1
  sleep 1
  shot 09e-panel-request
  "$POINTER" key 36
  # The permissions were reset above, so macOS asks about the terminal again.
  if ! agent_started; then click_words 09f-panel-request-question Allow || true; fi
  agent_started || FAULTS+=("the action panel started no agent with a request")
  shot 09g-panel-request-agent
  tee "$OUT/request.txt" < "$STARTED" || true
  [[ "$(sed -n 2p "$STARTED" 2>/dev/null)" == "what is this @Notes.txt" ]] || FAULTS+=("the agent did not get the request with the selected file")
  quit_terminal
  open "$DEMO"
  sleep 2

  log "Ask an Agent while another app than Finder is in front"
  rm -f "$STARTED"
  open -a Calculator
  sleep 3
  FRONT="$("$POINTER" front)"
  "$RH" run ask "$DEMO/Notes.txt"
  sleep 3
  shot 09h-ask-elsewhere
  echo "RESULT ask-elsewhere: in front was $FRONT, panel: $(pgrep RightHerePanel || echo none)"
  # l i s t
  type_keys 37 34 1 17
  sleep 1
  "$POINTER" key 36
  if ! agent_started; then click_words 09i-ask-elsewhere-question Allow || true; fi
  agent_started || FAULTS+=("Ask an Agent started no agent while another app than Finder was in front")
  [[ "$(sed -n 2p "$STARTED" 2>/dev/null)" == "list @Notes.txt" ]] || FAULTS+=("the agent did not get the request that was typed while another app than Finder was in front")
  quit_terminal
  killall Calculator || true
  open "$DEMO"
  sleep 2

  log "The action panel for 1000 files: their paths"
  MANY="$HOME/Many Files"
  mkdir "$MANY"
  (cd "$MANY" && for i in {1..1000}; do : > "file $i.txt"; done)
  open "$MANY"
  sleep 4
  "$POINTER" chord 0 cmd
  sleep 2
  press_panel_key
  sleep 2
  # a b s
  type_keys 0 11 1
  sleep 1
  "$POINTER" key 36
  # The action waits for Finder's answer, which took 22 seconds with a question for each file.
  sleep 8
  shot 09j-panel-many-files
  echo "RESULT many-files: $(pbpaste | grep -c "^$MANY/file") paths"
  [[ "$(pbpaste | grep -c "^$MANY/file")" -eq 1000 ]] || FAULTS+=("the action panel did not copy the paths of 1000 selected files within some seconds")
  open "$DEMO"
  sleep 2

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
NEWEST=""
for _ in {1..5}; do
  ANSWER="$("$RH" update --check --json || true)"
  echo "$ANSWER"
  # 1.5 asks GitHub's API, which answers one network address 60 times an hour. The machines of GitHub share theirs.
  [[ "$ANSWER" == *updateAvailable* ]] && break
  sleep 45
done
[[ "$ANSWER" == *updateAvailable* ]] || FAULTS+=("GitHub did not say which version is the newest")
if [[ "$ANSWER" =~ \"newest\"\ *:\ *\"([0-9]+\.[0-9]+\.[0-9]+)\" ]]; then NEWEST="${BASH_REMATCH[1]}"; fi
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
  extension_runs || FAULTS+=("Finder does not run the extension after the update")
  open "$DEMO"
  sleep 5
  "$POINTER" right-click $((X + WIDTH - 160)) $((Y + HEIGHT - 60))
  sleep 3
  shot 13-menu-after-update
  "$POINTER" key 53
  sleep 1
  # What an older version installed is switched on by the update.
  rm -f "$STARTED"
  choose_on Sources 14-quick-action-after-update "Quick Actions" "${QUICK:-Claude Code Here}" || FAULTS+=("Finder shows no Quick Action after the update")
  if ! agent_started; then click_words 14b-quick-action-question Allow || true; fi
  agent_started || FAULTS+=("the Quick Action started no agent after the update")
  quit_terminal
fi

# A field makes its change when it is left, and neither leaves it. 1.5 lost the text.
type_and() { # picture, the key that ends the app with Command, what the command is then
  open "$INSTALLED"
  sleep 4
  click_words "$1-agents" Agents || return 1
  sleep 1
  local x y start wx wy width height
  shot "$1-list"
  read -r x y start < <("$POINTER" text "$OUT/$1-list.png" "Claude Code") || { echo "no Claude Code in $1-list"; return 1; }
  read -r wx wy width height < <("$POINTER" window "Right Here")
  # The arrow at the end of the agent's row opens its options, and so does the margin beside it: where macOS always shows the scroll bar, as on these machines,
  # this is the margin, 13 points right of the arrow.
  "$POINTER" click $((wx + width - 57)) "$y"
  sleep 2
  shot "$1-field"
  read -r x y start < <("$POINTER" text "$OUT/$1-field.png" Command) || { echo "no Command in $1-field"; return 1; }
  # The field ends near the right edge of the window. The end of the line is Command and the right arrow, and 7 is the X.
  "$POINTER" click $((wx + width - 160)) "$y"
  "$POINTER" chord 124 cmd
  "$POINTER" key 7
  sleep 1
  shot "$1-typed"
  "$POINTER" chord "$2" cmd
  for _ in {1..20}; do pgrep -x RightHere > /dev/null || break; sleep 1; done
  ! pgrep -x RightHere > /dev/null || { echo "Right Here still runs"; shot "$1-still-runs"; return 1; }
  [[ "$("$RH" config get agent.claude.command)" == "\"$3\"" ]]
}
if [[ -d "$INSTALLED/Contents/Helpers/RightHerePanel.app" ]]; then
  log "What was typed in a field, when the app is quit and when its window is closed"
  type_and 15-quit 12 claudex || FAULTS+=("quitting the app lost what was typed in a field")
  type_and 16-close 13 claudexx || FAULTS+=("closing the window lost what was typed in a field")
  "$RH" config get agent.claude.command || true
  "$RH" config unset agent.claude.command || true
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

log "Set up on the command line, with the app opened at once"
killall RightHere || true
"$RH" uninstall
rm -rf "$INSTALLED"
sleep 2
ditto "$APP" "$INSTALLED"
"$RH" setup --terminal terminal --editor textedit --agents claude
open "$INSTALLED"
watch_extension 20
open "$DEMO"
sleep 2
extension_runs || FAULTS+=("Finder does not run the extension when the app is opened right after rh setup")
finish
