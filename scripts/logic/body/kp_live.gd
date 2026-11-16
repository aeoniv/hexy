extends RefCounted
## KP LIVE — the skeleton the camera is drawing RIGHT NOW, written into the take
## in the same binary the offline pass writes, so a trainer cannot tell which
## lane a label came from except by reading `lane`.
##
## `tools/kp_pass.py` walks a finished mp4 with PoseLandmarker heavy and gets
## frame times that are exact by construction — clip start on the shared clock,
## plus k/fps. This file has no such luxury and does not pretend to: it is fed
## whatever the live HolisticLandmarker hands `pose_sense.pose_seen`, one frame
## at a time, each stamped with `System.nanoTime()` at the SHUTTER. That stamp is
## the whole reason this file is allowed to exist.
##
## THE LAW: **no clock, no
## frame.** A `pose_seen` with `at_ns == 0` is a body the plugin never placed in
## time. It is counted as `unstamped` in the sidecar and it is NOT written — not
## at the arrival instant, not at the previous frame's instant, not interpolated.
## A landmark at approximately the wrong millisecond is worse than a missing one:
## paired against anything else on the shared clock it says a body was where it
## was not, and it does so silently, weeks later, in a file nobody can debug.
##
## TWO FILES, ONE PASS — the same house law kp_pass states at length. One
## landmark space per file, because the sidecar's `space` is singular and
## authoritative and a reader must never have to ask which of two arrays it is
## holding:
##
##     <take_id>_kp-world-<device_id>.kp    metres, hip origin
##     <take_id>_kp-norm-<device_id>.kp     [0, 1] fractions of the frame
##
## Both come off the SAME `pose_seen`, so the two files are frame-for-frame the
## same pass — and when the frame carried no normalized reading, the norm file
## still gets its record, with `present = 0` and 132 NaN. The frame HAPPENED; the
## norm file saying so with a hole is honest, and dropping the record would make
## the two files disagree about how many frames the take had.
##
##       pose_seen(at_ns, world, norm)
##              │
##          [feed] ── at_ns == 0 ──▶ unstamped, on the floor
##              │
##       host_ns_to_shared_ns  (the injected seam, cam_session's own arithmetic)
##              │
##          [stop] ── trim to [t_start, t_stop] ──▶ two .kp + two .json
##
## Absent bodies are not a thing here, and that is a lane difference rather than
## an omission: the offline pass walks every decoded frame and must say "nobody"
## for the ones with no body in them, while the live lane is only ever told about
## frames that HAD one. A gap in a live `.kp` is a gap in the detections, and the
## timestamps say where it was.

## The container, byte for byte `tools/kp_pass.py`'s. Little-endian throughout.
##
##     "HXKP"  u16 version=1  u16 reserved=0
##     u64 first_ns   u64 last_ns   u32 frames
##     then, per frame, a FIXED 537-byte record:
##         u64 t_shared_ns   u8 present   33 x [x, y, z, vis] f32
const FILE_MAGIC := "HXKP"
const FILE_VERSION := 1
const HEADER_SIZE := 28
const RECORD_SIZE := 537

const LANDMARKS := 33
const STRIDE := 4
const FLOATS := LANDMARKS * STRIDE

const SIDECAR_ROLE := "kp"
const SIDECAR_V := 1
const LANE := "live"

## What the live lane is, when nothing better says so. `pose_sense` exposes no
## version string today; if it ever does, [arm] takes it and this is the floor.
const MODEL_FALLBACK := "0.10.14"

## MediaPipe's 33 -> COCO-17, in COCO order. Copied from kp_pass rather than
## imported because a `.kp` written by this phone must carry the map even when
## the Python tool is nowhere near it — and the smoke test asserts the two lists
## are the same list.
const COCO17 := [0, 2, 5, 7, 8, 11, 12, 13, 14, 15, 16, 23, 24, 25, 26, 27, 28]

const SPACE_WORLD := "mediapipe-world"
const SPACE_NORM := "normalized"

## Arm, stop, and what the take turned out to be. One line each, like the radio
## witness's — a take that wrote nothing must say which silence it was.
signal noted(line: String)
## One space's two files landed.
signal wrote(kp_path: String, sidecar_path: String)

## THE SHARED CLOCK, ASKED FOR AND NEVER COMPUTED — in nanoseconds, because
## that is what
## `pose_seen` speaks. An unset callable means every frame is `unstamped`, which
## is the honest reading of "this phone does not know what time the rig thinks
## it is".
var host_ns_to_shared_ns: Callable = Callable()

