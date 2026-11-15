#!/usr/bin/env python3
"""
HEXCAM TAKE — turn one take directory into a self-contained `take.json`
describing the clips HexCam recorded, with no assumptions about who reads it.

    python tools/hexcam_take.py takes/55b82687-83471182 --out take.json

WHAT THIS IS FOR
----------------
This tool reads the v2 sidecars HexCam already wrote (`<take_id>[_<device_id>].json`
beside each `<take_id>[_<device_id>].mp4`) and emits one flat description of
the take: how many clips, which camera slot each one is, its file, and how
far into it a reader must seek so every clip's frame 0 lands on the same
shared-clock instant — plus whatever each clip's sidecar knew about its own
camera, lifted verbatim so that `take.json` and the mp4s beside it are the
whole thing a reader needs. It never encodes, uploads, or opens a socket, and it
carries no opinion about engines, trainers, frame budgets, or where the
clips end up being served from — those are a consumer's problem, not
HexCam's. See docs/take-format.md for the schema and a note on writing your
own adapter.

THE OFFSET FORMULA
-------------------
    common_start (ns)  =  max(first_frame_ns) over the take
    offset_k (ms)       =  (common_start − first_frame_ns[k]) / 1e6

The clip whose first frame landed EARLIEST needs no seek — everyone else
must be walked forward far enough to reach the moment the LAST clip
started. `offset_k` is 0 for whichever clip started last and strictly >= 0
for everyone else by construction — a negative offset here would mean the
max was computed wrong.

WHAT IT REJECTS
----------------
  * a v1 sidecar with `clock_offset_ms == 0` and no shared-clock anchor
    (`t_start_shared_ts` missing) — the rig's clock was never actually
    calibrated for that take, so any timestamp in it is a boot-clock reading
    dressed up as a shared one; the first real HexCam rig produced exactly
    this and cutting on it would seek to nonsense.

There is no upper or lower bound on clip count here beyond "at least one
clip found" — how many cameras a rig needs is a consumer concern.

A SIDECAR THAT IS NOT A CLIP
---------------------------
One other kind of sidecar may be lying in the folder, and it is not a camera: a
`kp` label pass (where a pose model thought a body was in one clip). It is
carried as a POINTER — the `.kp` binary stays a file beside the mp4s, exactly
as the mp4s do — and it is OPTIONAL PROVENANCE: a take that never had a pass
run over it is entirely ordinary, and says so by the key not being there.

THE SYNC MANIFEST
-----------------
P18e adds one more optional block, `sync_manifest`: what the rig's clock looked
like at the ARM, frozen there and written by the initiating phone alone. It is
the capture's whole contribution to a reconstruction that happens later,
elsewhere — LIVE 4DGS on the mesh is refused, and the argument is written out
beside `MANIFEST_KEY` below rather than left to the ROADMAP.
"""

import argparse
import json
import os
import sys

FORMAT = "hexcam-take"
VERSION = 1
CLOCK_DOMAIN = "chirp-shared-ns"

# Mirrored from `CamHaul.SIDECAR_V` / `hexcam_trim.SIDECAR_V`.
SIDECAR_V = 3

# The versions this tool reads, and see `hexcam_trim.READS` for why they are two
# rather than one: a v2 sidecar is TRUE and merely says less, where a v1 one is
# a boot clock wearing a shared clock's name. Everything this tool needs was
# already in v2, so v3's three additive fields cost it nothing to accept.
READS = (2, 3)

NS_PER_MS = 1_000_000


class Refusal(Exception):
    """Something is wrong with the take, and a take.json built on it would
    just move the failure downstream to whoever reads it."""


def _pairs(take_dir, take_id):
    """Every mp4 in the directory that has a sidecar beside it, in directory
    order.

    ONE CONVENTION SINCE chirp24: every clip in a take is
    `<take_id>_<device>.mp4`, the collector's own included. It was not always
    so — the phone that hosted the take folder wrote a bare `<take_id>.mp4`
    while every clip pulled off a peer carried the suffix, and the one file
    that never travelled was the one this function could not pair by
    convention. A real shoot ended with the owner renaming it by hand.

    The bare form is still accepted, and deliberately: takes shot on a build
    from before that fix are on real phones and still worth reading.

    BUT THE NAME IS NOT THE AUTHORITY — the sidecar is (chirp25). A stage pass
    is minted as its OWN session, `<fabric>-stage-<gen>`, precisely because it
    has no rig and no shared clock to belong to; a solo orbit shot in the same
    room therefore lands in the folder under a name that shares nothing with
    it. Pairing on the prefix dropped exactly that clip and said nothing, which
    is the one failure this tool is supposed to make impossible. So EVERY
    sidecar in the directory is read, and `check` — which can see what each
    clip says it is — decides which of them belong together.

    A prefix-matching mp4 with no sidecar is still refused: it is claiming to
    be one of ours and cannot say what it was. A foreign-named one without a
    sidecar claims nothing and is simply not a clip of this take."""
    found = []
    for name in sorted(os.listdir(take_dir)):
        if not name.endswith(".mp4"):
            continue
        stem = name[:-4]
        side = os.path.join(take_dir, stem + ".json")
        if not os.path.exists(side):
            if stem == take_id or stem.startswith(take_id + "_"):
                raise Refusal(f"{name} has no sidecar beside it")
            continue
        found.append((os.path.join(take_dir, name), side))
    return found


