#!/usr/bin/env bash
#
# Start agents in the real iTerm2, Ghostty and Alacritty from the Finder menu, on the desktop of a CI machine that is thrown away afterwards.
#
#   ./script/desktop_terminals.sh <Right Here.app> <folder for the pictures>
#
# It installs each terminal, chooses it as the default, clicks "Claude Code Here" in Finder and answers macOS's questions, once while the terminal does not run
# and once while it does. Then it tries the tab and the splits. It checks that the agent started in the folder, that the terminal's window is in front of
# Finder's, and that no empty window stands beside the first one. Terminal is in script/desktop_check.sh. WezTerm and kitty are not here: these machines have no
# OpenGL, and neither can draw a window. Like that script it refuses to run on anybody's Mac. docs/development/MANUAL_CHECKS.md says how to start it.

set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/desktop/common.sh"

ALACRITTY=0.16.1
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

log "Installing the terminals"
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1
brew install --quiet --cask iterm2 ghostty
curl -fsSL "https://github.com/alacritty/alacritty/releases/download/v$ALACRITTY/Alacritty-v$ALACRITTY.dmg" -o "$RUNNER_TEMP/alacritty.dmg"
hdiutil attach -quiet -nobrowse -mountpoint "$RUNNER_TEMP/alacritty" "$RUNNER_TEMP/alacritty.dmg"
ditto "$RUNNER_TEMP/alacritty/Alacritty.app" /Applications/Alacritty.app
for name in iTerm Ghostty Alacritty; do
  # Whoever uses a terminal has already told macOS once that the download may be opened.
  xattr -dr com.apple.quarantine "/Applications/$name.app" || true
  "$LSREGISTER" -f "/Applications/$name.app"
  echo "$name $(defaults read "/Applications/$name.app/Contents/Info.plist" CFBundleShortVersionString)"
done

log "Installing Right Here"
swiftc -O "$ROOT/script/desktop/pointer.swift" -o "$POINTER"
ditto "$APP" "$INSTALLED"
DEMO="$HOME/Right Here Demo"
mkdir -p "$DEMO"
install_agent
"$RH" setup --terminal iterm --editor textedit --agents claude > "$OUT/setup.txt"
defaults write com.apple.finder FXPreferredViewStyle -string Nlsv
killall Finder || true
sleep 5
open "$DEMO"
# The extension starts with the first look at a folder, and warms up.
sleep 8
read -r X Y WIDTH HEIGHT < <("$POINTER" window Finder)

# Waits for the agent, and answers what is asked before it can start: macOS's question about controlling the terminal, and iTerm2's about the network.
agent_starts() { # case
  local place
  for _ in {1..12}; do
    [[ ! -f "$STARTED" ]] || return 0
    screencapture -x "$OUT/question.png"
    if place="$("$POINTER" text "$OUT/question.png" Allow 2>/dev/null)"; then
      cp "$OUT/question.png" "$OUT/$1-question.png"
      # shellcheck disable=SC2086
      "$POINTER" click $place
    fi
    sleep 1
  done
  [[ -f "$STARTED" ]]
}
look() { # case, name of the terminal's process
  sleep 2
  shot "$1"
  echo "RESULT $1: $("$POINTER" windows "$2") windows, in front: $("$POINTER" front), agent in: $(head -n 1 "$STARTED" 2>/dev/null || echo nowhere)"
  [[ "$(head -n 1 "$STARTED" 2>/dev/null)" == "$DEMO" ]] || FAULTS+=("$1: the agent did not start in the folder")
  [[ "$("$POINTER" front)" == "$2" ]] || FAULTS+=("$1: the window of the agent is not in front")
}
click_agent() { # case, name of the terminal's process
  rm -f "$STARTED"
  open "$DEMO"
  sleep 2
  "$POINTER" right-click $((X + WIDTH - 160)) $((Y + HEIGHT - 60))
  sleep 2
  click_words "$1-menu" "Claude Code Here" || FAULTS+=("$1: the Finder menu has no Claude Code Here")
  agent_starts "$1" || true
  look "$1" "$2"
}
placement() { # terminal, how the config spells the place, name of the terminal's process
  local before
  before="$("$POINTER" windows "$3")"
  rm -f "$STARTED"
  "$RH" config set general.terminal_placement "$2" > /dev/null
  "$RH" run agent.claude -- "$DEMO"
  agent_starts "$1-$2" || true
  look "$1-$2" "$3"
  [[ "$("$POINTER" windows "$3")" == "$before" ]] || FAULTS+=("$1-$2: a window opened and not a $2")
}
terminal() { # id, name of its process, name of its windows' owner
  log "$1"
  "$RH" config set general.terminal "$1" > /dev/null
  "$RH" config set general.terminal_placement window > /dev/null
  click_agent "$1-first" "$3"
  [[ "$("$POINTER" windows "$3")" == 1 ]] || FAULTS+=("$1-first: $("$POINTER" windows "$3") windows for one agent")
  click_agent "$1-second" "$3"
  if [[ "$1" != alacritty ]]; then
    for place in tab split-right split-down; do placement "$1" "$place" "$3"; done
  fi
  killall "$2" sleep || true
  sleep 2
}
terminal iterm iTerm2 iTerm2
terminal ghostty ghostty Ghostty
terminal alacritty alacritty Alacritty

rm -f "$OUT/question.png"
tail -n 20 "$HOME/Library/Logs/right-here/rh.log" || true
finish
