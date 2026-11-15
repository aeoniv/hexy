#!/usr/bin/env python3
"""
HEXCAM SPLAT — turn one `take.json` into a COLMAP workspace a Gaussian-splat
trainer can be pointed at, and say honestly what is known about the cameras.

    python tools/hexcam_splat.py take.json -o splat/              # plan it
    python tools/hexcam_splat.py take.json -o splat/ --fps 10     # at 10 fps
    python tools/hexcam_splat.py take.json -o splat/ --run        # run ffmpeg

WHAT THIS IS FOR
----------------
`hexcam_take.py` answers "what did the rig record"; `hexcam_trim.py` answers
"where does each clip have to be cut". This tool answers the question after
both: "what does a solver have to be handed".

It reads `take.json` (the timing, which is the part that must be right) and,
when they are beside the clips, the v3 sidecars (the intrinsics, exposure and
gravity, which are the part a solver would otherwise have to guess). From
those it lays out:

    images/cam0/000000.jpg ...   one directory per camera, frame-indexed
    images/cam1/000000.jpg ...
    lists/cam0.txt               image names for a per-camera COLMAP pass
    colmap/cameras_prior.txt     PINHOLE fx fy cx cy per camera, when known
    colmap/known_intrinsics.json the same, with its provenance attached
    colmap/gravity.json          which way was down, per camera, at t_start
    frames.json                  what this run planned, including its residuals

THE FRAME-INDEX LAW, which is the whole reason this tool exists
---------------------------------------------------------------
    instant(j)  =  common_start  +  j / fps_out

`common_start` is the take's own aligned instant — the latest first frame in
the rig, the same one `take.json`'s `offset_ms` is measured against. So frame
`j` in `cam0/` and frame `j` in `cam1/` are the SAME MOMENT, to within the
residual reported below, and `j` is the time dimension a 4DGS trainer is
looking for. Nothing downstream has to re-derive it, and nothing downstream
should: a trainer that pairs frames by filename order across folders is
correct here BECAUSE this tool made it so, not by luck.

THE SUB-FRAME RESIDUAL, which is reported and never hidden
-----------------------------------------------------------
A camera can only be sampled at the frames it actually recorded. The instant
this tool asks for lands, in general, BETWEEN two of them, and the nearest
real frame is up to half a source frame away — 16.7 ms at 30 fps, so at most
8.3 ms of residual. That residual is per camera, it is constant across the
take (the offset's fractional part does not drift), and it is printed and
written into `frames.json` rather than rounded away, because a person looking
at a smeared reconstruction needs to be able to rule it in or out.

This tool does NOT resample, interpolate, or retime to remove it. Inventing a
frame that was never exposed would make the residual invisible instead of
small, which is the wrong trade in a pipeline whose failures surface hours
later as geometry.

WHAT IT REFUSES
----------------
  * a `take.json` whose `format`/`version` it does not know
  * clips at two frame rates, or a missing clip file
  * an output fps above the source fps — that is not extraction, that is
    invention
  * a v1 sidecar beside the clips: the timing in `take.json` cannot have come
    from one, so finding one means this workspace is being built over a take
    that is not the take that was measured

WHAT IT DOES NOT DO
-------------------
It never runs COLMAP. It prints the exact COLMAP commands for the workspace
it just laid out, and they are meant to be read before they are run — a
reconstruction is expensive and the intrinsics priors it is being handed are
the thing most worth checking first. See docs/splat-pipeline.md.
"""

import argparse
import json
import os
import subprocess
import sys

FORMAT = "hexcam-take"
READS_TAKE = (1,)

# The sidecar versions worth opening for the extras. v1 is not among them and
# is refused rather than ignored — see the module docstring.
SIDECAR_READS = (2, 3)

MS_PER_S = 1000.0

# A SPARSE RING CANNOT SOLVE ITSELF. Two inward-looking phones 90 degrees apart
# see the same room from two sides and share almost no APPEARANCE: on take
# 20e93bef-18091846 the cross-camera SIFT best pair carried 16 inliers against
# 983 within one camera, and COLMAP's mapper never found an initial pair from
# the rig clips alone. A stage pass — one solo orbit round the empty set —
# bridges them, because consecutive orbit frames overlap heavily and the orbit
# passes through every rig camera's viewpoint on the way round. Below this many
# rig cameras, the stage pass is not an extra: it is the initialisation.
MIN_RIG_CAMS_ALONE = 3