def load(mp4_path, side_path):
    with open(side_path, "r", encoding="utf-8") as f:
        d = json.load(f)

    v = d.get("v", 0)
    if v not in READS:
        boot_like = d.get("clock_offset_ms", 0) == 0 and "t_start_shared_ts" not in d
        if boot_like:
            raise Refusal(
                f"{os.path.basename(side_path)} is a v1 sidecar with "
                f"clock_offset_ms=0 and no shared-clock anchor - this take's "
                f"rig clock was never actually calibrated, its timestamps are "
                f"not comparable across cameras, and seeking on them would "
                f"silently misalign the reconstruction")
        raise Refusal(
            f"{os.path.basename(side_path)} is sidecar version {v}; "
            + "this tool reads " + ", ".join(f"v{k}" for k in READS))

    for key in ("first_frame_shared_ts", "t_start_shared_ts", "fps", "device_id",
                "cam_index", "duration_ms", "bytes", "take_id", "resolution", "lens"):
        if key not in d:
            raise Refusal(f"{os.path.basename(side_path)} has no `{key}`")

    d["_mp4"] = mp4_path
    d["_filename"] = os.path.basename(mp4_path)
    return d


def check(clips):
    n = len(clips)
    if n < 1:
        raise Refusal("no clips found")

    # ONE TAKE — AMONG THE CLIPS THAT WERE SHOT AS ONE. A stage pass carries a
    # take id of its own by construction (the recorder mints `<fabric>-stage-N`
    # for a solo orbit that has no rig to be part of), so holding it to the
    # rig's take id would refuse every folder that has one in it. What it shares
    # with the rig is the room and the folder, not an instant, and nothing
    # downstream reads its take id.
    takes = {c["take_id"] for c in clips if _role_of(c) != ROLE_STAGE}
    if len(takes) > 1:
        raise Refusal(
            "these clips are from " + str(len(takes))
            + " different takes: " + ", ".join(sorted(takes)))

    # ONE ANCHOR, OR THESE TIMESTAMPS ARE NOT COMPARABLE. Mirrored from
    # `hexcam_trim.check` — see that module for why this matters.
    anchors = {int(c["t_start_shared_ts"]) for c in clips
               if _role_of(c) != ROLE_STAGE}
    if len(anchors) > 1:
        raise Refusal(
            "these clips name " + str(len(anchors)) + " different arm instants "
            "- they were not converted against one shared clock, so their "
            "first-frame timestamps cannot be compared")

    # ONE CAMERA CANNOT BE TWO VIEWS OF ONE INSTANT — but a phone that shot the
    # stage pass and then stood in the rig is one camera at two DIFFERENT times,
    # which is ordinary and is the whole point of a stage pass.
    devices = [c["device_id"] for c in clips if _role_of(c) != ROLE_STAGE]
    if len(set(devices)) != len(devices):
        raise Refusal("two clips claim the same device - one camera cannot be two views")


def assign_cams(clips, log):
    """Dense 0..C-1 camera indices. Sorted by (cam_index, device_id) so the
    order is deterministic even when sidecars collide or skip: two clips
    both claiming cam_index 0 is exactly as dense-incompatible as a gap, and
    both are fixed the same way — by position in this sorted order, not by
    trusting the sidecar's own number.

    STAGE PASSES SORT LAST, whatever cam_index they claim. The ring's slots and
    every solved pose name cameras by this number, so a solo orbit joining the
    folder must not renumber the rig it was never part of."""
    ordered = sorted(clips, key=lambda c: (_role_of(c) == ROLE_STAGE,
                                           int(c["cam_index"]), c["device_id"]))
    raw = [int(c["cam_index"]) for c in ordered]
    dense = list(range(len(ordered)))
    if raw != dense:
        log(f"cam_index remap: sidecars said {raw}, reassigned to {dense} "
            f"(gap or collision in the original indices)")
        for c, new_cam in zip(ordered, dense):
            if int(c["cam_index"]) != new_cam:
                log(f"  cam_index {c['cam_index']} (device {c['device_id'][:12]}, "
                    f"{c['_filename']}) -> cam {new_cam}")
    for c, new_cam in zip(ordered, dense):
        c["_cam"] = new_cam
    return ordered


def _resolution(value):
    """Sidecars carry resolution as `"WxH"`; the schema wants `[w, h]`."""
    if isinstance(value, (list, tuple)):
        w, h = value
        return [int(w), int(h)]
    w, h = str(value).lower().split("x")
    return [int(w), int(h)]


POSE_FRAME = "clip-px"

# ── WHAT A SOLVED POSE LOOKS LIKE, AND WHOSE JOB IT IS ──────────────────────
#
# HEXCAM NEVER COMPUTES A POSE. It records clips and says when each frame was;
# where the cameras actually were is a solver's answer, and this tool's whole
# involvement is to carry that answer without corrupting it.
#
# THE CONVENTION, agreed with the downstream consumer and stated here once:
#
#   R, t are CAMERA-FROM-WORLD, OpenCV/COLMAP semantics — x_cam = R @ x_world + t
#   R is nine numbers, ROW-MAJOR
#   the world frame is GRAVITY-UP, origin at the RING CENTRE
#   it is METRIC if and only if `rig.radius_m` is present; otherwise it is
#   correct up to one unknown scale
#   K is [fx, fy, cx, cy] in pixels of the clip as delivered — `frame` says so
#
# Any of that being wrong is a reconstruction that is confidently the wrong
# shape, so a malformed `poses` is REFUSED here rather than passed on. A take
# with no poses at all is entirely ordinary and is not an error.
def validate_poses(poses, cams):
    """Refuse anything that is not the agreed pose shape. Returns the list,
    normalized to plain floats and sorted by `cam`."""
    if poses is None:
        return None
    if not isinstance(poses, list) or not poses:
        raise Refusal(
            "`poses` is present but is not a non-empty list - a take with no "
            "solve should carry `poses: null`, not an empty one")
    out = []
    seen = set()
    for i, p in enumerate(poses):
        where = f"poses[{i}]"
        if not isinstance(p, dict):
            raise Refusal(f"{where} is not an object")
        for key in ("cam", "R", "t", "K", "frame", "solver", "rms_px"):
            if key not in p:
                raise Refusal(f"{where} has no `{key}`")
        cam = p["cam"]
        if not isinstance(cam, int) or isinstance(cam, bool):
            raise Refusal(f"{where}.cam is not an integer")
        if cam in seen:
            raise Refusal(f"two poses claim cam {cam} - one camera has one pose")
        seen.add(cam)
        if cams and cam not in cams:
            raise Refusal(
                f"{where} is for cam {cam}, which is not in this take "
                f"({sorted(cams)}) - a pose for a camera that did not record "
                f"is a pose for somebody else's take")
        _numbers(p["R"], 9, f"{where}.R", "nine, row-major")
        _numbers(p["t"], 3, f"{where}.t")
        _numbers(p["K"], 4, f"{where}.K", "fx, fy, cx, cy")
        if p["frame"] != POSE_FRAME:
            raise Refusal(
                f"{where}.frame is {p['frame']!r}; this schema's intrinsics are "
                f"in {POSE_FRAME!r} - pixels of the clip as delivered")
        if not isinstance(p["solver"], str) or not p["solver"]:
            raise Refusal(f"{where}.solver must name what solved it")
        rms = p["rms_px"]
        if isinstance(rms, bool) or not isinstance(rms, (int, float)):
            raise Refusal(f"{where}.rms_px is not a number")
        out.append({
            "cam": cam,
            "R": [float(x) for x in p["R"]],
            "t": [float(x) for x in p["t"]],
            "K": [float(x) for x in p["K"]],
            "frame": POSE_FRAME,
            "solver": p["solver"],
            "rms_px": float(rms),
        })
    return sorted(out, key=lambda p: p["cam"])


