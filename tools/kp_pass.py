#!/usr/bin/env python3
"""
KP PASS — labels from one camera. MediaPipe PoseLandmarker heavy, VIDEO mode,
over every clip of a take; two `.kp` sidecars per camera beside the clips.

    python tools/kp_pass.py <take_dir> [--model pose_landmarker_heavy.task]
                            [--cams GLOB] [--limit N] [--overwrite]

WHY TWO FILES PER CAM
---------------------
One landmark space per file — the header's `space` is singular and
authoritative, so a reader never has to ask which of two arrays it is holding:

    <take_id>_kp-world-<device_id>.kp    MediaPipe world coords, metres, hip origin
    <take_id>_kp-norm-<device_id>.kp     normalized image space, x/y in [0,1]

Both come from the SAME detection result (`pose_world_landmarks` and
`pose_landmarks`), so the two files are frame-for-frame the same pass.

THE `.kp` BINARY
----------------
Little-endian throughout.

    "HXKP"  u16 version=1  u16 reserved=0
    u64 first_ns   u64 last_ns   u32 frames
    then, per frame, a FIXED 537-byte record:
        u64 t_shared_ns   u8 present   33 x [x, y, z, vis] f32

Fixed stride is the point: frame N is at 28 + 537*N, no index needed. When
`present` is 0 all 132 floats are NaN, never zero — an absent body is loud,
where a zero would read as a landmark at the origin.

THE `.json` SIDECAR
-------------------
    {role:"kp", v:1, take_id, sid, gen, device_id, source:"<cam mp4>",
     lane:"video", model:"pose-heavy-<mediapipe version>",
     space:"mediapipe-world"|"normalized", coco17:[...], frames, present,
     first_ns, last_ns, file}

`coco17` is the map from MediaPipe's 33 landmarks to the 17 COCO keypoints the
MM-Fi net speaks: nose, eyes, ears, shoulders, elbows, wrists, hips, knees,
ankles. It rides the sidecar so a trainer never hardcodes it.

TIME ANCHORING — what this tool uses, and why
---------------------------------------------
The cam sidecar (docs/hexcam.md, v2/v3) carries `first_frame_shared_ts`: the
clip's FIRST FRAME, in nanoseconds on the rig's shared clock, already converted.
The sidecars carry no per-frame timestamp table, so frame k's instant is

    t_shared_ns[k] = first_frame_shared_ts + round(k * 1e9 / fps)

with `fps` from the same sidecar. `t_start_shared_ts` is the ARM instant, not a
frame instant — the difference is the shutter lag — so it is NOT the anchor.
`offset_ms` in take.json is the take's alignment seek and belongs to a reader
aligning clips to each other, not to this file: every `.kp` is on the shared
clock outright, so a consumer reads a `.kp` by t_shared_ns alone.

MediaPipe's VIDEO mode is fed `round(k * 1000 / fps)` ms, monotonic by
construction, so a decoder that stalls cannot move a landmark in time.
"""

import argparse
import fnmatch
import json
import os
import struct
import sys
import time
import urllib.request

MAGIC = b"HXKP"
VERSION = 1
HEADER = struct.Struct("<4sHHQQI")          # magic, version, reserved, first, last, frames
assert HEADER.size == 28
RECORD = struct.Struct("<QB" + "f" * 132)   # t_shared_ns, present, 33 x [x,y,z,vis]
assert RECORD.size == 537
LANDMARKS = 33

## MediaPipe's 33 -> COCO-17, in COCO order: nose, l/r eye, l/r ear, l/r
## shoulder, l/r elbow, l/r wrist, l/r hip, l/r knee, l/r ankle.
COCO17 = [0, 2, 5, 7, 8, 11, 12, 13, 14, 15, 16, 23, 24, 25, 26, 27, 28]

MODEL_URL = ("https://storage.googleapis.com/mediapipe-models/pose_landmarker/"
             "pose_landmarker_heavy/float16/1/pose_landmarker_heavy.task")

NAN = float("nan")
ABSENT = [NAN] * (LANDMARKS * 4)


class Refusal(Exception):
    """The take is not what it says it is, and reading on would invent data."""


# ---------------------------------------------------------------- the binary

def write_kp(path, records):
    """`records` is [(t_shared_ns, present, [132 floats])]. Absent -> NaN."""
    if not records:
        raise Refusal("a .kp with no frames says nothing; nothing written")
    first_ns = records[0][0]
    last_ns = records[-1][0]
    with open(path, "wb") as f:
        f.write(HEADER.pack(MAGIC, VERSION, 0, first_ns, last_ns, len(records)))
        for t_ns, present, vals in records:
            if present:
                if len(vals) != LANDMARKS * 4:
                    raise Refusal(f"a present frame carries {len(vals)} floats")
                f.write(RECORD.pack(t_ns, 1, *vals))
            else:
                f.write(RECORD.pack(t_ns, 0, *ABSENT))
    return first_ns, last_ns


