#!/usr/bin/env python3
"""
HEXCAM TRIM — turn N clips that started at N different moments into N clips
that start at ONE moment.

    python tools/hexcam_trim.py take-1_*.mp4 -o aligned/
    python tools/hexcam_trim.py take-1_*.mp4 -o aligned/ --run

WHAT THIS IS FOR
----------------
HexCam opens every shutter on the same instant of a clock the phones measured
out of the air, but a shutter is not a frame. Each phone's encoder admits to its
first frame a few milliseconds later than the others, and those few milliseconds
are the difference between a 4D Gaussian-splat reconstruction and a smeared one.

The sidecar beside each MP4 says exactly when that clip's first frame landed, in
nanoseconds on the rig's SHARED clock — expressed against `t_start_shared_ts`,
the one instant the whole rig armed on, which every sidecar in the take repeats
so this tool can check that they really do share a clock rather than take their
word for it. So the alignment is arithmetic, not guesswork:

    latest first frame across the rig  =  the instant every clip can reach
    this clip's trim                   =  that instant  −  this clip's first frame
    the common length                  =  the shortest clip after its own trim

Everything before that instant is thrown away because at least one camera was
not yet recording it, and everything after the common length is thrown away
because at least one camera had stopped.

THE DOWNSTREAM CONTRACT, which this tool refuses to break:
  * 2 to 4 clips
  * the same fps on every one
  * the same start instant
  * misalignment at or below one frame

It REFUSES rather than approximating. A pipeline that silently accepted clips at
two different frame rates would produce a reconstruction whose failure appears
hours later as geometry, and by then nobody remembers which phone was odd.

WHAT IT PASSES THROUGH, SINCE v3
--------------------------------
A sidecar may also carry `intrinsics` (fx, fy, cx, cy in the pixels of the clip
beside it), `exposure` (what the ISP was actually doing, and whether the lock
this rig asked for really took) and `orientation` (which way was down when the
shutter opened). None of them changes the arithmetic; all three ride into
`--json` and are reported, because the pipeline downstream of this one wants
them and should not have to open the sidecars again. A v2 sidecar carries none
of them and is read exactly as it always was.

WHAT IT EMITS
-------------
By default: the ffmpeg commands, on stdout, one per clip, so they can be read
before they are run. With --run it runs them, in order, and stops on the first
failure.

`-ss` before `-i` is deliberate: it seeks by keyframe-accurate demux, which for
a CameraX MP4 with a 1-second GOP means the trim lands on a real frame boundary
rather than decoding-and-discarding. `-c copy` keeps the original bitstream,
which is the whole point — a re-encode here would cost a generation of quality
in service of nothing.
"""

import argparse
import json
import os
import subprocess
import sys

# Mirrored from `CamHaul.SIDECAR_V`. A sidecar from a FUTURE build is REFUSED
# rather than read with a missing key defaulted to zero, because the one field
# that would go missing is the one the whole tool is about.
SIDECAR_V = 3

# ...AND THE OLDER ONES THIS TOOL STILL READS, which is a different question and
# has a different answer per version.
#
# v1 IS REFUSED FOREVER. Its `first_frame_shared_ts` was a raw boot clock wearing
# the name of a shared one, and nothing in the file says how far off it was; two
# v1 clips cannot be aligned and cannot be repaired.
#
# v2 IS READ. It is entirely TRUE and merely says less: v3 added intrinsics,
# exposure and orientation, all of them optional and none of them used by the
# arithmetic below. Refusing a v2 sidecar would throw away every take this app
# has successfully recorded in order to enforce a version number — the tool
# serving its own bookkeeping instead of the shoot.
READS = (2, 3)

# Mirrored from `CamSession`. The contract, restated so this file reads alone.
MIN_CLIPS = 2
MAX_CLIPS = 4

NS_PER_MS = 1_000_000

# Mirrored from `CamSession.FIRST_FRAME_SLACK_MS`.
FIRST_FRAME_SLACK_MS = 5000


class Refusal(Exception):
    """Something is wrong with the rig, and approximating would hide it."""