def _numbers(value, n, where, shape=""):
    if not isinstance(value, list) or len(value) != n:
        raise Refusal(
            f"{where} must be {n} numbers"
            + (f" ({shape})" if shape else ""))
    for x in value:
        if isinstance(x, bool) or not isinstance(x, (int, float)):
            raise Refusal(f"{where} has a non-number in it: {x!r}")


def carry_poses(out_path, take, log):
    """PRESERVE A SOLVE ACROSS A REBUILD.

    A consumer writes its answer back — into `take.json` itself, or beside it as
    `take.solved.json` (some keep the input immutable and do the latter). Either
    way, rebuilding the take.json from the sidecars must not silently throw that
    answer away: hours of solving live in those nine numbers, and a `poses: null`
    landing on top of them looks exactly like a take that was never solved.

    So an existing file at the output path is read first, and its poses are
    validated and carried forward. Malformed ones are refused LOUDLY rather than
    dropped, because dropping is the failure this function exists to prevent."""
    cams = {c["cam"] for c in take["clips"]}
    for path, label in ((out_path, "take.json"),
                        (_solved_beside(out_path), "take.solved.json")):
        if not path or not os.path.exists(path):
            continue
        try:
            with open(path, "r", encoding="utf-8") as f:
                prior = json.load(f)
        except (OSError, ValueError, json.JSONDecodeError) as e:
            raise Refusal(f"could not read the {label} already here: {e}")
        if not isinstance(prior, dict):
            continue
        # THE MANIFEST IS CARRIED BEFORE THE EARLY RETURN, not after it. A
        # take.json holding both a solve and a clock table must not lose the
        # second one merely because the first was found first.
        _carry_sync_manifest(prior, take, label, log)
        poses = validate_poses(prior.get("poses"), cams)
        if poses:
            take["poses"] = poses
            log(f"carried {len(poses)} solved pose(s) forward from {label}")
            return take
    return take


def _carry_sync_manifest(prior, take, label, log):
    """A MANIFEST WRITTEN BACK BY A CONSUMER SURVIVES A REBUILD TOO.

    Same law as `carry_poses` and for the same reason: the sidecars are the
    ordinary source of this block, but a take pulled together by hand — or one
    whose sidecars predate P18e and whose clock table was reconstructed from a
    log afterwards — has the answer only in the take.json. A rebuild that
    dropped it would look exactly like a rig that never measured its clocks.

    THE SIDECARS WIN WHEN THEY HAVE ONE. They are the record of the shoot; the
    take.json is what travels."""
    if take.get(MANIFEST_KEY) is not None:
        return
    block = validate_sync_manifest(prior.get(MANIFEST_KEY))
    if block is None:
        return
    take[MANIFEST_KEY] = block
    log(f"carried the sync manifest forward from {label}")
    _fill_sync_summary(take, block)


def _solved_beside(out_path):
    """`take.json` -> `take.solved.json`, beside it."""
    if not out_path:
        return None
    base = out_path[:-5] if out_path.endswith(".json") else out_path
    return base + ".solved.json"


# ── WHAT A CLIP IS FOR ──────────────────────────────────────────────────────
# `rig` is one camera of several, all opening on one instant. `stage` is a solo
# pass round an empty set: structure, not performance. Sidecars written before
# chirp24 carry no role at all, and every one of them is a rig clip — which is
# what the default says.
ROLE_RIG = "rig"
ROLE_STAGE = "stage"
ROLES = (ROLE_RIG, ROLE_STAGE)

# ── AND ONE THING IN THE FOLDER THAT IS NOT A CLIP AT ALL: A LABEL PASS ─────
# A `kp` sidecar describes a `.kp` file: where a pose model thought a body was,
# frame by frame, in one clip. It is PROVENANCE, not capture — nothing in it was
# true when the shutter opened, and a take that never had a pass run over it is
# entirely ordinary. It has no mp4 of its own, so it never enters `clips`,
# never gets a `cam`, and never anchors the take; unlike a clip, it is ABOUT a
# clip, so it rides that clip's entry. See docs/kp-pass.md and
# tools/kp_pass.py, which writes them.
ROLE_KP = "kp"

# The `v` a kp sidecar carries. One version so far, and a future one is refused
# rather than defaulted — the same discipline SIDECAR_V has.
KP_V = 1

# What a kp sidecar must say before this tool will believe it is one.
KP_REQUIRED = ("take_id", "source", "space", "model", "lane", "frames",
               "present", "first_ns", "last_ns", "file")