def read_header(path):
    with open(path, "rb") as f:
        blob = f.read(HEADER.size)
    if len(blob) < HEADER.size:
        raise Refusal(f"{os.path.basename(path)} is too short to be a .kp")
    magic, version, _res, first_ns, last_ns, frames = HEADER.unpack(blob)
    if magic != MAGIC:
        raise Refusal(f"{os.path.basename(path)} does not start with HXKP")
    if version != VERSION:
        raise Refusal(f"{os.path.basename(path)} is version {version}; this "
                      f"tool reads v{VERSION}")
    return {"first_ns": first_ns, "last_ns": last_ns, "frames": frames}


def read_frame(path, n):
    """Frame `n`, in O(1) — the whole reason the stride is fixed."""
    head = read_header(path)
    if n < 0 or n >= head["frames"]:
        raise Refusal(f"frame {n} is not in a file of {head['frames']}")
    with open(path, "rb") as f:
        f.seek(HEADER.size + RECORD.size * n)
        rec = RECORD.unpack(f.read(RECORD.size))
    return rec[0], rec[1], list(rec[2:])


def read_kp(path):
    """Every frame, as (t_shared_ns, present, [132 floats])."""
    head = read_header(path)
    out = []
    with open(path, "rb") as f:
        f.seek(HEADER.size)
        for _ in range(head["frames"]):
            blob = f.read(RECORD.size)
            if len(blob) != RECORD.size:
                raise Refusal("the last record is cut off")
            rec = RECORD.unpack(blob)
            out.append((rec[0], rec[1], list(rec[2:])))
    return head, out


# ---------------------------------------------------------------- the take

def cam_sidecars(take_dir, cams_glob=None):
    """Every mp4 in the take with a sidecar beside it, as (mp4, sidecar, dict).

    A `role: "kp"` sidecar is not a camera and is skipped."""
    out = []
    for name in sorted(os.listdir(take_dir)):
        if not name.lower().endswith(".mp4"):
            continue
        if cams_glob and not fnmatch.fnmatch(name, cams_glob):
            continue
        side = os.path.join(take_dir, name[:-4] + ".json")
        if not os.path.exists(side):
            raise Refusal(f"{name} has no sidecar beside it")
        with open(side, "r", encoding="utf-8") as f:
            d = json.load(f)
        if d.get("role") == "kp":
            continue
        for key in ("take_id", "device_id", "fps", "first_frame_shared_ts"):
            if key not in d:
                raise Refusal(f"{os.path.basename(side)} has no `{key}`")
        out.append((os.path.join(take_dir, name), side, d))
    if not out:
        raise Refusal("no camera clip with a sidecar in this take")
    return out


def frame_times(first_frame_ns, fps, count):
    """Frame k's shared-clock instant. See TIME ANCHORING in the module doc."""
    if fps <= 0:
        raise Refusal("a sidecar claims a frame rate of zero")
    return [int(first_frame_ns) + int(round(k * 1e9 / float(fps)))
            for k in range(count)]


def sidecar_dict(cam, space, source, out_file, model_name, records, first_ns,
                 last_ns):
    d = {
        "role": "kp", "v": 1,
        "take_id": cam["take_id"],
        "sid": cam.get("sid", cam["take_id"]),
    }
    ## `gen` is absent when the cam sidecar carried none: absent is unknown,
    ## the way `initiator` is present only when true.
    if "gen" in cam:
        d["gen"] = cam["gen"]
    d.update({
        "device_id": cam["device_id"],
        "source": source,
        "lane": "video",
        "model": model_name,
        "space": space,
        "coco17": COCO17,
        "frames": len(records),
        "present": sum(1 for r in records if r[1]),
        "first_ns": first_ns,
        "last_ns": last_ns,
        "file": out_file,
    })
    return d


# ---------------------------------------------------------------- the detector

def ensure_model(path):
    if path and os.path.exists(path):
        return path
    cache = path or os.path.join(
        os.environ.get("TEMP", "."), "kp_pass_models",
        "pose_landmarker_heavy.task")
    os.makedirs(os.path.dirname(cache), exist_ok=True)
    if not os.path.exists(cache):
        print(f"fetching {MODEL_URL}\n     -> {cache}", flush=True)
        urllib.request.urlretrieve(MODEL_URL, cache)
    return cache