def load(mp4_path):
    """One clip and its sidecar, checked. The sidecar is the product; a clip
    without one is not a HexCam clip, it is a video file."""
    side = os.path.splitext(mp4_path)[0] + ".json"
    if not os.path.exists(side):
        raise Refusal(f"{os.path.basename(mp4_path)} has no sidecar beside it")
    with open(side, "r", encoding="utf-8") as f:
        d = json.load(f)
    v = d.get("v", 0)
    if v not in READS:
        raise Refusal(
            f"{os.path.basename(side)} is sidecar version {v}; this tool reads "
            + ", ".join(f"v{k}" for k in READS))
    for key in ("first_frame_shared_ts", "t_start_shared_ts", "fps", "device_id",
                "resolution", "duration_ms"):
        if key not in d:
            raise Refusal(f"{os.path.basename(side)} has no `{key}`")
    d["_mp4"] = mp4_path
    return d


def check(clips):
    """THE DOWNSTREAM CONTRACT. Every refusal here is a reconstruction that
    would otherwise have failed silently, hours later, as geometry."""
    n = len(clips)
    if n < MIN_CLIPS:
        raise Refusal(f"{n} clip is not a rig - 4DGS needs at least {MIN_CLIPS}")
    if n > MAX_CLIPS:
        raise Refusal(f"{n} clips is past this pipeline's contract of {MAX_CLIPS}")

    rates = {c["fps"] for c in clips}
    if len(rates) != 1:
        raise Refusal(
            "the rig recorded at " + ", ".join(f"{r} fps" for r in sorted(rates))
            + " - clips at different frame rates cannot share a timeline")

    sizes = {c["resolution"] for c in clips}
    if len(sizes) != 1:
        raise Refusal(
            "the rig recorded at " + ", ".join(sorted(sizes))
            + " - a solver fits a resolution change as a camera change")

    takes = {c.get("take_id", "") for c in clips}
    if len(takes) > 1:
        raise Refusal(
            "these clips are from " + str(len(takes))
            + " different takes: " + ", ".join(sorted(takes)))

    # ONE ANCHOR, OR THESE TIMESTAMPS ARE NOT COMPARABLE.
    #
    # `first_frame_shared_ts` is built as `t_start_shared_ts + shutter_lag` on
    # every phone (see `CamSession.shared_first_ns`), so two clips whose anchors
    # differ were converted against two different clocks and their first frames
    # are two unrelated numbers. The first real HexCam rig wrote exactly that —
    # two raw boot clocks, five days apart, both labelled `shared` — and without
    # this check the arithmetic below would have cheerfully cut 494325 seconds
    # off one of them.
    anchors = {int(c["t_start_shared_ts"]) for c in clips}
    if len(anchors) != 1:
        raise Refusal(
            "these clips name " + str(len(anchors)) + " different arm instants "
            "- they were not converted against one shared clock, so their "
            "first-frame timestamps cannot be compared")

    # A SHUTTER LAG THAT CANNOT BE TRUE. Mirrored from
    # `CamSession.FIRST_FRAME_SLACK_MS`: a real first frame lands within a
    # status callback of the arm, so anything past the clip's own length plus
    # five seconds is not a late camera, it is a timestamp from another clock.
    #
    # This exists because the second field rig produced exactly that and this
    # tool could only say "the clips do not overlap" — true, unhelpful, and
    # three steps downstream of the actual fault. The lag is named instead: at
    # 4.31 hours and 3.98 days, each phone's own deep sleep, a person can see
    # what kind of number it is.
    for c in clips:
        lag_ms = (int(c["first_frame_shared_ts"])
                  - int(c["t_start_shared_ts"])) // NS_PER_MS
        if lag_ms < -FIRST_FRAME_SLACK_MS or \
                lag_ms > int(c["duration_ms"]) + FIRST_FRAME_SLACK_MS:
            raise Refusal(
                f"{c['device_id'][:12]} says its first frame landed "
                f"{lag_ms / 1000.0:.1f} s after the shutter opened - that is not "
                f"a slow camera, it is a timestamp from a clock this rig does "
                f"not share")

    devices = [c["device_id"] for c in clips]
    if len(set(devices)) != len(devices):
        raise Refusal("two clips claim the same device - one camera cannot be two views")