# WHAT RIDES THE CLIP. The rest of the sidecar — `take_id`, `sid`, `gen`,
# `device_id`, `source` — is either already at the top level, already on the clip
# entry the block hangs off, or is the very key that put it there. Repeating any
# of it would be one more place for a rebuild to disagree with itself. `coco17`
# stays in the sidecar too: it is the reader of the `.kp` that needs the landmark
# map, and the reader of the `.kp` has the sidecar in its hand.
KP_CARRY = ("space", "model", "lane", "frames", "present", "first_ns",
            "last_ns", "file")


def _kp_sidecars(take_dir, log):
    """Every `role: "kp"` sidecar in the directory, found by what it says:
    by what they SAY, not by what they are called.

    A malformed one is refused rather than skipped. The skip is reserved for a
    file that never claimed to be one of these — `take.json` itself lands in
    this directory — because silently dropping a pass that says `role: "kp"` and
    then gets one field wrong is exactly how a take arrives looking unlabelled.
    """
    out = []
    for name in sorted(os.listdir(take_dir)):
        if not name.endswith(".json"):
            continue
        path = os.path.join(take_dir, name)
        try:
            with open(path, "r", encoding="utf-8") as f:
                d = json.load(f)
        except (OSError, ValueError, json.JSONDecodeError):
            continue
        if not isinstance(d, dict) or d.get("role") != ROLE_KP:
            continue
        v = d.get("v")
        if v != KP_V:
            raise Refusal(
                f"{name} is a kp sidecar of version {v!r}; this tool reads "
                f"v{KP_V}")
        for key in KP_REQUIRED:
            if key not in d:
                raise Refusal(f"{name} is a kp sidecar with no `{key}`")
        pointer = os.path.join(take_dir, d["file"])
        if not os.path.exists(pointer):
            raise Refusal(
                f"{name} points at {d['file']}, which is not beside it - the "
                f"landmarks live in that file and this sidecar is the only "
                f"thing that says where")
        d["_name"] = name
        out.append(d)
    if out:
        log(f"{len(out)} label pass(es) beside the clips")
    return out


def kp_of(sidecars, clips):
    """`{mp4 filename: [block, ...]}` — each pass as its sidecar wrote it,
    filed under the clip it was run over.

    THE `source` IS THE BOND, not the filename's prefix and not the device id. A
    pass names the mp4 it watched, and that is the only claim about which clip
    it belongs to that anybody actually wrote down.

    A pass whose `source` names no clip here is REFUSED. It is a set of labels
    for footage that is not in this take, and filing it under some other clip
    would hand a trainer one camera's body wearing another camera's timestamps.

    A pass whose `take_id` disagrees with its clip's is refused for the same
    reason a foreign rig clip is: the sidecar, not the folder, is the authority
    on what a file belongs to, and a stage pass carries its own take id — which
    its own label pass copies, so the two still agree.

    TWO SPACES ARE TWO ENTRIES and that is the ordinary case: `kp_pass.py`
    writes one file per landmark space so a reader never has to ask which of two
    arrays it is holding. Two passes claiming ONE space for one clip is a
    directory holding two answers to one question, and picking is a coin toss.
    """
    by_file = {c["_filename"]: c for c in clips}
    out = {}
    for d in sidecars:
        source = d["source"]
        clip = by_file.get(source)
        if clip is None:
            raise Refusal(
                f"{d['_name']} is a label pass over {source!r}, which is not a "
                f"clip of this take - those landmarks belong to somebody "
                f"else's footage")
        if d["take_id"] != clip["take_id"]:
            raise Refusal(
                f"{d['_name']} says take {d['take_id']!r} but {source} is from "
                f"take {clip['take_id']!r} - one of them is describing a "
                f"different shoot")
        blocks = out.setdefault(source, [])
        if any(b["space"] == d["space"] for b in blocks):
            raise Refusal(
                f"two label passes claim the {d['space']!r} space for {source} "
                f"- one clip in one space has one answer")
        blocks.append({k: d[k] for k in KP_CARRY})
    for blocks in out.values():
        blocks.sort(key=lambda b: (b["space"], b["file"]))
    return out


def _role_of(clip):
    role = clip.get("role", ROLE_RIG)
    if role not in ROLES:
        raise Refusal(
            f"{clip['_filename']} says its role is {role!r}; this tool knows "
            + ", ".join(repr(r) for r in ROLES))
    return role


RING_TEMPLATES = ("ring4", "ring6", "ring8")

# ── THE SPARSE RIGS, AND WHY THEY ARE IN THE SAME TUPLE ─────────────────────
#
# Mirrored from `scripts/net/rig_plan.gd`, which owns the vocabulary. A `sweep`
# moves the cameras between passes and a `spin` turns the subject; the number is
# the MARKS round the circle, never the handsets, so `sweep8` is eight
# viewpoints whether two phones covered them or three.
#
# They are ordinary rings as far as everything below this line is concerned:
# same centre, same radius, same slot shape, and a leg's `slots` are simply the
# marks that leg's phones actually stood on. What is different rides in the
# optional `sweep` sub-block, and a reader that ignores it still reads a correct
# set of marks for the clips in THIS file.
SPARSE_TEMPLATES = ("sweep6", "sweep8", "spin6", "spin8")
ALL_TEMPLATES = RING_TEMPLATES + SPARSE_TEMPLATES

# The two things a sparse pass can be. `place` is the only word `stitched_by`
# ever carries and it is the honest one — see `_sweep_of`.
SWEEP_MOVES = ("cameras", "subject")
STITCH_BY = "place"

# THE SENTENCE, restated rather than trusted. A file that arrived carrying a
# different claim about what a pass proves does not get to change what is true
# about it; `rig_plan.gd`'s `stitch_caveat` is the same string, said once in each
# language this format is written in.
STITCH_CAVEAT = ("the passes of this take share a place, not an instant - "
                 "only the cameras inside one pass were measured against each other")


