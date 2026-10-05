#!/usr/bin/env bash
# Debug port only. Never installs, changes permissions, or answers a dialog.
set -euo pipefail

if [[ ${1:-} == --self-test && $# -eq 1 ]]; then
    exec python "$(dirname "$0")/keep_probe_report.py" --self-test
fi
if [[ $# -ne 2 || ! "$2" =~ ^[1-9][0-9]*$ ]]; then
    echo "usage: $0 <serial> <minutes> | --self-test" >&2
    exit 2
fi
serial="$1"
minutes="$2"
package="app.ix64.hexy.port"
adb_cmd=(adb -s "$serial")
work="$(mktemp -d)"
marker_made=false
cleanup() {
    if "$marker_made"; then
        "${adb_cmd[@]}" shell "run-as $package rm -f files/keep_probe" >/dev/null 2>&1 || true
    fi
    rm -rf "$work"
}
trap cleanup EXIT

# A fresh process must load the marker before the probe node is created.
"${adb_cmd[@]}" shell "am force-stop $package"
if ! "${adb_cmd[@]}" shell "run-as $package touch files/keep_probe"; then
    echo "keep_probe: could not make files/keep_probe for $package (debug run-as required)" >&2
    exit 1
fi
marker_made=true
run="$(date +%s%N)-$$"
"${adb_cmd[@]}" shell "am start -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -p $package" >/dev/null
sleep 20
"${adb_cmd[@]}" shell "input keyevent HOME"
"${adb_cmd[@]}" shell "log -p i -t HexyKeep 'mark home run=$run'"
sleep "$((minutes * 60))"
"${adb_cmd[@]}" shell "dumpsys notification" > "$work/notification.txt"
"${adb_cmd[@]}" shell "dumpsys activity services $package" > "$work/services.txt"
"${adb_cmd[@]}" shell "log -p i -t HexyKeep 'mark end run=$run'"
"${adb_cmd[@]}" shell "am start -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -p $package" >/dev/null
sleep 10
"${adb_cmd[@]}" logcat -d -v epoch -s 'HexyKeep:I' '*:S' > "$work/logcat.txt"

python "$(dirname "$0")/keep_probe_report.py" "$work/logcat.txt" "$work/notification.txt" "$work/services.txt" "$run"
