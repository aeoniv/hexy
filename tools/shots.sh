#!/usr/bin/env bash
# One picture of each of the eight states (tools/shots.gd), with a real renderer.
# Usage: tools/shots.sh <root> <out folder> [--after-allow] [--size=WxH] [--limit=<s>] [--without=<gesture,...>]
#   <root>        the project folder (a worktree)
#   <out folder>  state-01.png .. state-08.png are written here
# Needs $GODOT (the console exe), else `git config hexy.godot`. The project
# must have been imported once (godot --headless --path <root> --import).
# The Godot profile is redirected to a scratch folder, emptied before every
# run, so the pictures are of a fresh install and the real profile is never
# touched (APPDATA, LOCALAPPDATA, XDG_DATA_HOME, as D:/ix64-work/hexy-build/run1.sh does):
#   HEXY_SHOTS_PROFILE  its parent (default D:/ix64-work/hexy-build/tmp)
#   HEXY_SHOTS_TIMEOUT  seconds before the process is killed (default 150)
# A window opens on the desktop for the length of the run (ten to sixty seconds, by the machine load),
# small, and does not take the keyboard focus.
# Exit 0 only when all eight pictures are in <out folder>; a state that could not
# be reached is named on stderr and the exit code is 1.
set -u
if [ $# -lt 2 ]; then
  echo "usage: tools/shots.sh <root> <out folder> [--after-allow] [--size=WxH] [--limit=<s>] [--without=<gesture,...>]" >&2
  exit 2
fi
ROOT="$1"; OUT="$2"; shift 2
GODOT_EXE="${GODOT:-$(git -C "$ROOT" config hexy.godot 2>/dev/null)}"
if [ -z "$GODOT_EXE" ]; then
  echo "shots: no Godot: set GODOT to the console exe or git config hexy.godot" >&2
  exit 2
fi
if [ ! -f "$ROOT/project.godot" ]; then
  echo "shots: $ROOT is not a Godot project folder" >&2
  exit 2
fi
mkdir -p "$OUT" || exit 2
abs() { (cd "$1" && { pwd -W 2>/dev/null || pwd; }); }
ROOT_ABS="$(abs "$ROOT")"
OUT_ABS="$(abs "$OUT")"

MODE="fresh"
for a in "$@"; do [ "$a" = "--after-allow" ] && MODE="after-allow"; done
BASE="${HEXY_SHOTS_PROFILE:-D:/ix64-work/hexy-build/tmp}"
case "$BASE" in
  [Cc]:*|/[Cc]/*) echo "shots: drive C: is full: set HEXY_SHOTS_PROFILE to a folder on another drive" >&2; exit 2 ;;
esac
T="$BASE/shots-profile-$MODE"
# The one folder this removes is the profile named just above.
rm -rf "$T"
export APPDATA="$T/appdata" LOCALAPPDATA="$T/local" XDG_DATA_HOME="$T/xdg"
mkdir -p "$APPDATA" "$LOCALAPPDATA" "$XDG_DATA_HOME"
rm -f "$OUT_ABS"/state-0[1-8].png

LOG="$T/run.log"
# Godot's own output (engine warnings, the app's readout of page 01 every
# second) goes to the log; what the tool says is picked out of it below.
timeout "${HEXY_SHOTS_TIMEOUT:-150}" "$GODOT_EXE" --path "$ROOT_ABS" --resolution 206x458 \
  -s res://tools/shots.gd -- "$OUT_ABS" "$@" < /dev/null > "$LOG" 2>&1
RC=$?
grep '^shots' "$LOG" | grep -v '^shots: FAIL'
grep '^shots: FAIL' "$LOG" >&2
NAMED=$(grep -c '^shots: FAIL' "$LOG")
if [ $RC -eq 124 ]; then
  echo "shots: FAIL: killed by the wrapper's time limit (${HEXY_SHOTS_TIMEOUT:-150} s); full output in $LOG" >&2
  exit 1
fi
if [ $RC -ne 0 ]; then
  # The tool named what failed; only an exit it did not explain shows the log.
  if [ "$NAMED" -eq 0 ]; then
    echo "shots: FAIL: godot exited $RC with nothing named; the end of $LOG:" >&2
    tail -n 15 "$LOG" >&2
  fi
  exit 1
fi
N=0
for i in 1 2 3 4 5 6 7 8; do [ -s "$OUT_ABS/state-0$i.png" ] && N=$((N + 1)); done
if [ "$N" -ne 8 ]; then
  echo "shots: FAIL: exit 0 but only $N of 8 pictures are in $OUT_ABS" >&2
  exit 1
fi
exit 0