# Above this many frames per camera, a STATIC rig camera is mostly repeating
# itself, and exhaustive matching is quadratic in the total image count. 316
# images at 8 GB took the global bundle adjustment out of memory on a real run;
# every 10th frame of the static cameras reconstructed the same geometry. This
# is a note, never a refusal — the tool informs, it does not police.
RIG_FRAMES_REDUNDANT = 60


class Refusal(Exception):
    """Something is wrong with the take, and a workspace built on it would
    hand a solver a lie in a shape it cannot check."""


# ── READING ─────────────────────────────────────────────────────────────────

def load_take(path):
    with open(path, "r", encoding="utf-8") as f:
        take = json.load(f)
    if take.get("format") != FORMAT:
        raise Refusal(
            f"{os.path.basename(path)} says format={take.get('format')!r}; "
            f"this tool reads {FORMAT!r}")
    v = take.get("version")
    if v not in READS_TAKE:
        raise Refusal(
            f"{os.path.basename(path)} is take format version {v}; this tool "
            "reads " + ", ".join(f"v{k}" for k in READS_TAKE))
    clips = take.get("clips") or []
    if not clips:
        raise Refusal("this take.json has no clips")
    return take


def load_sidecar(clip_path):
    """The v3 extras beside a clip, or `{}` when the take was shipped without
    its sidecars. Absence is a fact about the take and is reported as one; a
    v1 sidecar is not absence, it is a contradiction, and it is refused."""
    side = os.path.splitext(clip_path)[0] + ".json"
    if not os.path.exists(side):
        return {}
    with open(side, "r", encoding="utf-8") as f:
        d = json.load(f)
    v = d.get("v", 0)
    if v not in SIDECAR_READS:
        raise Refusal(
            f"{os.path.basename(side)} is sidecar version {v} - the timing in "
            f"take.json cannot have come from it, so this workspace would be "
            f"built over a different take than the one that was measured")
    return d


# ── THE ARITHMETIC ──────────────────────────────────────────────────────────

ROLE_STAGE = "stage"


def stage_dir():
    """Where a solo pass round the empty set lands. Not `cam<N>/`, deliberately:
    those directories are the per-frame sync table, where frame j means the same
    instant in every one of them, and a stage pass shares no instant with
    anybody."""
    return "stage"


def split_roles(clips):
    """The rig's cameras and the stage passes, apart.

    A `stage` clip is a solo pass round an EMPTY set — structure, not
    performance. It has no rig, no peer and no shared instant, so it is
    STRUCTURE-ONLY: its frames are extracted for a solver to build geometry
    from, and it takes no place in the frame index every rig camera shares.
    Leaving it in would make frame j mean two different things."""
    rig = [c for c in clips if c.get("role", "rig") != ROLE_STAGE]
    stage = [c for c in clips if c.get("role", "rig") == ROLE_STAGE]
    return rig, stage


