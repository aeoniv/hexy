#!/usr/bin/env bash
# Local test gate. Usage: tools/gate.sh [ROOT] [LABEL]
#   ROOT  project dir to test (default: repo containing this script)
#   LABEL ledger/log label (default: short sha of ROOT's HEAD)
# Env: GODOT (binary), HEXY_GATE=skip (explicit bypass, recorded as SKIPPED),
#      HEXY_GATE_OUT (output dir, default ROOT/build/gate).
set -u
ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
SHA="${2:-$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo nosha)}"
OUT="${HEXY_GATE_OUT:-$ROOT/build/gate}"
mkdir -p "$OUT"
NOW="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

if [ "${HEXY_GATE:-}" = "skip" ]; then
  echo "!!!!!! HEXY_GATE=skip -- TEST GATE BYPASSED for $SHA !!!!!!" >&2
  echo "$NOW $SHA SKIPPED" >> "$OUT/ledger.txt"
  exit 0
fi

G="${GODOT:-$(git -C "$ROOT" config hexy.godot 2>/dev/null || true)}"
if [ -z "$G" ]; then
  echo "gate: Godot not found. Set \$GODOT or run: git config hexy.godot <path-to-godot-binary>" >&2
  exit 2
fi
if [ ! -e "$G" ]; then echo "gate: Godot binary does not exist: $G" >&2; exit 2; fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export APPDATA="$TMP/appdata" XDG_DATA_HOME="$TMP/xdg" LOCALAPPDATA="$TMP/localappdata"
mkdir -p "$APPDATA" "$XDG_DATA_HOME" "$LOCALAPPDATA"

LOG="$OUT/$SHA.log"
{
  "$G" --headless --path "$ROOT" --import 2>&1 || true
  "$G" --headless --path "$ROOT" -s res://tools/run_tests.gd
} < /dev/null > "$LOG" 2>&1
RC=$?
cat "$LOG"
TOTAL="$(grep '^TOTAL' "$LOG" | tail -1)"
[ -n "$TOTAL" ] || { TOTAL="TOTAL none -- FAIL (no TOTAL line, rc=$RC)"; [ $RC -ne 0 ] || RC=1; }

# A file that failed in the full run is rerun once, alone and serially (timing
# tests trip under machine load). The gate turns green only if every failed file
# passes its rerun; the ledger names the files that needed it.
FAILED="$(grep -E '^FAIL ' "$LOG" | grep -oE 'res://[^ ]+' | sort -u | tr '
' ' ')"
if [ $RC -ne 0 ] && [ -n "$FAILED" ] && echo "$TOTAL" | grep -q '^TOTAL [0-9]'; then
  RLOG="$OUT/$SHA.rerun.log"
  # shellcheck disable=SC2086
  "$G" --headless --path "$ROOT" -s res://tools/run_tests.gd -- $FAILED < /dev/null > "$RLOG" 2>&1
  RRC=$?
  cat "$RLOG"
  if [ $RRC -eq 0 ] && grep '^TOTAL' "$RLOG" | tail -1 | grep -q -- '-- PASS'; then
    TOTAL="$TOTAL; RERUN ALONE PASS: $FAILED"
    RC=0
  else
    TOTAL="$TOTAL; RERUN ALONE FAIL: $FAILED"
  fi
fi
echo "$NOW $SHA $TOTAL" >> "$OUT/ledger.txt"
exit $RC