def _sweep_of(block, filename):
    """One pass of a sparse rig, or None for a filled ring.

    ── WHAT THIS BLOCK IS ACTUALLY FOR ────────────────────────────────────────

    A take.json describes ONE sub-take: one arm, one instant, one set of clips
    whose shutters the sync manifest proves agreed. A sweep or a spin is several
    of those, minutes apart, and NOTHING measures the gap between them. What
    joins them is `group` — the same string in every leg's take.json — plus the
    ring they were all laid out on.

    So this block is the join key and the caveat, and it refuses whole rather
    than in part: a leg that says it is leg 3 of a 2-leg shoot, or one with no
    group to be joined to, is a claim nobody can act on, and dropping it quietly
    is how four sub-takes arrive looking like four unrelated shoots.
    """
    if block.get("sweep") is None:
        return None
    s = block["sweep"]
    if not isinstance(s, dict):
        raise Refusal(f"{filename} carries a `sweep` that is not an object")
    for key in ("group", "leg", "legs", "phones", "moves"):
        if key not in s:
            raise Refusal(f"{filename} has a sweep with no `{key}`")
    group = str(s["group"])
    leg, legs = int(s["leg"]), int(s["legs"])
    if not group:
        raise Refusal(
            f"{filename} is one pass of a sparse rig with NO GROUP to be joined "
            f"to - an orphan sub-take claiming a shoot it cannot name")
    if legs <= 0 or not 0 <= leg < legs:
        raise Refusal(
            f"{filename} says it is pass {leg + 1} of {legs}, which is not a "
            f"pass that exists")
    if str(s["moves"]) not in SWEEP_MOVES:
        raise Refusal(
            f"{filename} says its passes move {s['moves']!r}; a sparse rig "
            f"moves the " + " or the ".join(SWEEP_MOVES))
    marks = s.get("marks")
    return {
        "group": group,
        "leg": leg,
        "legs": legs,
        "phones": int(s["phones"]),
        "moves": str(s["moves"]),
        "stitched_by": STITCH_BY,
        "marks": [int(m) for m in marks] if isinstance(marks, list) else [],
        "note": STITCH_CAVEAT,
    }


def rig_of(clips, log):
    """The ring this take was shot in, or None for a free-form shoot.

    THE RING IS A CAPTURE FACT, which is why it rides a sidecar at all: a
    sidecar says what was true when the shutter opened, and "these cameras were
    asked to stand in a ring of four, two metres out" is exactly that — and it
    is the one thing about the rig's geometry a solver cannot recover from the
    pixels.

    IT IS WRITTEN BY THE HOST ALONE (the phone holding slot 0), so a take has
    one copy of it rather than four that might disagree. This still checks:
    two sidecars carrying DIFFERENT rings is a take assembled from two shoots,
    and guessing which ring was meant would place a solver's whole world frame
    on a coin toss.
    """
    seen = []
    for c in clips:
        if _role_of(c) == ROLE_STAGE:
            # A SOLO ORBIT WAS NOT IN THE RING. It may carry a copy of whatever
            # ring the phone last knew about — that is the phone remembering,
            # not the take — and letting a stale copy argue with the host's
            # would refuse a take over a fact the stage pass has no standing on.
            continue
        block = c.get("rig") or None
        if not block:
            continue
        if block.get("template") not in ALL_TEMPLATES:
            raise Refusal(
                f"{c['_filename']} names a ring this tool does not know "
                f"({block.get('template')!r}) - a half-understood ring would "
                f"put a solver's world frame on marks nobody chose")
        slots = block.get("slots")
        if not isinstance(slots, list) or not slots:
            raise Refusal(f"{c['_filename']} carries a ring with no slots in it")
        for s in slots:
            for key in ("cam", "azimuth_deg", "tilt_deg"):
                if key not in s:
                    raise Refusal(
                        f"{c['_filename']} has a ring slot with no `{key}`")
        seen.append((c["_filename"], block))
    if not seen:
        return None
    first = json.dumps(seen[0][1], sort_keys=True)
    for name, block in seen[1:]:
        if json.dumps(block, sort_keys=True) != first:
            raise Refusal(
                f"{seen[0][0]} and {name} describe DIFFERENT rings - these "
                f"clips were not shot in one rig")
    if len(seen) > 1:
        log(f"{len(seen)} sidecars carry the same ring; the host's is enough")
    block = seen[0][1]
    sweep = _sweep_of(block, seen[0][0])
    log(f"ring: {block['template']}, radius {block.get('radius_m')} m, "
        f"height {block.get('height_m')} m")
    out = {
        "template": block["template"],
        "radius_m": block.get("radius_m"),
        "height_m": block.get("height_m"),
        "slots": [
            {"cam": int(s["cam"]),
             "azimuth_deg": float(s["azimuth_deg"]),
             "tilt_deg": float(s["tilt_deg"])}
            for s in sorted(block["slots"], key=lambda s: int(s["cam"]))
        ],
    }
    # ABSENT, NEVER NULL — the rule `rig` itself follows in this file. A filled
    # ring has no passes to describe, and a `sweep: null` would be a third case
    # every reader has to tell apart from the missing key.
    if sweep is not None:
        out["sweep"] = sweep
        log(f"sweep: pass {sweep['leg'] + 1} of {sweep['legs']}, group "
            f"{sweep['group']}, marks {sweep['marks']} - {STITCH_CAVEAT}")
    return out