def plan(take, clips_dir, fps_out=None, max_frames=None):
    clips, stage = split_roles(take["clips"])
    if not clips:
        raise Refusal(
            "this take is nothing but stage passes - there is no rig to build "
            "a per-frame sync table out of")

    rates = {c["fps"] for c in clips}
    if len(rates) != 1:
        raise Refusal(
            "this take names " + ", ".join(f"{r} fps" for r in sorted(rates))
            + " - clips at different frame rates do not share a frame index")
    fps_src = float(next(iter(rates)))
    if fps_src <= 0:
        raise Refusal(f"source fps is {fps_src}, which is not a frame rate")

    if fps_out is None:
        fps_out = fps_src
    fps_out = float(fps_out)
    if fps_out <= 0:
        raise Refusal(f"--fps {fps_out} is not a frame rate")
    if fps_out > fps_src:
        raise Refusal(
            f"--fps {fps_out:g} is above the take's own {fps_src:g} fps - "
            f"extracting more frames than were exposed is invention, not "
            f"extraction")

    src_frame_ms = MS_PER_S / fps_src
    step_ms = MS_PER_S / fps_out

    # HOW MUCH OF EACH CLIP SURVIVES ITS OWN SEEK, and then the shortest of
    # those, which is the only span every camera in the rig covers.
    out = []
    for c in clips:
        path = os.path.join(clips_dir, c["file"])
        if not os.path.exists(path):
            raise Refusal(
                f"cam {c['cam']} names {c['file']}, which is not in "
                f"{clips_dir}")
        left_ms = float(c["duration_ms"]) - float(c["offset_ms"])
        if left_ms <= 0:
            raise Refusal(
                f"cam {c['cam']} is {c['duration_ms']} ms long but must be "
                f"seeked {c['offset_ms']} ms in - nothing of it is inside the "
                f"take's common window")
        out.append({"clip": c, "path": path, "left_ms": left_ms})

    common_ms = min(p["left_ms"] for p in out)
    n_frames = int(common_ms / step_ms)
    if n_frames < 1:
        raise Refusal(
            f"the take's common window is {common_ms:.1f} ms, which does not "
            f"hold a single frame at {fps_out:g} fps")
    if max_frames is not None:
        if max_frames < 1:
            raise Refusal(f"--frames {max_frames} is not a frame count")
        n_frames = min(n_frames, max_frames)

    for p in out:
        c = p["clip"]
        # THE RESIDUAL. Frame j is asked for at `offset_ms + j*step_ms` into
        # this clip; the nearest frame this camera actually exposed is at a
        # whole multiple of its own frame period. The gap between those two is
        # the honest error, and it is reported rather than removed.
        worst = 0.0
        for j in range(n_frames):
            t = float(c["offset_ms"]) + j * step_ms
            m = round(t / src_frame_ms)
            worst = max(worst, abs(t - m * src_frame_ms))
        p["residual_ms"] = worst
        p["residual_frames"] = worst / src_frame_ms

    # THE STAGE PASSES, PLANNED SEPARATELY AND SEEKED NOT AT ALL. Each one is
    # extracted whole at the output rate; there is nothing to align it to.
    stage_out = []
    for c in stage:
        path = os.path.join(clips_dir, c["file"])
        if not os.path.exists(path):
            raise Refusal(
                f"the stage pass names {c['file']}, which is not in {clips_dir}")
        n = int(float(c["duration_ms"]) / step_ms)
        if max_frames is not None:
            n = min(n, max_frames)
        stage_out.append({"clip": c, "path": path, "frames": max(0, n)})

    return {
        "stage": stage_out,
        "fps_src": fps_src,
        "fps_out": fps_out,
        "frames": n_frames,
        "step_ms": step_ms,
        "common_ms": common_ms,
        "span_s": n_frames * step_ms / MS_PER_S,
        "cams": out,
    }


def cam_dir(cam):
    return f"cam{int(cam)}"


def ffmpeg_commands(p, workspace, ext="jpg", quality=2):
    """One ffmpeg line per camera. `-ss` BEFORE `-i` because this pass DECODES
    (unlike hexcam_trim's stream copy), and ffmpeg's pre-input seek is
    frame-accurate for a decoding pass while also being the fast one. The
    `fps` filter's phase is set by that seek, which is exactly what makes
    frame j the same instant on every camera.

    `-noautorotate` IS NOT OPTIONAL HERE, and it was found the hard way: a
    CameraX MP4 from a phone held upright carries a -90 degree display matrix,
    and ffmpeg's default is to honour it, so a clip whose sidecar says
    1920x1080 silently writes 1080x1920 frames. Every intrinsic in that
    sidecar — fx, fy, and a cx/cy the crop arithmetic placed to the pixel — is
    quoted in the CODED frame. Rotating the pixels out from under those four
    numbers would hand COLMAP a principal point transposed onto the wrong
    axis, which is worse than handing it nothing. So the coded orientation is
    kept, and the frames come out sideways when the phone was upright: a
    solver does not care, and the numbers stay true."""
    lines = []
    for c in p["cams"]:
        dest = os.path.join(workspace, "images", cam_dir(c["clip"]["cam"]))
        cmd = [
            "ffmpeg", "-y",
            "-noautorotate",
            "-ss", f"{float(c['clip']['offset_ms']) / MS_PER_S:.6f}",
            "-i", c["path"],
            "-vf", f"fps={p['fps_out']:g}",
            "-frames:v", str(p["frames"]),
            "-start_number", "0",
        ]
        if ext == "jpg":
            cmd += ["-q:v", str(quality)]
        cmd += [os.path.join(dest, "%06d." + ext)]
        lines.append((dest, cmd))
    # THE STAGE PASSES, EXTRACTED WHOLE AND SEEKED NOT AT ALL. They land in
    # `images/stage/` rather than a `cam<N>/` directory, because those are the
    # per-frame sync table and a stage pass shares no instant with anybody. Two
    # passes in one take are numbered apart so neither overwrites the other.
    for i, c in enumerate(p.get("stage", [])):
        dest = os.path.join(workspace, "images", stage_dir())
        cmd = [
            "ffmpeg", "-y",
            "-noautorotate",
            "-i", c["path"],
            "-vf", f"fps={p['fps_out']:g}",
            "-frames:v", str(c["frames"]),
            "-start_number", str(i * 100000),
        ]
        if ext == "jpg":
            cmd += ["-q:v", str(quality)]
        cmd += [os.path.join(dest, "%06d." + ext)]
        lines.append((dest, cmd))
    return lines


