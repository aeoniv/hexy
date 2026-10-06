#!/usr/bin/env python3
"""Read one probe window from logcat epoch stamps and off-screen dumps."""

import pathlib
import re
import sys
from decimal import Decimal

PACKAGE = "app.ix64.hexy.port"
KINDS = ("svc", "loop", "thread", "signal", "poll", "tick", "sense", "mesh")
SENSORS = ("accelerometer", "gyroscope", "magnetometer", "gravity")
TAG = re.compile(r"^\s*(\d+\.\d+)\s+.*?\b[IWEDV]\s+HexyKeep\s*:\s*(.*)$")
SAMPLE = re.compile(r"^(svc|loop|thread|signal|poll|tick|sense|mesh|axes) count=\d+ wall_ms=(\d+)\b(.*)$")
FIELD = re.compile(r"(\w+)=(\S+)")
NOTICE_ID = re.compile(r"\bid=64013\b")
NOTICE_PACKAGE = re.compile(r"(?:^|\s)pkg=" + re.escape(PACKAGE) + r"(?=[\s,)])")
SERVICE_RECORD = re.compile(r"ServiceRecord\{[^\n]*\s" + re.escape(PACKAGE)
                            + r"/com\.ix64\.hexy\.mnn\.HexyKeepService(?=[\s}])")


def _ms(epoch: str) -> int:
    return int(Decimal(epoch) * 1000)


def report(logcat: str, notification: str, services: str, run: str) -> str:
    home = end = None
    samples = {kind: [] for kind in KINDS}
    details = {kind: [] for kind in (*KINDS, "axes")}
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
                if sample[1] in samples:
                    samples[sample[1]].append(int(sample[2]))
                details[sample[1]].append((int(sample[2]), dict(FIELD.findall(sample[3]))))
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
    out += _sense_lines(details["sense"], home, end) + _mesh_lines(details["mesh"], home, end)
    out += _axes_lines(details["axes"], home)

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


def _sense_lines(rows: list, home: int, end: int) -> list:
    """Per sensor off screen: seconds present, the largest age, seconds changed."""
    inside = [fields for stamp, fields in rows if home <= stamp < end]
    out = []
    for name in SENSORS:
        states = [fields.get(name, "absent") for fields in inside]
        present = [st for st in states if st.startswith("present")]
        ages = [int(m[1]) for st in present for m in [re.search(r"age=(\d+)", st)] if m]
        changed = sum(1 for st in present if "changed=1" in st)
        out.append(f"sense {name}: present {len(present)}/{len(states)}s"
                   f" largest age={str(max(ages)) + 'ms' if ages else 'absent'} changed {changed}s")
    return out


def _mesh_lines(rows: list, home: int, end: int) -> list:
    """Off screen: seconds with advertising and discovery up, the linked Hexys' range."""
    inside = [fields for stamp, fields in rows if home <= stamp < end and "advertising" in fields]
    if not inside:
        return ["mesh radios: absent"]
    adv = sum(1 for f in inside if f.get("advertising") == "1")
    disc = sum(1 for f in inside if f.get("discovery") == "1")
    peers = [int(f["peers"]) for f in inside if f.get("peers", "").isdigit()]
    linked = f"{min(peers)}..{max(peers)}" if peers else "absent"
    return [f"mesh radios: advertising up {adv}/{len(inside)}s discovery up {disc}/{len(inside)}s"
            f" linked {linked}"]


def _axes_lines(rows: list, home: int) -> list:
    """On screen before HOME: per sensor the largest engine-vs-native difference."""
    before = [fields for stamp, fields in rows if stamp < home]
    out = []
    for name in SENSORS:
        vals = [float(f[name]) for f in before if re.fullmatch(r"[0-9.eE+-]+", f.get(name, ""))]
        out.append(f"axes {name}: largest difference="
                   + (f"{max(vals):.4f} over {len(vals)} samples" if vals else "absent"))
    return out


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
        "95.000 I HexyKeep: axes count=1 wall_ms=95000 accelerometer=0.0200 gyroscope=0.0010 magnetometer=absent gravity=0.0100",
        "96.000 I HexyKeep: axes count=2 wall_ms=96000 accelerometer=0.0500 gyroscope=0.0000 magnetometer=absent gravity=0.0300",
        "101.000 I HexyKeep: tick count=1 wall_ms=101000 clock_ms=5000",
        "102.000 I HexyKeep: tick count=2 wall_ms=102000 clock_ms=6000",
        "101.000 I HexyKeep: sense count=1 wall_ms=101000 accelerometer=present:age=120:changed=1 gyroscope=present:age=900:changed=0 magnetometer=absent gravity=present:age=80:changed=1",
        "102.000 I HexyKeep: sense count=2 wall_ms=102000 accelerometer=present:age=300:changed=0 gyroscope=absent magnetometer=absent gravity=present:age=60:changed=1",
        "101.000 I HexyKeep: mesh count=1 wall_ms=101000 advertising=1 discovery=1 peers=0",
        "102.000 I HexyKeep: mesh count=2 wall_ms=102000 advertising=1 discovery=0 peers=2",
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
    assert "tick: per minute=[2, 0, 0]" in result
    assert "sense: per minute=[2, 0, 0]" in result
    assert "sense accelerometer: present 2/2s largest age=300ms changed 1s" in result
    assert "sense gyroscope: present 1/2s largest age=900ms changed 0s" in result
    assert "sense magnetometer: present 0/2s largest age=absent changed 0s" in result
    assert "mesh radios: advertising up 2/2s discovery up 1/2s linked 0..2" in result
    assert "axes accelerometer: largest difference=0.0500 over 2 samples" in result
    assert "axes magnetometer: largest difference=absent" in result
    assert "mesh radios: absent" in report("\n".join(l for l in log.splitlines() if "mesh count" not in l),
                                           notice, service, run)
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
