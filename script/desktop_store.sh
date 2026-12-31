#!/usr/bin/env bash
#
# Use the App Store edition in the real Finder, on the desktop of a CI machine that is thrown away afterwards.
#
#   ./script/desktop_store.sh <Right Here for Finder.app> <folder for the pictures>
#
# It chooses from the Finder menu, lets the app have a folder, opens items in a terminal and an editor, brings a selection to the window by the menu and by the key of
# the service, asks an agent, makes a file and copies the link of a file in a git repository. The app is in its sandbox, so this shows what macOS lets it do. Like
# script/desktop_check.sh it moves the pointer and takes over the desktop, sends no Apple events, and refuses to run anywhere but on a machine that GitHub hosts
# (docs/decisions/0044 and 0055).

set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/desktop/common.sh"
INSTALLED="/Applications/Right Here for Finder.app"
EXTENSION="$INSTALLED/Contents/PlugIns/StoreFinderExtension.appex"

log "Installing"
swiftc -O "$ROOT/script/desktop/pointer.swift" -o "$POINTER"
ditto "$APP" "$INSTALLED"
# The app and its extension share a group whose name starts with the developer's team, and this build has no team: it gets one that is made up. Without a group each
# of the two would have settings of its own.
sign() { # bundle, entitlements
  sed 's/\$(TeamIdentifierPrefix)/ABCDE12345./' "$ROOT/$2" > "$RUNNER_TEMP/entitlements.plist"
  codesign --force --sign - --entitlements "$RUNNER_TEMP/entitlements.plist" "$1"
}
sign "$EXTENSION" Apps/FinderExtension/FinderExtensionAppStore.entitlements
sign "$INSTALLED" Apps/RightHere/RightHereAppStore.entitlements
codesign -d --entitlements - "$INSTALLED" 2>/dev/null | tee "$OUT/entitlements.txt" || true

log "A project to click in, and an agent that answers to Claude Code's link"
DEMO="$HOME/Field Guide"
mkdir -p "$DEMO/Chapters"
printf 'Herons\n' > "$DEMO/Herons.md"
printf 'Egrets\n' > "$DEMO/Chapters/Egrets.md"
(cd "$DEMO" && git init -q -b main && git remote add origin https://github.com/ann/guide.git && git add . \
  && git -c user.name=Ann -c user.email=ann commit -qm One && git update-ref refs/remotes/origin/main HEAD)
ASKED="$HOME/agent-asked.txt"
AGENT="/Applications/Claude Code URL Handler.app"
sudo mkdir -p "$AGENT/Contents/MacOS"
sudo chown -R "$USER" "$AGENT"
cat > "$OUT/agent.swift" <<'S'
import AppKit
final class Delegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, open urls: [URL]) {
        try? Data((urls.map(\.absoluteString).joined(separator: "\n") + "\n").utf8).write(to: URL(filePath: NSHomeDirectory() + "/agent-asked.txt"))
        NSApp.terminate(nil)
    }
}
let delegate = Delegate()
NSApplication.shared.delegate = delegate
NSApp.run()
S
swiftc -O "$OUT/agent.swift" -o "$AGENT/Contents/MacOS/agent"
rm "$OUT/agent.swift"
/usr/libexec/PlistBuddy -c "Add :CFBundleIdentifier string com.anthropic.claude-code-url-handler" -c "Add :CFBundleExecutable string agent" -c "Add :CFBundlePackageType string APPL" \
  -c "Add :LSUIElement bool true" -c "Add :CFBundleURLTypes array" -c "Add :CFBundleURLTypes:0:CFBundleURLName string claude" \
  -c "Add :CFBundleURLTypes:0:CFBundleURLSchemes array" -c "Add :CFBundleURLTypes:0:CFBundleURLSchemes:0 string claude-cli" "$AGENT/Contents/Info.plist" > /dev/null
codesign --force --sign - "$AGENT"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LSREGISTER" -f "$AGENT" "$INSTALLED"
# Rows of a list are at known places.
defaults write com.apple.finder FXPreferredViewStyle -string Nlsv

shows() { # picture, words: whether they are on the screen by now
  click_words "$1" "$2" move
}
# Only the interactive login shell started by Terminal can leave this receipt. lsof -c bash
# misses a login shell named -bash, and a build shell in the same folder proves nothing.
RECEIPT="$HOME/terminal-start.txt"
for profile in .bash_profile .zprofile; do
  cat >> "$HOME/$profile" <<'S'