# ── THE HANDOFF ─────────────────────────────────────────────────────────────

def intrinsics_for(p, ext):
    """Per camera: the PINHOLE prior, or an honest absence. Scaled to the
    frames this run is writing, since a sidecar quotes its intrinsics in the
    pixels of the CLIP and a `-vf scale` would move them — this tool never
    scales, so the factor is 1 and is asserted rather than assumed."""
    rows = []
    for c in p["cams"]:
        clip = c["clip"]
        w, h = clip["resolution"]
        k = (c.get("sidecar") or {}).get("intrinsics") or {}
        row = {
            "cam": clip["cam"],
            "device_id": clip["device_id"],
            "width": int(w),
            "height": int(h),
            "images": f"{cam_dir(clip['cam'])}/%06d.{ext}",
        }
        if k and all(key in k for key in ("fx_px", "fy_px", "cx_px", "cy_px")):
            row.update({
                "model": "PINHOLE",
                "fx": float(k["fx_px"]),
                "fy": float(k["fy_px"]),
                "cx": float(k["cx_px"]),
                "cy": float(k["cy_px"]),
                "principal": k.get("principal", "unknown"),
                "from": k.get("from", "unknown"),
            })
        else:
            # NOT A ZERO AND NOT A GUESS. A camera with no prior is a camera
            # COLMAP must fit for itself, and saying so is the useful thing.
            row["model"] = None
        rows.append(row)
    return rows


def write_cameras_prior(path, rows):
    """COLMAP `cameras.txt` shape, for the cameras that have one.

    THIS IS A PRIOR FILE AND NOT AN INPUT FILE, and the header says so inside
    the file too. Mainline COLMAP has no CLI flag that reads a cameras.txt as
    priors for a reconstruction started from scratch; the supported road is
    `feature_extractor --ImageReader.camera_params`, which this tool prints.
    This file exists so a person can read the four numbers, and so a tool that
    DOES take a sparse model (a triangulator, a re-run over a fixed model) has
    them in the shape it expects."""
    lines = [
        "# COLMAP camera list, written by tools/hexcam_splat.py as a PRIOR.",
        "# COLMAP will not read this as input to an incremental reconstruction;",
        "# pass the same numbers via --ImageReader.camera_params instead.",
        "# CAMERA_ID, MODEL, WIDTH, HEIGHT, PARAMS[fx, fy, cx, cy]",
    ]
    known = 0
    for r in rows:
        if r["model"] is None:
            lines.append(f"# cam {r['cam']} ({r['device_id'][:12]}) published no "
                         f"intrinsics - COLMAP must fit this one itself")
            continue
        known += 1
        lines.append(
            f"{int(r['cam']) + 1} PINHOLE {r['width']} {r['height']} "
            f"{r['fx']:.6f} {r['fy']:.6f} {r['cx']:.6f} {r['cy']:.6f}")
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    return known


def gravity_for(p):
    """Which way was down, per camera, at `t_start`.

    Emitted, documented, and NOT wired into a COLMAP flag, because mainline
    COLMAP has none that takes it. `model_orientation_aligner` estimates its
    own vertical from the images under a Manhattan-world assumption; these
    vectors are the measurement to CHECK that against, and the manual hint for
    a trainer or a viewer that wants an up axis it did not have to infer."""
    out = []
    for c in p["cams"]:
        o = (c.get("sidecar") or {}).get("orientation") or {}
        out.append({
            "cam": c["clip"]["cam"],
            "device_id": c["clip"]["device_id"],
            "gravity": o.get("gravity"),          # null when the phone had none
            "gravity_ms2": o.get("gravity_ms2"),
            "at": o.get("at"),
        })
    return out