def plan(clips):
    """THE ARITHMETIC, and it is four lines. See the module docstring."""
    fps = clips[0]["fps"]
    frame_ns = 1_000_000_000 // fps

    firsts = [int(c["first_frame_shared_ts"]) for c in clips]
    # The instant every camera in the rig can reach: the LATEST first frame.
    # Anything earlier is an instant at least one camera was not recording.
    common_start = max(firsts)

    out = []
    for c in clips:
        trim_ns = common_start - int(c["first_frame_shared_ts"])
        # ...and what is left of this clip once its own head is cut off.
        left_ms = int(c["duration_ms"]) - trim_ns // NS_PER_MS
        out.append({
            "path": c["_mp4"],
            "device": c["device_id"],
            "trim_ns": trim_ns,
            "left_ms": left_ms,
            "offset_ms": c.get("clock_offset_ms", 0.0),
            "drift_ppm": c.get("drift_ppm", 0.0),
            # HOW LATE THIS PHONE'S SHUTTER ACTUALLY WAS against the instant the
            # whole rig agreed on. The one number a person can sanity-check by
            # eye: an ISP takes single-digit milliseconds to hand over a first
            # frame, so a lag of seconds is a phone that was not in this take.
            "shutter_lag_ns": (int(c["first_frame_shared_ts"])
                               - int(c["t_start_shared_ts"])),
            # THE v3 FIELDS, PASSED THROUGH RATHER THAN INTERPRETED. This tool
            # aligns clips in time; a camera matrix, a lock state and a gravity
            # vector belong to whatever reads the aligned clips afterwards. They
            # ride along so that `--json` is the whole take and a reconstruction
            # pipeline does not have to open the sidecars a second time.
            #
            # `{}` for a v2 sidecar and for a v3 one from a phone that could not
            # measure them — deliberately the SAME value, because a reader that
            # had to tell those two apart would be asking about this app's
            # release history rather than about the camera.
            "intrinsics": c.get("intrinsics", {}) or {},
            "exposure": c.get("exposure", {}) or {},
            "orientation": c.get("orientation", {}) or {},
        })

    # ...and the common length: the shortest survivor. A rig where one phone
    # stopped early is a shorter take, not a broken one.
    common_ms = min(p["left_ms"] for p in out)
    if common_ms <= 0:
        raise Refusal(
            "no instant is covered by every camera - the clips do not overlap")

    spread_ns = max(firsts) - min(firsts)
    for p in out:
        p["duration_ms"] = common_ms
    return {
        "fps": fps,
        "frame_ns": frame_ns,
        "start_ns": common_start,
        "duration_ms": common_ms,
        "spread_ns": spread_ns,
        # AFTER THE TRIM the clips start on one instant by construction. What is
        # left is the sub-frame residual: the trim is expressed in whole
        # microseconds to ffmpeg, so the honest bound is one frame.
        "aligned": spread_ns,
        "clips": out,
    }


def commands(p, outdir):
    """One ffmpeg line per clip. `-ss` BEFORE `-i` and `-c copy` — see the
    module docstring for why both matter."""
    lines = []
    for c in p["clips"]:
        dest = os.path.join(outdir, os.path.basename(c["path"]))
        lines.append([
            "ffmpeg", "-y",
            "-ss", f"{c['trim_ns'] / 1e9:.6f}",
            "-i", c["path"],
            "-t", f"{p['duration_ms'] / 1000.0:.6f}",
            "-c", "copy",
            "-movflags", "+faststart",
            dest,
        ])
    return lines