def detect(mp4, model_path, times, fps, limit=None):
    """Run PoseLandmarker heavy over the clip. Returns (world, norm, model_name).

    Each is [(t_ns, present, [132 floats])], the same length and the same
    frames — both spaces come off one detection result."""
    import cv2
    import mediapipe as mp
    from mediapipe.tasks import python as mp_python
    from mediapipe.tasks.python import vision

    opts = vision.PoseLandmarkerOptions(
        base_options=mp_python.BaseOptions(model_asset_path=model_path),
        running_mode=vision.RunningMode.VIDEO,
        num_poses=1)
    cap = cv2.VideoCapture(mp4)
    if not cap.isOpened():
        raise Refusal(f"could not open {os.path.basename(mp4)}")
    world, norm = [], []
    with vision.PoseLandmarker.create_from_options(opts) as det:
        k = 0
        while k < len(times) and (limit is None or k < limit):
            ok, frame = cap.read()
            if not ok:
                break
            rgb = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
            image = mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb)
            ms = int(round(k * 1000.0 / float(fps)))
            res = det.detect_for_video(image, ms)
            t_ns = times[k]
            if res.pose_world_landmarks and res.pose_landmarks:
                world.append((t_ns, 1, _flat(res.pose_world_landmarks[0])))
                norm.append((t_ns, 1, _flat(res.pose_landmarks[0])))
            else:
                world.append((t_ns, 0, ABSENT))
                norm.append((t_ns, 0, ABSENT))
            k += 1
    cap.release()
    return world, norm, f"pose-heavy-{mp.__version__}"


def _flat(landmarks):
    vals = []
    for lm in landmarks:
        vals.extend([lm.x, lm.y, lm.z,
                     getattr(lm, "visibility", None) or 0.0])
    if len(vals) != LANDMARKS * 4:
        raise Refusal(f"the detector returned {len(vals) // 4} landmarks")
    return vals


def frame_count(mp4):
    import cv2
    cap = cv2.VideoCapture(mp4)
    n = int(cap.get(cv2.CAP_PROP_FRAME_COUNT) or 0)
    cap.release()
    return n


# ---------------------------------------------------------------- the pass

def run_cam(mp4, cam, model_path, take_dir, limit, overwrite):
    take_id, device_id = cam["take_id"], cam["device_id"]
    stems = {
        "mediapipe-world": f"{take_id}_kp-world-{device_id}",
        "normalized": f"{take_id}_kp-norm-{device_id}",
    }
    for stem in stems.values():
        p = os.path.join(take_dir, stem + ".kp")
        if os.path.exists(p) and not overwrite:
            raise Refusal(f"{stem}.kp is already there; --overwrite to redo it")

    n = frame_count(mp4)
    if limit:
        n = min(n, limit)
    times = frame_times(cam["first_frame_shared_ts"], cam["fps"],
                        max(n, 1) if n else 1)
    if n == 0:
        ## An unreadable frame count is not a reason to guess: decode anyway,
        ## generating times lazily from the sidecar's fps.
        times = frame_times(cam["first_frame_shared_ts"], cam["fps"], 10_000_000)

    t0 = time.perf_counter()
    world, norm, model_name = detect(mp4, model_path, times, cam["fps"], limit)
    secs = time.perf_counter() - t0

    written = {}
    for space, recs in (("mediapipe-world", world), ("normalized", norm)):
        stem = stems[space]
        kp_path = os.path.join(take_dir, stem + ".kp")
        first_ns, last_ns = write_kp(kp_path, recs)
        side = sidecar_dict(cam, space, os.path.basename(mp4), stem + ".kp",
                            model_name, recs, first_ns, last_ns)
        with open(os.path.join(take_dir, stem + ".json"), "w",
                  encoding="utf-8") as f:
            json.dump(side, f, indent=2)
        written[space] = side
    return written, secs


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[1])
    ap.add_argument("take_dir")
    ap.add_argument("--model", default=None, help="pose_landmarker_heavy.task")
    ap.add_argument("--cams", default=None, help="glob over the mp4 names")
    ap.add_argument("--limit", type=int, default=None, help="stop after N frames")
    ap.add_argument("--overwrite", action="store_true")
    a = ap.parse_args(argv)

    try:
        cams = cam_sidecars(a.take_dir, a.cams)
        model_path = ensure_model(a.model)
        for mp4, _side, cam in cams:
            written, secs = run_cam(mp4, cam, model_path, a.take_dir,
                                    a.limit, a.overwrite)
            s = written["normalized"]
            frames, present = s["frames"], s["present"]
            pct = 100.0 * present / frames if frames else 0.0
            span = (s["last_ns"] - s["first_ns"]) / 1e9
            fps = (frames - 1) / span if span > 0 else 0.0
            print(f"{os.path.basename(mp4)}  frames {frames}  present "
                  f"{pct:.1f}%  {fps:.2f} fps  {secs:.1f} s", flush=True)
    except Refusal as e:
        print(f"kp_pass: {e}", file=sys.stderr)
        return 2
    except OSError as e:
        print(f"kp_pass: could not read it: {e}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