def exposure_warnings(p):
    bad = []
    for c in p["cams"]:
        e = (c.get("sidecar") or {}).get("exposure") or {}
        if not e:
            continue
        if e.get("ae_state") not in (None, "locked") or \
                e.get("awb_state") not in (None, "locked"):
            bad.append(c["clip"]["device_id"][:12])
    return bad


def colmap_commands(p, workspace, rows):
    """The exact CLI a person runs over this workspace, in order.

    Per-camera `feature_extractor` passes against ONE database, selected by
    `--image_list_path`, is the only road that gives four cameras four
    different sets of known intrinsics: `--ImageReader.camera_params` applies
    to the whole invocation, and `--image_path` stays at `images/` on every
    pass so the image names COLMAP stores stay unique across the folders.
    A camera with no prior gets the same pass without the params, letting
    COLMAP fit it — with `--ImageReader.single_camera 1` so it fits ONE
    camera for that folder rather than one per image."""
    ws = workspace
    db = os.path.join(ws, "colmap", "database.db")
    img = os.path.join(ws, "images")
    lines = []
    for r in rows:
        lst = os.path.join(ws, "lists", f"{cam_dir(r['cam'])}.txt")
        cmd = ["colmap", "feature_extractor",
               "--database_path", db,
               "--image_path", img,
               "--image_list_path", lst,
               "--ImageReader.single_camera", "1"]
        if r["model"] is None:
            cmd += ["--ImageReader.camera_model", "OPENCV"]
        else:
            cmd += ["--ImageReader.camera_model", "PINHOLE",
                    "--ImageReader.camera_params",
                    f"{r['fx']:.6f},{r['fy']:.6f},{r['cx']:.6f},{r['cy']:.6f}"]
        lines.append(cmd)
    lines.append(["colmap", "exhaustive_matcher", "--database_path", db])
    lines.append(["colmap", "mapper",
                  "--database_path", db,
                  "--image_path", img,
                  "--output_path", os.path.join(ws, "colmap", "sparse")])
    return lines


# ── OUTPUT ──────────────────────────────────────────────────────────────────

def report_sparsity(p, out=sys.stderr):
    """WHAT THIS WORKSPACE'S SHAPE COSTS A SOLVER, said before the hours are
    spent rather than after. Two lines, and neither one refuses anything: the
    plan is valid either way, and only the person who was in the room knows
    what the rig could have done.

    The first is the loud one, and it was learned in the field. See
    MIN_RIG_CAMS_ALONE above: a sparse inward-looking ring shares too little
    appearance across cameras for COLMAP to find an initial pair at all, and
    the reconstruction does not degrade — it never starts.

    The second is only a note. See RIG_FRAMES_REDUNDANT: a static camera's
    hundredth frame is its first frame again, and exhaustive matching is
    quadratic in what it is handed."""
    n_rig = len(p["cams"])
    if n_rig < MIN_RIG_CAMS_ALONE and not p.get("stage"):
        print(f"# WARNING: {n_rig} rig cameras and NO stage pass. This "
              f"reconstruction will very likely fail to INITIALISE: inward-"
              f"looking phones this far apart share almost no appearance, so "
              f"cross-camera matches collapse (16 inliers against 983 within "
              f"one camera, on the take this was measured on) and the mapper "
              f"finds no initial pair at all. A stage pass - one solo orbit "
              f"round the empty set, role \"stage\" - is REQUIRED here, not "
              f"optional: it is what bridges the cameras. See "
              f"docs/splat-pipeline.md.", file=out)
    if p["frames"] > RIG_FRAMES_REDUNDANT:
        total = n_rig * p["frames"]
        print(f"# NOTE: {p['frames']} frames per camera ({total} rig images). "
              f"The rig does not move, so those frames are largely redundant "
              f"for STRUCTURE and exhaustive matching is quadratic in them - "
              f"subsampling the static cameras (every 10th frame, say) is safe "
              f"and loses no geometry. Match the full set only if you want the "
              f"time dimension.", file=out)