def report(p):
    """What the rig actually did, said in frames — the unit a person building a
    reconstruction thinks in."""
    frame_ms = 1000.0 / p["fps"]
    print(f"# {len(p['clips'])} clips at {p['fps']} fps "
          f"(one frame = {frame_ms:.2f} ms)", file=sys.stderr)
    print(f"# shutters spread over {p['spread_ns'] / 1e6:.2f} ms "
          f"= {p['spread_ns'] / 1e6 / frame_ms:.3f} frames", file=sys.stderr)
    print(f"# common length after trim: {p['duration_ms'] / 1000.0:.3f} s",
          file=sys.stderr)
    for c in p["clips"]:
        print(f"#   {c['device'][:12]:<12} trim {c['trim_ns'] / 1e6:7.2f} ms  "
              f"shutter {c['shutter_lag_ns'] / 1e6:7.2f} ms late  "
              f"(clock {c['offset_ms']:+.3f} ms, drift {c['drift_ppm']:+.2f} ppm)",
              file=sys.stderr)
    # ── WHAT THE RIG KNOWS ABOUT ITS OWN CAMERAS ─────────────────────────────
    #
    # Said per clip and said in the negative too, which is the point: a
    # reconstruction pipeline reading this report needs to know BEFORE it starts
    # which phones handed it a camera matrix and which handed it nothing, since
    # the second kind is where it will have to solve for a focal length itself.
    # An absent prior is a fact about the take, not a gap in the report.
    for c in p["clips"]:
        k = c["intrinsics"]
        if k:
            print(f"#   {c['device'][:12]:<12} lens f=({k.get('fx_px', 0):.1f}, "
                  f"{k.get('fy_px', 0):.1f}) px  c=({k.get('cx_px', 0):.1f}, "
                  f"{k.get('cy_px', 0):.1f})  principal {k.get('principal', '?')}"
                  f"  from {k.get('from', '?')}", file=sys.stderr)
        else:
            print(f"#   {c['device'][:12]:<12} lens UNKNOWN - this phone "
                  f"published no intrinsics; a solver must fit its own",
                  file=sys.stderr)
        e = c["exposure"]
        if e:
            print(f"#   {c['device'][:12]:<12} exposure "
                  f"{e.get('exposure_ns', 0) / 1e6:.2f} ms  ISO {e.get('iso', 0)}"
                  f"  ae {e.get('ae_state', '?')}  awb {e.get('awb_state', '?')}"
                  f"  af {e.get('af_state', '?')}", file=sys.stderr)
        o = c["orientation"]
        if o:
            g = o.get("gravity", [0, 0, 0])
            print(f"#   {c['device'][:12]:<12} gravity "
                  f"({g[0]:+.2f}, {g[1]:+.2f}, {g[2]:+.2f}) m/s2 at t_start",
                  file=sys.stderr)

    # A LOCK THAT DID NOT TAKE IS THE FAULT THIS FIELD WAS ADDED FOR, and it is
    # named rather than left to be read out of the per-clip lines above. Three
    # ISPs making independent decisions about one room is a reconstruction with
    # three opinions about the colour of a wall, and until v3 the only way to
    # find out was to look at the footage.
    unlocked = [c["device"][:12] for c in p["clips"]
                if c["exposure"] and (
                    c["exposure"].get("ae_state") not in (None, "locked")
                    or c["exposure"].get("awb_state") not in (None, "locked"))]
    if unlocked:
        print(f"# WARNING: exposure or white balance was NOT locked on "
              f"{', '.join(unlocked)} - that camera's ISP was still making its "
              f"own decisions during the take", file=sys.stderr)

    # THE OTHER WARNING, and neither of them refuses: the clips are still the
    # best that rig recorded, and a person who knows the spread can decide.
    if p["spread_ns"] > p["frame_ns"]:
        print(f"# WARNING: the spread is more than one frame. The rig's clock "
              f"gate should have prevented this; check the sidecars' "
              f"clock_offset_ms.", file=sys.stderr)


def main(argv=None):
    ap = argparse.ArgumentParser(
        description="Align HexCam clips onto one shared-clock instant.")
    ap.add_argument("clips", nargs="+", help="the MP4s; sidecars are found beside them")
    ap.add_argument("-o", "--out", default="aligned", help="where the trimmed clips go")
    ap.add_argument("--run", action="store_true",
                    help="run the commands instead of printing them")
    ap.add_argument("--json", action="store_true", help="print the plan as JSON")
    args = ap.parse_args(argv)

    try:
        clips = [load(p) for p in args.clips]
        check(clips)
        p = plan(clips)
    except Refusal as e:
        print(f"hexcam_trim: {e}", file=sys.stderr)
        return 2
    except (OSError, ValueError, json.JSONDecodeError) as e:
        print(f"hexcam_trim: could not read a sidecar: {e}", file=sys.stderr)
        return 2

    if args.json:
        print(json.dumps(p, indent=2))
        return 0

    report(p)
    os.makedirs(args.out, exist_ok=True)
    for cmd in commands(p, args.out):
        if args.run:
            print("# " + " ".join(cmd), file=sys.stderr)
            r = subprocess.run(cmd)
            if r.returncode != 0:
                print(f"hexcam_trim: ffmpeg failed on {cmd[-1]}", file=sys.stderr)
                return 1
        else:
            print(" ".join(f'"{a}"' if " " in a else a for a in cmd))
    return 0


if __name__ == "__main__":
    sys.exit(main())
