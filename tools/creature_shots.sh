#!/usr/bin/env bash
# Usage: bash tools/creature_shots.sh <worktree> <output folder>
# Windowed real-renderer capture; same drive-D profile redirection as run1.sh.
set -euo pipefail
if [ "$#" -ne 2 ]; then
  echo "usage: bash tools/creature_shots.sh <worktree> <output folder>" >&2
  exit 2
fi
source /d/ix64-work/hexy-build/env.sh
WT="$1"; OUT="$2"
T="D:/ix64-work/hexy-build/tmp/b5a-creature-shots"
export APPDATA="$T/appdata" LOCALAPPDATA="$T/local" XDG_DATA_HOME="$T/xdg"
mkdir -p "$APPDATA" "$LOCALAPPDATA" "$XDG_DATA_HOME" "$OUT"
timeout 150 "$GODOT" --path "$WT" --resolution 206x458 -s res://tools/creature_shots.gd -- "$OUT"