# ── THE SYNC MANIFEST: WHAT THE RIG'S CLOCK LOOKED LIKE AT THE ARM ──────────
#
# P18e. Mirrored from `scripts/net/sync_manifest.gd`, which owns the shape and
# writes it. One row per camera — its slot, how far its clock ran from the rig
# host's in nanoseconds, how well that was measured, and how old the measurement
# already was when the shutter was scheduled.
#
# IT IS FROZEN AT THE ARM AND WRITTEN BY ONE PHONE. Only the initiator's clock
# is the one this take's timestamps are already expressed on, so only the
# initiator's sidecar carries a table — the same rule that makes slot 0 the only
# phone to write the ring. Two DIFFERENT tables in one folder is therefore a
# take assembled out of two shoots, and it is refused rather than picked from.
#
# ── AND THE THING A READER REACHES FOR NEXT, WHICH IS NOT HERE ──────────────
#
# A per-camera clock table for a 4D Gaussian-splat rig invites exactly one
# question: where is the reconstruction? IT IS NOT IN THIS PIPELINE AND IT IS
# NOT COMING TO THE MESH — the ruling is in docs/ROADMAP.md, Phase 18:
#
#   * 30–60 Mbit/s PER CAMERA is what the footage costs. Four cameras is a
#     quarter of a gigabit across phone radios in a room, against a mesh whose
#     unit of work is one 1472-byte datagram.
#   * SPLAT TRAINING IS GPU-HOURS per take, on a desktop card.
#
# So the swarm owns the CAPTURE. Footage stays on the phone that shot it, the
# mesh carries a few hundred bytes saying WHEN, and this tool's whole job is to
# hand a later, off-mesh solver enough to trust the shutters agreed — because by
# then nobody can go back and check. `tools/hexcam_splat.py` prepares inputs for
# such a solver; it does not run one either.
MANIFEST_KEY = "sync_manifest"

# The `v` a manifest carries. One so far, and a future one is refused rather
# than defaulted — the same discipline SIDECAR_V and KP_V have.
MANIFEST_V = 1

# What a row must say before this tool will believe it is a camera.
MANIFEST_ROW_KEYS = ("id", "cam", "offset_ns", "jitter_ms", "age_ms", "hops")


def validate_sync_manifest(block):
    """Refuse anything that is not the agreed manifest shape. Returns the block
    normalized, or None when there is not one — absent is ordinary."""
    if block is None:
        return None
    if not isinstance(block, dict):
        raise Refusal(f"`{MANIFEST_KEY}` is present but is not an object")
    v = block.get("v")
    if v != MANIFEST_V:
        raise Refusal(
            f"`{MANIFEST_KEY}` is version {v!r}; this tool reads v{MANIFEST_V}")
    for key in ("reference", "at_ns", "cams"):
        if key not in block:
            raise Refusal(f"`{MANIFEST_KEY}` has no `{key}`")
    cams = block["cams"]
    if not isinstance(cams, list) or not cams:
        raise Refusal(
            f"`{MANIFEST_KEY}.cams` is not a non-empty list - a take with no "
            f"clock table should carry no `{MANIFEST_KEY}` at all")
    seen = set()
    rows = []
    for i, row in enumerate(cams):
        where = f"{MANIFEST_KEY}.cams[{i}]"
        if not isinstance(row, dict):
            raise Refusal(f"{where} is not an object")
        for key in MANIFEST_ROW_KEYS:
            if key not in row:
                raise Refusal(f"{where} has no `{key}`")
        cam = row["cam"]
        if isinstance(cam, bool) or not isinstance(cam, int):
            raise Refusal(f"{where}.cam is not an integer")
        if cam in seen:
            raise Refusal(
                f"two manifest rows claim cam {cam} - one camera has one clock")
        seen.add(cam)
        rows.append({
            "id": str(row["id"]),
            "cam": cam,
            # NANOSECONDS, AND AN INTEGER. The rest of this schema does its
            # instant arithmetic in integer nanoseconds; a float here would be
            # a second, lossier spelling of a number that already exists.
            "offset_ns": int(row["offset_ns"]),
            "jitter_ms": float(row["jitter_ms"]),
            "age_ms": int(row["age_ms"]),
            "hops": int(row["hops"]),
        })
    out = {
        "v": MANIFEST_V,
        "reference": str(block["reference"]),
        "at_ns": int(block["at_ns"]),
        "cams": sorted(rows, key=lambda r: r["cam"]),
    }
    # CARRIED WHEN IT IS THERE, and it is what tells a reader which build's
    # tolerance this take was shot under. An older writer said nothing.
    gate = block.get("gate")
    if isinstance(gate, dict) and gate:
        out["gate"] = {"max_jitter_ms": float(gate["max_jitter_ms"]),
                       "max_clock_age_ms": int(gate["max_clock_age_ms"])} \
            if "max_jitter_ms" in gate and "max_clock_age_ms" in gate else None
        if out["gate"] is None:
            raise Refusal(
                f"`{MANIFEST_KEY}.gate` is present but does not name both "
                f"`max_jitter_ms` and `max_clock_age_ms`")
    return out


def sync_manifest_of(clips, log):
    """The take's clock table, or None.

    Found by reading every clip's sidecar, because only one of them carries it
    and which one is a fact about who pressed ARM rather than about the folder.
    TWO DIFFERENT TABLES is a take assembled out of two shoots — the same
    refusal `rig_of` makes about two different rings, and for the same reason:
    picking would put a reader's whole confidence in the shutters on a coin
    toss."""
    seen = []
    for c in clips:
        block = validate_sync_manifest(c.get(MANIFEST_KEY))
        if block is None:
            continue
        if _role_of(c) == ROLE_STAGE and len(clips) > 1:
            # A SOLO ORBIT'S TABLE IS ABOUT NOBODY. It has one row, itself, and
            # letting it argue with the rig host's would refuse a take over a
            # fact the stage pass has no standing on — exactly the ruling
            # `rig_of` makes about a stale ring on a stage clip.
            continue
        seen.append((c["_filename"], block))
    if not seen:
        return None
    first = json.dumps(seen[0][1], sort_keys=True)
    for name, block in seen[1:]:
        if json.dumps(block, sort_keys=True) != first:
            raise Refusal(
                f"{seen[0][0]} and {name} carry DIFFERENT sync manifests - one "
                f"take has one clock table, so these clips were not shot as "
                f"one take")
    block = seen[0][1]
    bad = manifest_refusals(block)
    if bad:
        # NOT A REFUSAL. The rig already refused at the shutter or it would not
        # have recorded; a table that fails the gate here is a take shot on an
        # older build, a hand-assembled folder, or a stage pass. Saying so is
        # useful; throwing the take away a week later is not.
        for line in bad:
            log(f"sync manifest: {line}")
    log(f"sync manifest: {len(block['cams'])} camera(s) against "
        f"{block['reference']}, worst jitter {_worst_jitter_ms(block)} ms")
    return block