if [ "${TERM_PROGRAM:-}" = Apple_Terminal ] && [ -t 0 ]; then
  printf 'Working directory: %s\n' "$PWD"
  printf '%s\n' "$PWD" > "$HOME/terminal-start.txt"
fi
S
done

extension_pid() { pgrep -f "^$EXTENSION/Contents/MacOS/StoreFinderExtension( |$)" | head -1; }
wait_for_extension() {
  local pid
  for _ in {1..15}; do
    pid="$(extension_pid || true)"
    if [[ -n "$pid" && "$pid" != "$1" ]]; then
      echo "Finder extension pid $pid (previous: ${1:-none})"
      return 0
    fi
    sleep 1
  done
  pluginkit -m -i com.boyugou.righthere.store.FinderExtension || true
  return 1
}

log "The window, with nothing selected"
open "$INSTALLED"
sleep 8
shot 01-window
click_words 01-window "Choose Files or Folders" move || FAULTS+=("the window of a new installation offers no files to choose")
pluginkit -e use -i com.boyugou.righthere.store.FinderExtension
/System/Library/CoreServices/pbs -flush || true
killall Finder || true
sleep 5
open "$DEMO"
sleep 8
wait_for_extension "" || { FAULTS+=("the Finder extension does not run"); finish; }
# As after a visit to System Settings.
open "$INSTALLED"
sleep 3
shows 01b-window "Choose Folder" || FAULTS+=("the window does not see that the extension was switched on")

