#!/usr/bin/env bash
# Debug port only. Never installs, changes permissions, or answers a dialog.
set -euo pipefail

if [[ $# -ne 2 || ! "$2" =~ ^[1-9][0-9]*$ ]]; then
    echo "usage: $0 <serial> <minutes>" >&2
    exit 2
fi
serial="$1"
minutes="$2"
package="app.ix64.hexy.port"
adb_cmd=(adb -s "$serial")
work="$(mktemp -d)"
cleanup() {
    "${adb_cmd[@]}" shell run-as "$package" sh -c 'rm -f files/keep_probe' >/dev/null 2>&1 || true
    rm -rf "$work"
}
trap cleanup EXIT

# Godot's Android user:// root is the app's private files directory.
"${adb_cmd[@]}" shell run-as "$package" sh -c 'touch files/keep_probe'
"${adb_cmd[@]}" shell am start -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -p "$package" >/dev/null
sleep 20
"${adb_cmd[@]}" shell input keyevent HOME
home_s="$("${adb_cmd[@]}" shell date +%s | tr -d '\r')"
sleep "$((minutes * 60))"
end_s="$("${adb_cmd[@]}" shell date +%s | tr -d '\r')"
"${adb_cmd[@]}" shell dumpsys notification > "$work/notification.txt"
"${adb_cmd[@]}" shell dumpsys activity services > "$work/services.txt"
"${adb_cmd[@]}" shell am start -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -p "$package" >/dev/null
sleep 10
"${adb_cmd[@]}" logcat -d -v epoch -s 'HexyKeep:I' '*:S' > "$work/logcat.txt"

python - "$work" "$home_s" "$end_s" "$minutes" "$package" <<'PY'
import pathlib
import re
import sys

root, home, end, minutes, package = pathlib.Path(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4]), sys.argv[5]
lines = (root / "logcat.txt").read_text(errors="replace").splitlines()
events = {kind: [] for kind in ("svc", "loop", "thread", "signal", "poll")}
for line in lines:
    match = re.search(r'\b(svc|loop|thread|signal|poll) count=(\d+) wall_ms=(\d+)', line)
    if match:
        kind, count, stamp = match.group(1), int(match.group(2)), int(match.group(3)) / 1000
        if home <= stamp < end:
            events[kind].append(stamp)
print(f"off screen: {home}..{end} ({minutes} requested minutes)")
for kind, stamps in events.items():
    stamps.sort()
    per_minute = [sum(home + 60 * n <= stamp < min(home + 60 * (n + 1), end)
                      for stamp in stamps) for n in range(minutes)]
    points = [float(home), *stamps, float(end)]
    largest = max((b - a for a, b in zip(points, points[1:])), default=0)
    print(f"{kind}: per minute={per_minute} largest gap={largest:.1f}s")
notice = (root / "notification.txt").read_text(errors="replace")
services = (root / "services.txt").read_text(errors="replace")
posted = any("NotificationRecord" in line and package in line and
             re.search(r'\bid=64013\b', line) for line in notice.splitlines())
print("notification posted:", "yes" if posted else "no")
print("service listed:", "yes" if package in services and "HexyKeepService" in services else "no")
PY