def _worst_jitter_ms(block):
    return max((r["jitter_ms"] for r in block["cams"]), default=0.0)


def _oldest_age_ms(block):
    ages = [r["age_ms"] for r in block["cams"] if r["age_ms"] >= 0]
    return max(ages) if ages else None


def manifest_refusals(block):
    """The gate's own verdict, read off the FROZEN table instead of off a live
    clock — so a person holding a take.json a week later is told which camera
    was the problem in the same words the shoot would have used.

    Mirrors `SyncManifest.refusals`. Empty for a rig that was good."""
    gate = block.get("gate")
    if not gate:
        return []
    max_jit = gate["max_jitter_ms"]
    max_age = gate["max_clock_age_ms"]
    out = []
    for r in block["cams"]:
        if r["id"] == block["reference"]:
            continue
        if r["hops"] <= 0 or r["jitter_ms"] < 0:
            out.append(f"{r['id']} has no clock this rig can trust")
        elif r["jitter_ms"] > max_jit:
            out.append(f"{r['id']}'s clock is only good to "
                       f"{r['jitter_ms']:.1f} ms and I need {max_jit:.1f}")
        elif r["age_ms"] > max_age:
            out.append(f"my clock with {r['id']} was measured "
                       f"{r['age_ms'] // 60_000} minutes ago - chirp again")
    return out


def _fill_sync_summary(take, block):
    """The two `sync` fields that have been None since v1 of this schema, said
    once at the top rather than found by scanning the table below."""
    take["sync"]["max_pairwise_jitter_ms"] = _worst_jitter_ms(block)
    oldest = _oldest_age_ms(block)
    take["sync"]["age_s"] = None if oldest is None else round(oldest / 1000.0, 3)


# ── WHAT RIDES A CLIP, AND WHY IT IS COPIED RATHER THAN COMPUTED ────────────
#
# A consumer holding `take.json` and the mp4s beside it should never have to
# open a sidecar. The sidecars are the record of the shoot; the take.json is
# what travels, and a take that arrives without its sidecars is an ordinary
# thing (they are small, they are easy to leave behind, and nothing about the
# clips themselves says a `.json` was ever meant to come along).
#
# So each clip's own calibration is LIFTED VERBATIM — the same object the
# sidecar wrote, byte for byte. This tool does not rescale `fx_px` to a
# delivered resolution, does not reorder `distortion`, does not fill a missing
# `principal` with a convention and does not invent an `orientation` for a
# phone whose sensors said nothing. Every one of those would be this tool
# having an opinion about geometry, which is the one thing it must never have:
# a fabricated number is worse than a missing one, and the sidecar is truth.
#
# ABSENT, NOT NULL — and `{}` is absence too. A handset that could not measure
# writes an empty block, and carrying that forward would hand every reader a
# third case to handle in exchange for no information at all.
LIFTED = ("intrinsics", "orientation", "stage_dir", "stage_note")


def _lift(clip, out):
    for key in LIFTED:
        value = clip.get(key)
        if value or value == 0:
            out[key] = value
    if _is_initiator(clip):
        out["initiator"] = True
    return out


# ── WHOSE THUMB STARTED THE TAKE ────────────────────────────────────────────
#
# A CAPTURE FACT of exactly the kind the ring is. The phone that pressed ARM
# was in somebody's HAND at `t_start` while the others sat on stands, so its
# `orientation` block is the one prior in the take a solver should weigh
# least — field data has that phone's gravity sample still settling when the
# shutter opens. This tool weighs nothing; it carries the fact.
#
# CARRIED, NEVER INFERRED — and the inference it replaces was a naming
# coincidence. Downstream used to read the take id's prefix and match it
# against a `device_id`, which is true only because `CamSession._mint_sid`
# happens to build a sid out of the initiator's own id. A recorder that
# renamed a folder, or a take pulled together by hand, broke it silently.
#
# ABSENT IS UNKNOWN. `initiator` is written only on the initiating phone's
# sidecar and only from chirp25 on, so every sidecar this codebase wrote
# before that says nothing at all — which is the honest answer and not `false`.
def _is_initiator(clip):
    return clip.get("initiator") is True


def initiator_of(clips, log):
    """The device that armed this take, or None.

    A convenience for a reader that has the flag on a clip already: it is the
    same fact said once at the top rather than found by scanning. TWO of them
    is a take assembled out of two shoots, and picking one would hand a solver
    a down-weighting decision made on a coin toss, so it is refused.

    A stage pass is never an initiator — see `CamHaul.sidecar`: a solo orbit
    has no other phone to have initiated anything FOR — and one that somehow
    carries the flag is ignored here rather than allowed to name the rig's."""
    named = [c for c in clips if _is_initiator(c) and _role_of(c) != ROLE_STAGE]
    if not named:
        return None
    devices = {c["device_id"] for c in named}
    if len(devices) > 1:
        raise Refusal(
            str(len(devices)) + " clips claim to have started this take ("
            + ", ".join(sorted(devices)) + ") - one thumb pressed ARM, so "
            "these clips were not shot as one take")
    log(f"initiator: {named[0]['device_id']} (its gravity prior was measured "
        f"in somebody's hand)")
    return named[0]["device_id"]