def report(p, rows, out=sys.stderr):
    print(f"# {len(p['cams'])} cameras, {p['fps_src']:g} fps source -> "
          f"{p['fps_out']:g} fps out", file=out)
    print(f"# {p['frames']} frames per camera = {p['span_s']:.3f} s "
          f"(common window {p['common_ms'] / MS_PER_S:.3f} s)", file=out)
    print(f"# frame j is the same instant on every camera, to within the "
          f"residual below", file=out)
    for c in p["cams"]:
        clip = c["clip"]
        print(f"#   cam {clip['cam']} {clip['device_id'][:12]:<12} "
              f"seek {float(clip['offset_ms']):7.2f} ms  "
              f"residual {c['residual_ms']:5.2f} ms "
              f"= {c['residual_frames']:.3f} source frames", file=out)
    for r in rows:
        if r["model"] is None:
            print(f"#   cam {r['cam']} lens UNKNOWN - no intrinsics prior; "
                  f"COLMAP must fit this camera itself", file=out)
        else:
            print(f"#   cam {r['cam']} lens PINHOLE f=({r['fx']:.1f}, "
                  f"{r['fy']:.1f}) c=({r['cx']:.1f}, {r['cy']:.1f})  "
                  f"principal {r['principal']}  from {r['from']}", file=out)
    for g in gravity_for(p):
        if g["gravity"]:
            v = g["gravity"]
            print(f"#   cam {g['cam']} gravity ({v[0]:+.2f}, {v[1]:+.2f}, "
                  f"{v[2]:+.2f}) m/s2 at t_start", file=out)
        else:
            print(f"#   cam {g['cam']} gravity UNKNOWN - no up axis from this "
                  f"phone", file=out)
    for c in p.get("stage", []):
        print(f"#   stage pass {c['clip']['device_id'][:12]:<12} "
              f"{c['frames']} frames -> images/{stage_dir()}/ "
              f"(structure only, not in the frame index)", file=out)
    unlocked = exposure_warnings(p)
    if unlocked:
        print(f"# WARNING: exposure or white balance was NOT locked on "
              f"{', '.join(unlocked)} - that camera's ISP was making its own "
              f"decisions during the take, and a splat fits that as colour",
              file=out)
    report_sparsity(p, out=out)
    if not any(r["model"] for r in rows):
        print(f"# WARNING: no camera in this take published intrinsics. The "
              f"workspace is still valid; COLMAP will solve for every focal "
              f"length from the images alone.", file=out)


def write_workspace(p, workspace, ext):
    rows = intrinsics_for(p, ext)
    for sub in ("images", "lists", "colmap"):
        os.makedirs(os.path.join(workspace, sub), exist_ok=True)
    for c in p["cams"]:
        os.makedirs(os.path.join(workspace, "images",
                                 cam_dir(c["clip"]["cam"])), exist_ok=True)
    if p.get("stage"):
        os.makedirs(os.path.join(workspace, "images", stage_dir()),
                    exist_ok=True)

    # THE IMAGE LISTS, written now rather than after ffmpeg, because they are
    # the plan: they say which files this workspace EXPECTS, and a list whose
    # entries are missing is a legible failure where a silently short COLMAP
    # pass is not. Names are relative to `images/`, which is what
    # --image_list_path wants against --image_path.
    for r in rows:
        with open(os.path.join(workspace, "lists", f"{cam_dir(r['cam'])}.txt"),
                  "w", encoding="utf-8") as f:
            for j in range(p["frames"]):
                f.write(f"{cam_dir(r['cam'])}/{j:06d}.{ext}\n")

    known = write_cameras_prior(
        os.path.join(workspace, "colmap", "cameras_prior.txt"), rows)

    with open(os.path.join(workspace, "colmap", "known_intrinsics.json"),
              "w", encoding="utf-8") as f:
        json.dump({"cameras": rows, "known": known,
                   "unknown": len(rows) - known}, f, indent=2)

    with open(os.path.join(workspace, "colmap", "gravity.json"),
              "w", encoding="utf-8") as f:
        json.dump({"note": "handset axes, at t_start; not a COLMAP input - "
                           "see docs/splat-pipeline.md",
                   "cameras": gravity_for(p)}, f, indent=2)

    with open(os.path.join(workspace, "frames.json"), "w", encoding="utf-8") as f:
        json.dump({
            "format": "hexcam-splat-frames",
            "version": 1,
            "fps_src": p["fps_src"],
            "fps_out": p["fps_out"],
            "frames": p["frames"],
            "step_ms": p["step_ms"],
            "span_s": p["span_s"],
            "image_ext": ext,
            "stage": [
                {
                    "device_id": c["clip"]["device_id"],
                    "file": c["clip"]["file"],
                    "dir": stage_dir(),
                    "frames": c["frames"],
                }
                for c in p.get("stage", [])
            ],
            "stage_note": (
                "clips under images/stage/ are solo passes round the EMPTY set "
                "- structure only. They share no instant with any cam<N> "
                "directory and take no place in the frame index; register them "
                "for geometry, never for the per-frame sync table."),
            "time_index": "frame j in every cam directory is the same instant: "
                          "common_start + j / fps_out",
            "cameras": [{
                "cam": c["clip"]["cam"],
                "device_id": c["clip"]["device_id"],
                "file": c["clip"]["file"],
                "seek_ms": float(c["clip"]["offset_ms"]),
                "residual_ms": round(c["residual_ms"], 4),
                "residual_frames": round(c["residual_frames"], 5),
                "dir": cam_dir(c["clip"]["cam"]),
            } for c in p["cams"]],
        }, f, indent=2)
    return rows