close_menu() { for _ in 1 2 3; do "$POINTER" key 53; done; }
through_menu() { # picture, entry, entry of its submenu...
  local picture="$1" step=1 parent=""
  shift
  while [[ $# -gt 1 ]]; do
    click_words "$picture-$step" "$1" move "$parent" || { close_menu; return 1; }
    parent="$COLUMN"
    sleep 1
    step=$((step + 1))
    shift
  done
  click_words "$picture-$step" "$1" click "$parent" || { close_menu; return 1; }
}
choose() { # picture, entries: in the menu of the folder's empty part
  open "$DEMO"
  sleep 2
  local X Y WIDTH HEIGHT
  read -r X Y WIDTH HEIGHT < <("$POINTER" window Finder) || return 1
  "$POINTER" right-click $((X + WIDTH - 160)) $((Y + HEIGHT - 60))
  sleep 2
  through_menu "$@"
}
choose_on() { # item, picture, entries
  local item="$1"
  shift
  open "$DEMO"
  sleep 2
  click_words "$1-item" "$item" right-click || return 1
  sleep 2
  through_menu "$@"
}
type_keys() { for code in "$@"; do "$POINTER" key "$code"; done; }
copied() { # what, by when: whether the clipboard has it
  for _ in {1..15}; do [[ "$(pbpaste)" != "$1" ]] || return 0; sleep 1; done
  echo "the clipboard has: $(pbpaste)"
  return 1
}

started_in() { # folder: whether a shell was started in it, by when. Ends the terminal.
  local found=1
  for _ in {1..12}; do
    if [[ -f "$RECEIPT" && "$(cat "$RECEIPT")" == "$1" ]]; then found=0; break; fi
    sleep 1
  done
  if [[ "$2" == 02c-terminal ]]; then sleep 5; fi
  shot "$2"
  if [[ -f "$RECEIPT" ]]; then mv "$RECEIPT" "$OUT/$2-cwd.txt"; fi
  killall Terminal 2>/dev/null || true
  sleep 2
  if pgrep -x Terminal >/dev/null; then FAULTS+=("Terminal did not quit after $2"); fi
  return $found
}
app_runs() { pgrep -f "^$INSTALLED/Contents/MacOS/" >/dev/null; }

# Capture the real first grant and launch, without the agent fixture or test tooling.
screencapture -x -v -V 40 -k "$OUT/finder.mov" &
recorder=$!
stop_recording() {
  kill -INT "$recorder" 2>/dev/null || true
  wait "$recorder" || echo "Check the video before using it"
}
trap stop_recording EXIT

log "A terminal in the folder: the first time macOS wants to know which folder the app may open"
choose 02-menu-folder "Open in Terminal" || FAULTS+=("the Finder menu has no Open in Terminal")
shows 02b-panel "Choose a folder whose contents" || { FAULTS+=("the app does not ask which folder it may open"); finish; }
"$POINTER" key 36
started_in "$DEMO" 02c-terminal || FAULTS+=("Open in Terminal started no shell in the folder after the person chose one")

stop_recording
trap - EXIT
log "From then on the extension opens items itself, without the app"
killall "Right Here for Finder" || true
sleep 2
choose 02d-menu-folder "Open in Terminal" || FAULTS+=("the Finder menu disappeared when the app quit")
started_in "$DEMO" 02e-terminal || FAULTS+=("Open in Terminal started no shell in the folder without the app")
if app_runs; then FAULTS+=("the app was started for an item that the extension may open"); fi
previous="$(extension_pid)"
kill "$previous"
# Finder owns the extension lifetime. Some hosts leave a terminated plug-in unloaded
# until the next Finder session. Never toggle the extension or reopen the granting app.
if ! wait_for_extension "$previous"; then
  log "Finder did not restart the extension on its own. Starting a new Finder session"
  killall Finder
  sleep 5
  open "$DEMO"
  wait_for_extension "$previous" || { FAULTS+=("no new extension after Finder restarted"); finish; }
fi
sleep 3
choose 02f-menu-folder "Open in Terminal" || { FAULTS+=("no Open in Terminal after restart"); finish; }
started_in "$DEMO" 02g-terminal || FAULTS+=("the extension lost the folder when it was started again")
if app_runs; then FAULTS+=("the app was started for an item that the extension may open, after a new start of the extension"); fi

log "An editor in a sandbox of its own, which has to save"
screencapture -x -v -V 36 -k "$OUT/editor.mov" &
recorder=$!
trap stop_recording EXIT
choose_on Herons.md 02h-menu-file "Open in TextEdit" || FAULTS+=("the Finder menu has no Open in TextEdit")
sleep 6
[[ "$("$POINTER" front)" == TextEdit ]] || { shot 02i-editor; FAULTS+=("TextEdit did not come to the front"); finish; }
"$POINTER" chord 124 cmd
# space w a d e .
type_keys 49 13 0 2 14 47
"$POINTER" chord 1 cmd
sleep 3
shot 02i-editor
grep -qxF 'Herons wade.' "$DEMO/Herons.md" || FAULTS+=("the editor did not save the file it was handed")
stop_recording
trap - EXIT
killall TextEdit || true
(cd "$DEMO" && git checkout -q -- Herons.md)
sleep 2

log "Paths of a file: from the git root, and from home"
choose_on Herons.md 03-menu-file "Copy Path" "Path from Git Root" || FAULTS+=("the Finder menu has no Path from Git Root")
copied Herons.md || FAULTS+=("the path from the git root is another one")
choose_on Herons.md 03b-menu-file "Copy Path" "Path from Home" || FAULTS+=("the Finder menu has no Path from Home")
copied "~/Field Guide/Herons.md" || FAULTS+=("the path from home is another one")

log "Ask an Agent, from the Finder menu"
choose_on Herons.md 04-menu-ask "Ask an Agent" || FAULTS+=("the Finder menu has no Ask an Agent")
sleep 5
shot 04b-ask
# e x p l a i n
type_keys 14 7 35 37 0 34 45
sleep 1
shot 04c-ask-typed
"$POINTER" key 36
for _ in {1..15}; do [[ -f "$ASKED" ]] && break; sleep 1; done
cat "$ASKED" || true
[[ "$(cat "$ASKED" 2>/dev/null)" == "claude-cli://open?cwd=%2FUsers%2F$USER%2FField%20Guide&q=explain%20%40Herons.md" ]] || FAULTS+=("the agent did not get the request with the selected file")
shot 04d-asked

log "The window, from the menu of the folder and by the key of the service"
choose 05-menu-window "Right Here for Finder" || FAULTS+=("the Finder menu does not lead to the window")
sleep 4
shows 05b-window "Field Guide" || FAULTS+=("the window does not show the selected folder")
[[ "$("$POINTER" front)" == "Right Here for Finder" ]] || FAULTS+=("the Finder menu did not bring the window to the front")
bring() { # folder, item, picture: to the window, by the key
  local X Y WIDTH HEIGHT
  open "$1"
  sleep 2
  # Clicking an already selected name starts inline renaming. Deselect on an
  # empty row first, including when returning to the same Atlas window.
  read -r X Y WIDTH HEIGHT < <("$POINTER" window Finder)
  "$POINTER" click $((X + WIDTH - 160)) $((Y + HEIGHT - 70))
  click_words "$3-item" "$2" click || { FAULTS+=("cannot select $2 for the service"); finish; }
  sleep 1
  "$POINTER" chord 38 cmd+shift
  for _ in {1..15}; do
    if [[ "$("$POINTER" front)" == "Right Here for Finder" ]]; then break; fi
    sleep 1
  done
  sleep 1
  shot "$3"
  [[ "$("$POINTER" front)" == "Right Here for Finder" ]] || { FAULTS+=("the service did not bring $2 to the app"); finish; }
  shows "$3-selected" "$2" || { FAULTS+=("the service lost the selection of $2"); finish; }
}
bring "$DEMO" Chapters 05c-service

log "The link of a file in a repository: in the folder that was chosen, and in one that has to be chosen first"
link_of() { echo "https://github.com/ann/guide/blob/$(git -C "$1" rev-parse HEAD)/$2"; }
bring "$DEMO" Herons.md 06-window
printf nothing | pbcopy
"$POINTER" chord 37 cmd+alt
copied "$(link_of "$DEMO" Herons.md)" || FAULTS+=("the link of the file is not on the clipboard")
OUTSIDE="$(dirname "$HOME")/Shared/Atlas"
cp -R "$DEMO" "$OUTSIDE"
mv "$OUTSIDE/Herons.md" "$OUTSIDE/Coasts.md"
(cd "$OUTSIDE" && git add -A && git -c user.name=Ann -c user.email=ann commit -qm Two && git update-ref refs/remotes/origin/main HEAD)
bring "$OUTSIDE" Coasts.md 06b-window
printf nothing | pbcopy
"$POINTER" chord 37 cmd+alt
shows 06c-access "can read its git repository" || FAULTS+=("the app does not ask for the folder of the repository")
"$POINTER" key 36
copied "$(link_of "$OUTSIDE" Coasts.md)" || FAULTS+=("the link of the file is not on the clipboard after its folder was chosen")
shot 06d-link

log "The folder stays readable after the app quit"
killall "Right Here for Finder" || true
sleep 2
printf nothing | pbcopy
bring "$OUTSIDE" Coasts.md 07-window
"$POINTER" chord 37 cmd+alt
copied "$(link_of "$OUTSIDE" Coasts.md)" || FAULTS+=("the app asks for the folder again after it was opened again")
shot 07b-link

log "A new file, saved in the panel of macOS"
choose 08-menu-new "New File" "Markdown Document" || FAULTS+=("the Finder menu has no New File")
sleep 5
shot 08b-save
"$POINTER" key 36
sleep 4
shot 08c-saved
[[ "$(find "$DEMO" -maxdepth 1 -name '*.md' | wc -l)" -eq 2 ]] || FAULTS+=("New File made no file in the folder")

log "The Finder menu follows the settings"
open "$INSTALLED"
sleep 3
[[ "$("$POINTER" front)" == "Right Here for Finder" ]] || { FAULTS+=("the app could not be reopened"); finish; }
"$POINTER" chord 43 cmd
sleep 3
shot 09-settings
click_words 09b-settings "Claude Code" || FAULTS+=("the settings do not list the agent")
sleep 2
shot 09c-settings
open "$DEMO"
sleep 2
click_words 10-item Herons.md right-click || { FAULTS+=("cannot select Herons.md"); finish; }
shows 10-menu-hidden "Copy Path" || FAULTS+=("the extension menu is missing after the settings changed")
if "$POINTER" text "$OUT/10-menu-hidden.png" "Ask an Agent" 2>/dev/null; then FAULTS+=("the Finder menu still asks an agent after the settings switched it off"); fi
close_menu

log "Revoke the first folder, cancel the next request, then grant it again"
open "$INSTALLED"
sleep 2
click_words 11-window "Folder Access" || { FAULTS+=("no way to manage folders from the window"); finish; }
sleep 2
click_words 11b-folders "Remove Access" || { FAULTS+=("cannot remove a folder"); finish; }
sleep 2
shot 11c-removed
killall "Right Here for Finder"
sleep 2
choose 12-folder "Open in Terminal" || { FAULTS+=("no menu after revoking access"); finish; }
shows 12b-panel "Choose a folder whose contents" || { FAULTS+=("the extension kept access after removal"); finish; }
"$POINTER" key 53
sleep 2
if [[ -f "$RECEIPT" ]] || pgrep -x Terminal >/dev/null; then FAULTS+=("the cancelled request opened Terminal"); fi
choose 13-folder "Open in Terminal" || { FAULTS+=("no menu after cancelling"); finish; }
shows 13b-panel "Choose a folder whose contents" || { FAULTS+=("cancellation unexpectedly granted access"); finish; }
"$POINTER" key 36
started_in "$DEMO" 13c-terminal || FAULTS+=("the folder did not open after granting it again")

finish
