"""Read a real proof folder; no device access. Numeric checks supplement proof.sh."""

import calendar
import json
from pathlib import Path
import re
import sys

STAMP = re.compile(r"^(\d\d)-(\d\d) (\d\d):(\d\d):(\d\d)\.(\d+)")
HEADING = re.compile(r"hexy proof: radar_heading ([0-9.]+) acc=(?:[0-9.]+|none)")
NEEDLE = re.compile(r"hexy drawn: needle ([0-9.]+)")
BLIP = re.compile(r"hexy proof: radar_blip ([0-9a-f]{8}) slot=(\d+) level=(bright|dim|gone) age_ms=(\d+)")
TURN = "owner turns the A22 90 degrees"
AWAY = "owner carries the A22 away"


def timestamp(text, year):
    match = STAMP.match(str(text).strip())
    if not match:
        raise ValueError("missing phone timestamp: " + str(text))
    month, day, hour, minute, second, fraction = match.groups()
    return calendar.timegm((year, int(month), int(day), int(hour), int(minute), int(second))) + float("0." + fraction)


def angle_delta(a, b):
    return abs((a - b + 180.0) % 360.0 - 180.0)


def events(text, pattern, year, skew):
    rows = []
    for line in text.splitlines():
        match = pattern.search(line)
        if match:
            rows.append((timestamp(line, year) - skew, match.groups()))
    return sorted(rows, key=lambda row: row[0])


def check(result, a22_log, fold_log):
    if result.get("mode") != "live" or result.get("overall") != "PASS":
        raise ValueError("a passing live harness run is required")
    year = int(result["started"][:4])
    phones = result["phones"]
    a_skew = float(phones["a22"]["skew_s"])
    f_skew = float(phones["fold4"]["skew_s"])
    steps = {row["name"]: row for row in result["steps"]}
    turn = timestamp(steps[TURN]["mark"], year) - a_skew
    away = timestamp(steps[AWAY]["mark"], year) - a_skew
    headings = events(a22_log, HEADING, year, a_skew)
    needles = events(a22_log, NEEDLE, year, a_skew)
    before = [(t, float(v[0])) for t, v in headings if t < turn]
    if not before:
        raise ValueError("no baseline heading before the owner's turn")
    baseline = before[-1][1]
    turned = [(t, float(v[0])) for t, v in headings if turn <= t <= turn + 15 and angle_delta(float(v[0]), baseline) >= 60]
    if not turned:
        raise ValueError("a22 did not turn at least 60 degrees within 15 seconds")
    turned_at, deg = turned[0]
    if not any(turn <= t <= turn + 15 and abs(t - turned_at) <= 0.5 and angle_delta(float(v[0]), deg) < 1 for t, v in needles):
        raise ValueError("the changed heading has no matching drawn needle")
    blips = events(fold_log, BLIP, year, f_skew)
    current = {}
    for t, row in blips:
        if t >= turn:
            break
        current[row[0]] = row
    bright = [row for row in current.values() if row[2] == "bright"]
    if len(bright) != 1:
        raise ValueError("need exactly one bright peer on Fold before turning the A22")
    peer = bright[0][0]
    first_at, first = next((t, row) for t, row in blips if row[0] == peer and row[2] == "bright")
    slot = first[1]
    track = [(t, row) for t, row in blips if row[0] == peer and first_at <= t <= away + 90]
    dim_at = None
    gone_at = None
    for t, row in track:
        if row[1] != slot:
            raise ValueError("Fold's A22 blip changed slot")
        if t < away:
            if row[2] != "bright":
                raise ValueError("the A22 blip left before the carry-away step")
            continue
        if row[2] == "bright" and dim_at is not None:
            raise ValueError("Fold's A22 blip reversed from dim to bright")
        if row[2] == "dim" and dim_at is None:
            dim_at = t
        if row[2] == "gone":
            if dim_at is None or t <= dim_at:
                raise ValueError("gone was not preceded by dim")
            gone_at = t
            break
    if dim_at is None or gone_at is None:
        raise ValueError("Fold needs dim then gone within 90 seconds")
    return [
        "PASS a22 turn %.1f degrees in %.2f s; matching drawn needle" % (angle_delta(deg, baseline), turned_at - turn),
        "PASS fold4 %s slot=%s stayed fixed; dim at %.2f s, gone at %.2f s" % (peer, slot, dim_at - away, gone_at - away),
        "Three-second target: " + ("PASS" if turned_at - turn <= 3 else "NOT MET"),
    ]


def main():
    if len(sys.argv) != 2:
        print("usage: python phone_proofs/check_radar.py <proof-folder>")
        return 2
    folder = Path(sys.argv[1])
    try:
        result = json.loads((folder / "result.json").read_text(encoding="utf-8"))
        lines = check(result, (folder / "a22.full.log").read_text(encoding="utf-8"), (folder / "fold4.full.log").read_text(encoding="utf-8"))
        print("\n".join(lines))
        return 0 if lines[-1].endswith("PASS") else 1
    except (OSError, ValueError, KeyError, TypeError) as error:
        print("FAIL radar proof: " + str(error))
        return 1


if __name__ == "__main__":
    sys.exit(main())