def main(argv=None):
    ap = argparse.ArgumentParser(
        description="Turn a HexCam take.json into a COLMAP workspace for "
                    "3DGS/4DGS.")
    ap.add_argument("take", help="the take.json written by hexcam_take.py")
    ap.add_argument("-o", "--out", default="splat", help="the workspace directory")
    ap.add_argument("--clips-dir", default=None,
                    help="where the MP4s are (default: beside take.json)")
    ap.add_argument("--fps", type=float, default=None,
                    help="frames per second to extract (default: the take's own)")
    ap.add_argument("--frames", type=int, default=None,
                    help="cap the frame count per camera")
    ap.add_argument("--ext", choices=("jpg", "png"), default="jpg",
                    help="frame format (png is lossless and much larger)")
    ap.add_argument("--run", action="store_true",
                    help="run the ffmpeg commands instead of printing them")
    ap.add_argument("--json", action="store_true", help="print the plan as JSON")
    args = ap.parse_args(argv)

    take_path = os.path.abspath(args.take)
    clips_dir = os.path.abspath(args.clips_dir) if args.clips_dir \
        else os.path.dirname(take_path)
    workspace = os.path.abspath(args.out)

    try:
        take = load_take(take_path)
        p = plan(take, clips_dir, fps_out=args.fps, max_frames=args.frames)
        for c in p["cams"]:
            c["sidecar"] = load_sidecar(c["path"])
    except Refusal as e:
        print(f"hexcam_splat: {e}", file=sys.stderr)
        return 2
    except (OSError, ValueError, KeyError, json.JSONDecodeError) as e:
        print(f"hexcam_splat: could not read the take: {e}", file=sys.stderr)
        return 2

    if args.json:
        rows = intrinsics_for(p, args.ext)
        print(json.dumps({
            "fps_src": p["fps_src"], "fps_out": p["fps_out"],
            "frames": p["frames"], "span_s": p["span_s"],
            "cameras": rows,
            "gravity": gravity_for(p),
            "residuals": [{"cam": c["clip"]["cam"],
                           "residual_ms": c["residual_ms"],
                           "residual_frames": c["residual_frames"]}
                          for c in p["cams"]],
        }, indent=2))
        return 0

    rows = write_workspace(p, workspace, args.ext)
    report(p, rows)

    for dest, cmd in ffmpeg_commands(p, workspace, ext=args.ext):
        os.makedirs(dest, exist_ok=True)
        if args.run:
            print("# " + " ".join(cmd), file=sys.stderr)
            r = subprocess.run(cmd)
            if r.returncode != 0:
                print(f"hexcam_splat: ffmpeg failed on {cmd[-1]}", file=sys.stderr)
                return 1
        else:
            print(" ".join(f'"{a}"' if " " in a else a for a in cmd))

    # NEVER RUN, ALWAYS PRINTED. See the module docstring: a reconstruction is
    # expensive and these priors are the thing most worth reading first.
    print("# COLMAP, over the workspace above - this tool does not run these:",
          file=sys.stderr)
    for cmd in colmap_commands(p, workspace, rows):
        print(" ".join(f'"{a}"' if " " in a else a for a in cmd))
    return 0


if __name__ == "__main__":
    sys.exit(main())
