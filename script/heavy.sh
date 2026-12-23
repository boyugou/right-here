#!/usr/bin/env bash
#
# Run a command that keeps a Mac busy for minutes (a build of the app, the whole test suite) so that other work on it goes on:
#
#   ./script/heavy.sh swift test --filter PanelModelTests
#
# One such command runs at a time on this Mac, whichever checkout or project starts it here: a second one waits and says for what. It has a low priority and
# builds with JOBS processes (4 unless it is set). The scripts that build the app start themselves through this one. On a CI machine it only runs the command.

set -euo pipefail
[[ $# -gt 0 ]] || { echo "usage: heavy.sh <command> [argument...]" >&2; exit 2; }
if [[ "${CI:-}" == true || -n "${HEAVY_LOCK_HELD:-}" ]]; then exec "$@"; fi

# The folder of this account for temporary files, also when a caller has a TMPDIR of its own. The name says nothing of this project: another one can use the same lock.
# A test gives a folder of its own.
folder="${HEAVY_LOCK_FOLDER:-$(getconf DARWIN_USER_TEMP_DIR)}"
lock="$folder/heavy-build.lock"
holder="$folder/heavy-build.holder"
export HEAVY_LOCK_HELD=1 JOBS="${JOBS:-4}"

# lockf gives the lock back when the command ends, however it ends. -k keeps the file, so that everybody waits for the same one.
if ! lockf -k -s -t 0 "$lock" true; then
  echo "heavy.sh: waiting for: $(cat "$holder" 2>/dev/null || echo "another heavy command")" >&2
fi
# Whoever has the lock writes down what it runs, in one short line.
what="${*//$'\n'/ }"
exec lockf -k "$lock" bash -c 'printf "%s (process %s, since %s)\n" "$2" "$$" "$(date +%H:%M)" > "$1"; shift 2; exec nice -n 10 "$@"' heavy "$holder" "$(basename "$PWD"): ${what:0:120}" "$@"
