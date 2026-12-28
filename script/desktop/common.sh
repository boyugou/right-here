# What the checks on the desktop of a CI machine share. Sourced by script/desktop_check.sh, desktop_terminals.sh and desktop_store.sh, with the app and the
# folder for the pictures as the arguments. It moves the pointer and takes over the desktop, so it refuses to run anywhere but on a machine that GitHub hosts.

if [[ "${GITHUB_ACTIONS:-}" != true || "${RUNNER_ENVIRONMENT:-}" != github-hosted ]]; then
  echo "$(basename "$0"): only on a machine that GitHub hosts. It would take over this Mac's desktop." >&2
  exit 2
fi
APP="${1:?usage: $(basename "$0") <Right Here.app> <folder for the pictures>}"
OUT="${2:?usage: $(basename "$0") <Right Here.app> <folder for the pictures>}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
INSTALLED="/Applications/Right Here.app"
RH="$INSTALLED/Contents/Helpers/rh"
POINTER="$(mktemp -d)/pointer"
mkdir -p "$OUT"

log() { printf '\n==> %s\n' "$1"; }
shot() { screencapture -x "$OUT/$1.png" || echo "no picture $1"; }
# Takes a picture and clicks the words where they stand in it, so that no place of a button is written down here. Waits for them: the first start of the panel
# took 0.7 seconds on one machine and 2.8 on another, and macOS asks its question after that. The pointer can also only rest on them, which opens a submenu.
# COLUMN is where they start; given back, the words that start there are passed over.
COLUMN=""
click_words() { # picture, words, what the pointer does there, a column to pass over
  local x y start
  for _ in {1..10}; do
    shot "$1"
    if read -r x y start < <("$POINTER" text "$OUT/$1.png" "$2" ${4:+"$4"} 2>/dev/null); then
      "$POINTER" "${3:-click}" "$x" "$y"
      COLUMN="$start"
      return 0
    fi
    sleep 2
  done
  echo "no \"$2\" to click in $1"
  return 1
}
FAULTS=()
# Says what went wrong, and ends the check with it.
finish() {
  for fault in ${FAULTS[@]+"${FAULTS[@]}"}; do echo "error: $fault" >&2; done
  [[ ${#FAULTS[@]} -eq 0 ]]
}
# Stands in for Claude Code, and leaves word of where it was started.
STARTED="$HOME/agent-started.txt"
install_agent() {
  printf '#!/bin/sh\nprintf "%%s\\n" "$PWD" "$@" > "$HOME/agent-started.txt"\nexec sleep 600\n' > "$OUT/claude"
  sudo install -d /usr/local/bin
  sudo install -m 755 "$OUT/claude" /usr/local/bin/claude
  rm "$OUT/claude"
}