## The model string the sidecars carry. Set at [arm] when the caller knows one.
var model: String = "holistic-live-" + MODEL_FALLBACK

var _recording := false
var _sid := ""
var _gen := 0
var _t_start_ns := 0
var _t_stop_ns := 0
var _take_dir := ""
var _take_id := ""
var _device_id := ""
var _lens := ""
var _source := ""

## [{t_ns, world: PackedFloat32Array, norm: PackedFloat32Array}] — norm may be
## empty, which is the hole the norm file writes as NaN.
var _kept: Array = []
var _fed := 0
var _unstamped := 0


# ── the take ─────────────────────────────────────────────────────────────────

## THE SHUTTER OPENED. Every stamped `pose_seen` from here to [stop] whose
## shared-clock instant lands inside the window is kept.
##
## `lens` is which way the camera is pointing ("front" on a calibration take,
## where the point is that the person can SEE the skeleton). It rides the arm
## line and nothing else: the sidecar's field list is kp_pass's field list, and a
## `.kp` that grew an extra opinion would be a second place the take is
## described.
func arm(sid: String, gen: int, t_start_shared_ns: int, take_dir: String,
		take_id: String, device_id: String, lens: String = "",
		model_ver: String = "") -> bool:
	if _recording:
		return false
	_recording = true
	_sid = sid
	_gen = gen
	_t_start_ns = t_start_shared_ns
	_t_stop_ns = 0
	_take_dir = take_dir
	_take_id = take_id
	_device_id = device_id
	_lens = lens
	_source = ""
	_kept = []
	_fed = 0
	_unstamped = 0
	if model_ver != "":
		model = "holistic-live-" + model_ver
	noted.emit("arm: live labels for %s, %s lens, clock %s"
		% [take_id, lens if lens != "" else "unstated",
			"ready" if host_ns_to_shared_ns.is_valid() else "NOT ready"])
	return true


## ONE FRAME, AS `pose_sense.pose_seen` SENDS IT. `at_ns` is the SHUTTER's
## instant on `System.nanoTime` — the same base `chirp_sense.now_nanos` reads —
## and 0 means the plugin never stamped it.
##
## Note the argument order: `pose_seen(at_ns, landmarks, norm)` hands WORLD
## first, so this is connected directly with no adapter and the order here is
## that signal's order, not this file's preference.
func feed(at_ns: int, world: PackedFloat32Array,
		norm: PackedFloat32Array = PackedFloat32Array()) -> bool:
	if not _recording:
		return false
	if world.size() != FLOATS:
		return false
	if norm.size() != 0 and norm.size() != FLOATS:
		return false
	_fed += 1
	if at_ns <= 0:
		# THE LAW, IN ONE BRANCH. No clock, no frame.
		_unstamped += 1
		return false
	var shared_ns := _shared_ns_of(at_ns)
	if shared_ns == 0:
		_unstamped += 1
		return false
	if shared_ns < _t_start_ns:
		# Before the shutter. The same trim the clips get.
		return false
	if _t_stop_ns > 0 and shared_ns > _t_stop_ns:
		return false
	_kept.append({
		"t_ns": shared_ns,
		"world": world.duplicate(),
		"norm": norm.duplicate(),
	})
	return true


## The shutter's instant, onto the rig's clock. 0 is "cannot say", and every
## caller reads it as `unstamped`, which is the only honest reading of 0.
func _shared_ns_of(at_ns: int) -> int:
	if not host_ns_to_shared_ns.is_valid():
		return 0
	var out: Variant = host_ns_to_shared_ns.call(at_ns)
	if not (out is int or out is float):
		return 0
	return int(out)


## THE SHUTTER CLOSED. Trims the tail the same way the clips are trimmed, then
## writes the two files. Returns the pairs that landed.
func stop(t_stop_shared_ns: int) -> Array:
	if not _recording:
		return []
	_recording = false
	_t_stop_ns = t_stop_shared_ns
	var live: Array = []
	for rec: Dictionary in _kept:
		var t: int = int(rec["t_ns"])
		if t >= _t_start_ns and (t_stop_shared_ns <= 0 or t <= t_stop_shared_ns):
			live.append(rec)
	_kept = live
	if _source == "":
		_source = _find_source()
	# THE WHOLE ARITHMETIC OF THE TAKE IN ONE LINE, and it is said even when
	# nothing was written — a take with 400 fed frames and 400 unstamped ones is
	# a plugin that lost its clock, and that is not the same silence as a camera
	# that saw nobody.
	noted.emit("live labels: %d fed, %d kept, %d unstamped, source %s"
		% [_fed, live.size(), _unstamped,
			_source if _source != "" else "unknown"])
	if _source == "":
		noted.emit("no clip named %s beside the labels; source left empty rather "
			% ("%s_%s.mp4" % [_sid, _device_id])
			+ "than guessed")
	if live.is_empty():
		return []
	var out: Array = []
	for space: String in [SPACE_NORM, SPACE_WORLD]:
		var pair := _write(space, live)
		if not pair.is_empty():
			out.append(pair)
	return out


