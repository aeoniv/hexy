#!/usr/bin/env bash
# Usage: tools/install_gate.sh [path-to-godot]   (else $GODOT)
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
G="${1:-${GODOT:-}}"
[ -n "$G" ] || { echo "usage: install_gate.sh <godot-binary> (or set GODOT)" >&2; exit 2; }
git -C "$ROOT" config core.hooksPath tools/hooks
git -C "$ROOT" config hexy.godot "$G"
chmod +x "$ROOT"/tools/gate.sh "$ROOT"/tools/hooks/* 2>/dev/null || true
GODOT="$G" exec "$ROOT/tools/gate.sh"
