# HexCam takes on the PC

The Share shot button (tap = photo, press and hold = video) leaves, on every phone of the
shot, one folder per moment: `user://moments/<instant>/`. Each folder holds that phone's
clip and the other phones' clips (they come over the CamHaul road):

    <phone>.mp4   the clip (1080p30)
    <phone>.jpg   the photo (the frame nearest the shared instant)
    <phone>.json  the sidecar (v3, the shape cam_haul.gd sidecar() writes):
                  take_id "take_<instant>", t_start_shared_ts = instant in ns,
                  first_frame_shared_ts = first frame in ns (room clock), fps,
                  duration_ms, device_id, plus start_ms / stop_ms / phone / kind

## 1. Pull the takes over USB

The folder is app-private, so it needs `run-as` (debug build):

    adb exec-out run-as app.ix64.hexy.port tar c files/moments > moments.tar
    tar xf moments.tar

Each moment is now `files/moments/<instant>/`.

## 2. The commands

    python tools/hexcam_take.py files/moments/<instant> --out take.json
    python tools/hexcam_trim.py files/moments/<instant>/*.mp4 -o aligned
    python tools/hexcam_splat.py take.json -o splat/
    python tools/kp_pass.py files/moments/<instant> --model pose_landmarker_heavy.task

`hexcam_take.py` checks the clips belong to one take and writes `take.json`.
`hexcam_trim.py` plans the trims that line every clip up on its first frame.
`hexcam_splat.py` plans the frames for a splat solve. `kp_pass.py` runs the pose
pass. Run each with `--help` for its options. The four are copied verbatim from
ix64-hexy/tools.

Export to Movies/Hexy (MediaStore) stays out of the shot path: the plugin's export
is a stub, so the takes are reached only by the pull above.