## The clip these labels came off, learned from the directory the take is
## already in. Empty when there is no such
## clip, and empty is written as empty — a source field that guessed would name a
## file a reader would then fail to open.
func _find_source() -> String:
	if _take_dir == "" or _sid == "" or _device_id == "":
		return ""
	var want := "%s_%s.mp4" % [_sid, _device_id]
	var d := DirAccess.open(_take_dir)
	if d == null:
		return ""
	for name: String in d.get_files():
		if name == want:
			return name
	return ""


func recording() -> bool:
	return _recording


func fed() -> int:
	return _fed


func unstamped() -> int:
	return _unstamped


func kept() -> int:
	return _kept.size()


func stem(space: String) -> String:
	var short := "norm" if space == SPACE_NORM else "world"
	return "%s_kp-%s-%s" % [_take_id, short, _device_id]


# ── the files ────────────────────────────────────────────────────────────────

func _write(space: String, live: Array) -> Dictionary:
	var st := stem(space)
	var kp_path := _take_dir.path_join(st + ".kp")
	var side_path := _take_dir.path_join(st + ".json")
	var present := _write_kp(kp_path, space, live)
	if present < 0:
		noted.emit("could not write %s" % (st + ".kp"))
		return {}
	var side := sidecar(space, live, present, st + ".kp")
	var f := FileAccess.open(side_path, FileAccess.WRITE)
	if f == null:
		noted.emit("could not write %s" % (st + ".json"))
		return {}
	f.store_string(JSON.stringify(side, "  "))
	f.close()
	noted.emit("%s: %d frames, %d present, %d unstamped"
		% [st + ".kp", live.size(), present, _unstamped])
	wrote.emit(kp_path, side_path)
	return {"kp": kp_path, "json": side_path, "space": space}


## The binary, and it is kp_pass's `write_kp` in GDScript. Returns how many
## records were `present`, or -1 if the file could not be opened.
##
## WHEN `present` IS 0 THE 132 FLOATS ARE NaN, NEVER ZERO. A zero would read as a
## landmark at the origin — a nose exactly at the hip — and a trainer would learn
## it. NaN is loud: it poisons any arithmetic that forgets to check, which is
## precisely the failure mode worth having.
func _write_kp(path: String, space: String, live: Array) -> int:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return -1
	f.big_endian = false
	f.store_buffer(FILE_MAGIC.to_ascii_buffer())
	f.store_16(FILE_VERSION)
	f.store_16(0)
	f.store_64(int((live[0] as Dictionary)["t_ns"]))
	f.store_64(int((live[live.size() - 1] as Dictionary)["t_ns"]))
	f.store_32(live.size())
	var present := 0
	for rec: Dictionary in live:
		var vals: PackedFloat32Array = rec["world" if space == SPACE_WORLD else "norm"]
		f.store_64(int(rec["t_ns"]))
		if vals.size() == FLOATS:
			present += 1
			f.store_8(1)
			for v: float in vals:
				f.store_float(v)
		else:
			f.store_8(0)
			for _i in FLOATS:
				f.store_float(NAN)
	f.close()
	return present


## THE SIDECAR — kp_pass's fields, in kp_pass's names, plus exactly one word it
## has no use for: `unstamped`. The offline pass cannot have unstamped frames
## (its times are arithmetic) and the live lane cannot avoid them, so the count
## belongs to this lane alone. Everything else is the same file description, so a
## reader written against a video-lane sidecar reads a live one unchanged.
func sidecar(space: String, live: Array, present: int, file_name: String) -> Dictionary:
	var first := int((live[0] as Dictionary)["t_ns"])
	var last := int((live[live.size() - 1] as Dictionary)["t_ns"])
	return {
		"role": SIDECAR_ROLE,
		"v": SIDECAR_V,
		"take_id": _take_id,
		"sid": _sid,
		"gen": _gen,
		"device_id": _device_id,
		"source": _source,
		"lane": LANE,
		"model": model,
		"space": space,
		"coco17": COCO17.duplicate(),
		"frames": live.size(),
		"present": present,
		"unstamped": _unstamped,
		"first_ns": first,
		"last_ns": last,
		"file": file_name,
	}
