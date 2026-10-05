#!/usr/bin/env python3
"""Read one probe window from logcat epoch stamps and off-screen dumps."""

import pathlib
import re
import sys
from decimal import Decimal

PACKAGE = "app.ix64.hexy.port"
KINDS = ("svc", "loop", "thread", "signal", "poll")
TAG = re.compile(r"^\s*(\d+\.\d+)\s+.*?\b[IWEDV]\s+HexyKeep\s*:\s*(.*)$")
SAMPLE = re.compile(r"^(svc|loop|thread|signal|poll) count=\d+ wall_ms=(\d+)\b")
NOTICE_ID = re.compile(r"\bid=64013\b")
NOTICE_PACKAGE = re.compile(r"(?:^|\s)pkg=" + re.escape(PACKAGE) + r"(?=[\s,)])")
SERVICE_RECORD = re.compile(r"ServiceRecord\{[^\n]*\s" + re.escape(PACKAGE)
                            + r"/com\.ix64\.hexy\.mnn\.HexyKeepService(?=[\s}])")


def _ms(epoch: str) -> int:
    return int(Decimal(epoch) * 1000)


def report(logcat: str, notification: str, services: str, run: str) -> str:
    home = end = None
    samples = {kind: [] for kind in KINDS}
    for line in logcat.splitlines():
        match = TAG.match(line)
        if not match:
            continue
        stamp, message = _ms(match[1]), match[2]
        if message == f"mark home run={run}":
            home, end = stamp, None
        elif message == f"mark end run={run}" and home is not None:
            end = stamp
        else:
            sample = SAMPLE.match(message)
            if sample:
                samples[sample[1]].append(int(sample[2]))
    if home is None or end is None or end <= home:
        raise ValueError("matching HexyKeep home/end markers missing or out of order")

    bucket_count = (end - home + 59999) // 60000
    lengths = [min(60000, end - home - n * 60000) / 1000
               for n in range(bucket_count)]
    out = [f"off screen: {home}..{end} ({(end - home) / 1000:.3f}s)",
           "minute lengths (s): " + str(lengths)]
    for kind in KINDS:
        stamps = sorted(stamp for stamp in samples[kind] if home <= stamp < end)
        counts = [0] * bucket_count
        for stamp in stamps:
            counts[(stamp - home) // 60000] += 1
        edges = [home, *stamps, end]
        gap = max(b - a for a, b in zip(edges, edges[1:])) / 1000
        out.append(f"{kind}: per minute={counts} largest gap={gap:.3f}s")

    # NotificationRecord headers in the active Notification List only.
    active = False
    posted = False
    for line in notification.splitlines():
        stripped = line.strip()
        if stripped.endswith(":") and not line.startswith("  "):
            active = stripped == "Notification List:"
        if active and "NotificationRecord(" in line and NOTICE_PACKAGE.search(line) and NOTICE_ID.search(line):
            posted = True
    listed = any(SERVICE_RECORD.search(line)
                 for line in services.splitlines())
    out += ["notification posted: " + ("yes" if posted else "no"),
            "service listed: " + ("yes" if listed else "no")]
    return "\n".join(out)


def self_test() -> None:
    run = "case"
    # 125.250 seconds: two full buckets and a 5.250-second final bucket.
    log = "\n".join([
        "99.999 I HexyKeep: svc count=1 wall_ms=99999",
        "100.000 I HexyKeep: mark home run=case",
        "100.000 I HexyKeep: svc count=2 wall_ms=100000",
        "100.500 I HexyKeep: loop count=1 wall_ms=100500",
        "99.000 I HexyKeep: signal count=1 wall_ms=101000",
        "101.000 I HexyKeep: poll count=1 wall_ms=99000",
        "226.000 I HexyKeep: poll count=2 wall_ms=102000",
        "130.000 I HexyKeep: svc count=3 wall_ms=130000",
        "190.000 I HexyKeep: svc count=4 wall_ms=190000",
        "221.000 I HexyKeep: svc count=5 wall_ms=221000",
        "225.249 I HexyKeep: svc count=6 wall_ms=225249",
        "225.250 I HexyKeep: mark end run=case",
        "225.250 I HexyKeep: svc count=7 wall_ms=225250",
    ])
    notice = "Notification List:\n  NotificationRecord(0x1 pkg=app.ix64.hexy.port id=64013)\n"
    service = "ServiceRecord{a u0 app.ix64.hexy.port/com.ix64.hexy.mnn.HexyKeepService}\n"
    result = report(log, notice, service, run)
    assert "minute lengths (s): [60.0, 60.0, 5.25]" in result
    assert "svc: per minute=[2, 1, 2] largest gap=60.000s" in result
    assert "loop: per minute=[1, 0, 0] largest gap=124.750s" in result
    assert "thread: per minute=[0, 0, 0] largest gap=125.250s" in result
    assert "signal: per minute=[1, 0, 0]" in result
    assert "poll: per minute=[1, 0, 0]" in result
    assert "notification posted: yes" in result and "service listed: yes" in result
    assert "notification posted: no" in report(log, "Snoozed:\n  " + notice.splitlines()[1], service, run)
    assert "notification posted: no" in report(log,
        "Notification List:\nOther Section:\n  " + notice.splitlines()[1], service, run)
    assert "notification posted: no" in report(log,
        notice.replace(PACKAGE, PACKAGE + ".other"), service, run)
    assert "service listed: no" in report(log, notice,
        "ServiceRecord{a u0 other.pkg/com.x.HexyKeepService}\napp.ix64.hexy.port", run)
    assert "service listed: no" in report(log, notice,
        service.replace("HexyKeepService", "OtherHexyKeepService"), run)
    assert "service listed: no" in report(log, notice,
        service.replace("HexyKeepService", "HexyKeepService.Other"), run)
    print("keep_probe_report self-test: PASS")


if __name__ == "__main__":
    if sys.argv[1:] == ["--self-test"]:
        self_test()
    elif len(sys.argv) == 5:
        try:
            print(report(*(pathlib.Path(p).read_text(errors="replace") for p in sys.argv[1:4]), sys.argv[4]))
        except ValueError as error:
            sys.exit(f"keep_probe: {error}")
    else:
        sys.exit("usage: keep_probe_report.py <logcat> <notification> <services> <run> | --self-test")