def build(clips, take_id, log, kp=None):
    # ── STAGE PASSES DO NOT ANCHOR THE TAKE (chirp24) ──────────────────────
    # A `stage` clip is a solo pass round an EMPTY set — structure, not
    # performance — recorded by one phone with no rig and no shared instant to
    # be part of. Letting it into `max(first_frame_ns)` would move the take's
    # common start to whenever somebody happened to walk round the room, and
    # every real camera would be seeked forward past the thing being filmed.
    # WHICH PASS BELONGS TO WHICH CLIP, decided before any clip entry is built
    # so a pass over footage that is not here refuses the take rather than
    # quietly landing nowhere.
    kp_by_file = kp_of(kp, clips) if kp else {}

    rig_clips = [c for c in clips if _role_of(c) != ROLE_STAGE]
    if not rig_clips:
        # A directory of nothing but stage passes is a legitimate thing to
        # describe; each one anchors only itself.
        rig_clips = clips
    firsts = [int(c["first_frame_shared_ts"]) for c in rig_clips]
    common_start = max(firsts)  # the instant every clip in the take can reach

    clips_out = []
    for c in sorted(clips, key=lambda c: c["_cam"]):
        offset_ms = (common_start - int(c["first_frame_shared_ts"])) / NS_PER_MS
        if _role_of(c) == ROLE_STAGE:
            # IT HAS NOTHING TO BE ALIGNED TO. A seek into a solo pass computed
            # against a rig it was never part of would throw away the beginning
            # of the only clip that has one.
            offset_ms = 0.0
        if offset_ms < 0:
            # Cannot happen given common_start = max(firsts) above; refuse
            # loudly rather than emit a take.json a reader would choke on.
            raise Refusal(
                f"computed a negative offset_ms ({offset_ms}) for "
                f"{c['_filename']} - this is a bug in this tool, not the take")

        entry = _lift(c, {
            "cam": c["_cam"],
            "device_id": c["device_id"],
            "file": c["_filename"],
            "fps": c["fps"],
            "resolution": _resolution(c["resolution"]),
            "lens": c["lens"],
            "first_frame_ns": int(c["first_frame_shared_ts"]),
            "offset_ms": round(offset_ms, 3),
            "duration_ms": c["duration_ms"],
            "bytes": int(c["bytes"]),
            "role": _role_of(c),
        })
        # ABSENT WHEN NOBODY RAN A PASS — not null, not []. The same rule `rig`
        # follows: "no model has looked at this clip" is said by the key not
        # being there.
        blocks = kp_by_file.get(c["_filename"])
        if blocks:
            entry["keypoints"] = blocks
        clips_out.append(entry)

    take = {
        "format": FORMAT,
        "version": VERSION,
        "take_id": take_id,
        "clock_domain": CLOCK_DOMAIN,
        "sync": {
            "max_pairwise_jitter_ms": None,
            "age_s": None,
        },
        "clips": clips_out,
        "poses": None,
    }
    # ABSENT WHEN FREE-FORM. A `rig: null` would be a third thing a reader has
    # to handle; "there was no ring" is said by the key not being there.
    rig = rig_of(clips, log)
    if rig is not None:
        take["rig"] = rig
    # ABSENT WHEN NOBODY SAID, for the same reason `rig` is: an old take whose
    # sidecars predate the flag does not know, and `null` would be a third case
    # meaning the same thing the missing key already means.
    initiator = initiator_of(clips, log)
    if initiator is not None:
        take["initiator_device_id"] = initiator
    # ABSENT WHEN NOBODY FROZE ONE — not null, not {}. Every take shot before
    # P18e is exactly that, and it is still an entirely readable take: the same
    # rule `rig` and `initiator_device_id` follow, so a consumer written
    # against v1 of this schema keeps working untouched.
    manifest = sync_manifest_of(clips, log)
    if manifest is not None:
        take[MANIFEST_KEY] = manifest
        _fill_sync_summary(take, manifest)
    return take


def print_summary(take):
    print(f"{'cam':>3}  {'file':<40}  {'offset_ms':>10}  {'MB':>8}", file=sys.stderr)
    for c in take["clips"]:
        print(f"{c['cam']:>3}  {c['file']:<40}  {c['offset_ms']:>10.3f}  "
              f"{c['bytes'] / 1e6:>8.1f}", file=sys.stderr)


def main(argv=None):
    ap = argparse.ArgumentParser(
        description="Turn one HexCam take directory into a take.json.")
    ap.add_argument("take_dir", help="the take directory (holds <take_id>*.mp4 + .json)")
    ap.add_argument("--out", default=None,
                     help="where to write the take JSON "
                          "(default: <take_dir>/take.json)")
    args = ap.parse_args(argv)

    def log(line):
        print(f"hexcam_take: {line}", file=sys.stderr)

    take_dir = os.path.abspath(args.take_dir)
    take_id = os.path.basename(take_dir.rstrip("/\\"))
    out_path = args.out if args.out is not None else os.path.join(take_dir, "take.json")

    try:
        pairs = _pairs(take_dir, take_id)
        if not pairs:
            raise Refusal(f"no <{take_id}>*.mp4 + .json pairs found in {take_dir}")
        clips = [load(mp4, side) for mp4, side in pairs]
        check(clips)
        clips = assign_cams(clips, log)
        take = build(clips, take_id, log, _kp_sidecars(take_dir, log))
        take = carry_poses(out_path, take, log)
    except Refusal as e:
        print(f"hexcam_take: {e}", file=sys.stderr)
        return 2
    except (OSError, ValueError, json.JSONDecodeError) as e:
        print(f"hexcam_take: could not read a sidecar: {e}", file=sys.stderr)
        return 2

    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(take, f, indent=2)
    log(f"wrote {out_path} ({len(take['clips'])} clips)")
    print_summary(take)
    return 0


if __name__ == "__main__":
    sys.exit(main())
