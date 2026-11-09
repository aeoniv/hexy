class_name CamHaul
extends RefCounted
## GETTING THE CLIPS OFF THE PHONES — HexCam's last mile, and the one part of
## the feature that deliberately does NOT use the mesh.
##
## The law this repo has kept since the first fabric commit is that the fabric
## carries EVENTS, never video. A 60-second 1080p30 clip is forty megabytes; a
## Nearby cluster that tried to carry four of them would spend twenty minutes
## and both radios doing it, would starve the chirp of the air it needs, and
## would be doing it over a transport designed for kilobyte datagrams. So the
## clips go OUT OF BAND, and this file is the plan for that.
##
## ── TWO ROADS, AND THE SECOND ONE NEEDS NO INTERNET ──────────────────────────
##
## PUSH is the ordinary one: `cam_arm` carried an opaque URL, every phone POSTs
## its own MP4 and its own sidecar to it, and nobody coordinates. The URL is
## opaque on purpose — this file, the FSM above it and the panel beside it never
## parse it, never split a query string off it and never log more of it than its
## host. It is a capability somebody pasted in, and the honest way to hold one
## is not to look at it.
##
## PULL is the field one, and it is the road a shoot in a basement actually
## takes: the phone that pressed ARM opens a tiny HTTP server on the LAN and
## fetches `/take/<sid>/<peer>.mp4` from every other phone. It needs no account,
## no credentials, no upstream bandwidth and no trust in anybody's cloud. It is
## chosen simply by the arm carrying an empty URL.
##
## NOTHING CONFIDENTIAL IS STORED IN THIS FILE, in the FSM, or on the wire.
## Not a key, not a bucket name. If a deployment needs authorisation, it lives
## inside the opaque URL the person pasted, and it crosses the mesh exactly once
## inside the arm that every phone in the rig was going to receive anyway.
##
## ── THE SIDECAR IS THE PRODUCT ───────────────────────────────────────────────
##
## An MP4 alone is worthless to a 4D solver: it says how long it is, not WHEN it
## is. The sidecar is the whole of HexCam's contribution — a first-frame
## timestamp on the rig's shared clock, plus the offset and the drift it was
## derived from so the number is auditable rather than merely asserted — and,
## since v3, what LENS saw it, what the exposure was actually doing at the time
## and which way was down. It is why the trim tool downstream needs no guessing,
## and why a splat solver downstream of THAT needs one guess fewer.
##
## PURE, the way everything in scripts/net is: this file builds dictionaries and
## strings and counts progress. `scripts/voice/cam_deck.gd` is the half that
## touches the sockets and the disk.

## One sentence per user-visible operation: the clips went, or they did not.
signal said(line: String)
## Everything that is working rather than news — one file done of four.
signal noted(line: String)
## SEND THIS FILE THERE. The only road out of this file to a network.
## `url` is the full destination; `path` is a local file the seam will read.
signal wants_post(path: String, url: String, headers: PackedStringArray)
## FETCH THAT FILE FROM THERE. The pull road's half.
signal wants_fetch(url: String, into_path: String)
## How far along the haul is, 0.0 to 1.0, for a bar on a panel.
signal progress(done: int, total: int, fraction: float)
## Everything arrived, or everything that is going to.
signal haul_done(sent: int, failed: int)

## The route a rig takes. Chosen by whether the arm carried a URL, and by
## nothing else — there is no fallback ladder and no probing, because a haul
## that quietly changed roads mid-shoot would be a haul nobody could debug.
const ROAD_PUSH := "push"
const ROAD_PULL := "pull"

## The LAN server's port. Fixed rather than negotiated: the rig already agrees
## about everything else through the mesh, and a port in the arm would be one
## more field to get wrong for a number that is the same on every phone.
const PORT := 47_631

## How many times one file is retried before it is called failed. A shoot is a
## place with bad WiFi and a person who has already put the phones down.
const RETRIES := 3

## Sidecar version. Bumped when a field is added; the trim tool refuses a
## version it does not know rather than guessing at a missing key.
## v2 added `t_start_shared_ts`: the rig's arm instant, the anchor the first
## frame is expressed against. A v1 sidecar is REFUSED by the trim tool rather
## than read with that key defaulted, and it should be — every v1 sidecar this
## codebase ever wrote carried a raw local boot-clock timestamp under a name that
## claimed it was shared, and defaulting the anchor to zero would let the tool
## line up two clips that are five days apart.
##
## v3 ADDS THREE THINGS A SOLVER ASKS FOR AND NOTHING TAKES AWAY: `intrinsics`,
## `exposure` and `orientation`. All three are OPTIONAL BY CONSTRUCTION — an
## empty dictionary is what a phone that could not measure them writes — so a v2
## reader loses nothing and a v3 reader gains what the handset actually knew.
##
## THAT IS WHY v2 IS STILL READ AND v1 IS STILL REFUSED, and the two are not the
## same kind of old. A v1 sidecar's `first_frame_shared_ts` was a LIE: a raw boot
## clock wearing the name of a shared one, unrecoverable. A v2 sidecar is
## entirely TRUE and merely says less. Refusing it would throw away every take
## this app has ever successfully recorded in order to enforce a version number,
## which is the tool serving its own bookkeeping instead of the shoot.
const SIDECAR_V := 3

## The ring's own arithmetic, so this file validates a rig block rather than
## trusting one. Pure statics; nothing here reaches a sensor.
const RigPlanScript = preload("res://scripts/logic/mesh/rig_plan.gd")
## The frozen clock table's own shape and version, so this file validates a
## manifest rather than trusting one — exactly as it does a rig block.
const SyncManifestScript = preload("res://scripts/logic/mesh/sync_manifest.gd")

var _road := ROAD_PUSH
var _sid := ""
var _base := ""
var _queue: Array[Dictionary] = []
var _sent := 0
var _failed := 0
var _tries: Dictionary = {}
## path -> the ORIGINAL queue entry, kept for the life of the haul and never
## consumed. See `on_result`: rebuilding an entry from its path loses the device
## it belongs to, and a retried upload under the wrong name is worse than none.
var _entries: Dictionary = {}
## Files handed to the seam and not yet answered for. A queue that has emptied
## is not a haul that has finished — with a real asynchronous POST the last file
## is still on the wire — so this is what `_pump_once` waits on.
var _inflight: Dictionary = {}
## The re-entrancy guard and its trampoline. See [_pump].
var _pumping := false
var _again := false
## A haul says it is over exactly once, however many times the queue empties.
var _finished := false
var _last_line := ""
var _last_note := ""


## THE SIDECAR, and it is the whole product. A dozen fields beside an MP4:
##
##   device_id           whose phone wrote it
##   cam_index           which camera on that phone (0 = the main back lens)
##   fps                 frames per second, fixed for the whole rig
##   first_frame_shared_ts   THE ONE THAT MATTERS. Nanoseconds on the rig's
##                       shared clock — the initiator's — already converted.
##   t_start_shared_ts   THE ANCHOR IT WAS CONVERTED AGAINST, and the same number
##                       in every sidecar of the take: the instant the rig armed,
##                       on that same shared clock. See `CamSession.shared_first_ns`
##                       — the conversion is `anchor + (first_local − start_local)`,
##                       so `first_frame_shared_ts − t_start_shared_ts` IS this
##                       phone's shutter lag, in nanoseconds, checkable by
##                       subtraction and by nothing else.
##   clock_offset_ms     how far this phone's clock ran from the shared one
##   drift_ppm           and how fast that gap was growing
##   resolution          "1920x1080"
##   lens                "main", always, for now
##   intrinsics        what lens this was, in pixels of THIS frame — or {}
##   exposure            what the ISP was actually doing, and whether it was
##                       really locked rather than merely asked to be — or {}
##   orientation         which way was down when the shutter opened — or {}
##   initiator           true on the ONE phone that pressed ARM, and on no
##                       other — absent everywhere else, including on every
##                       sidecar written before the flag existed
##
## The offset and the drift are carried even though the timestamp is already
## converted, and that is deliberate: a number a downstream tool cannot check is
## a number it has to trust, and the trim tool asserts the conversion rather
## than believing it.
##
## THE THREE NEW ONES ARE EMPTY WHENEVER THEY WERE NOT MEASURED, and that is the
## whole of their design. See [intrinsics_of].
static func sidecar(device_id: String, cam_index: int, fps: int,
		first_frame_shared_ns: int, offset_ms: float, drift_ppm: float,
		width: int, height: int, lens: String, sid: String,
		duration_ms: int, bytes: int,
		t_start_shared_ns: int = 0, cam_chars: Dictionary = {},
		lock_state: Dictionary = {}, gravity: Dictionary = {},
		rig: Dictionary = {}, role: String = "rig",
		initiator: bool = false,
		sync_manifest: Dictionary = {}) -> Dictionary:
	var d: Dictionary = {
		"v": SIDECAR_V,
		"take_id": sid,
		"device_id": device_id,
		"cam_index": cam_index,
		"fps": fps,
		"first_frame_shared_ts": first_frame_shared_ns,
		"t_start_shared_ts": t_start_shared_ns,
		"clock_offset_ms": offset_ms,
		"drift_ppm": drift_ppm,
		"resolution": "%dx%d" % [width, height],
		"lens": lens,
		"duration_ms": duration_ms,
		"bytes": bytes,
		# THE KEYS ARE ALWAYS THERE AND THE CONTENTS ARE NOT. A reader that has
		# to test `has("intrinsics")` and then test it again for emptiness has two
		# ways to be absent; one is enough, and `{}` says it in a shape that
		# iterates to nothing rather than crashing.
		"intrinsics": intrinsics_of(cam_chars, width, height),
		"exposure": exposure_of(lock_state),
		"orientation": orientation_of(gravity),
		# ── THE RING THIS TAKE WAS SHOT IN (chirp24) ─────────────────────────
		# A CAPTURE FACT, which is the whole of why it may ride a sidecar. A
		# sidecar says what was true when the shutter opened, and "these cameras
		# were asked to stand in a ring of four, two metres out" is exactly that
		# — and it is the one thing about the geometry a solver cannot recover
		# from the pixels.
		#
		# WRITTEN BY THE HOST ALONE, so a take carries one copy of it rather
		# than four that might disagree. Everybody else writes `{}`, and `{}` is
		# what a free-form shoot writes too: the two are the same fact, "there
		# was no ring in this sidecar", and a reader needs no third case.
		"rig": RigPlanScript.block_of(rig),
		# ── WHAT THIS CLIP IS FOR (chirp24) ──────────────────────────────────
		# `rig` is one camera of several on one instant. `stage` is a solo pass
		# round an EMPTY set — structure, not performance — which a solver wants
		# something to attach a moving subject to.
		#
		# CARRIED, NEVER INFERRED. A tool that guessed "one clip, so probably a
		# stage pass" would be wrong about every single-phone rig take there has
		# ever been.
		"role": role if role == "stage" else "rig",
	}
	# ── WHOSE THUMB STARTED THIS (chirp25) ───────────────────────────────────
	# A CAPTURE FACT, and the same kind the ring is: a sidecar says what was
	# true when the shutter opened, and "this is the phone somebody was HOLDING"
	# is exactly that. The initiator pressed ARM, which means it was in a hand
	# at t_start while the others sat on stands — so its `orientation` block is
	# the one prior in the take a solver should trust least. Nothing here weighs
	# it; this only records which one it was, and the weighing belongs to
	# whoever is solving.
	#
	# PRESENT ONLY WHEN TRUE, which is the same law `intrinsics` and `rig` keep
	# one step further on: `initiator: false` on three sidecars of four would be
	# three assertions about a phone that made none. Absent is unknown, and an
	# old sidecar that predates the flag is honestly unknown.
	#
	# A STAGE PASS IS NEVER AN INITIATOR. `stage_orbit` makes the solo phone its
	# own generation source — it has no rig to be second in — so the FSM would
	# answer yes for every stage pass ever shot. There is no OTHER phone for it
	# to be the initiator OF, so the flag would say nothing and a reader
	# down-weighting on it would be down-weighting the only clip there is.
	if initiator and String(d["role"]) == "rig":
		d["initiator"] = true
	# ── WHAT THE RIG'S CLOCK LOOKED LIKE AT THE ARM (P18e) ───────────────────
	#
	# PRESENT ONLY WHEN THERE IS ONE, the same law `intrinsics`, `rig` and
	# `initiator` keep. A sidecar written before P18e says nothing at all, which
	# is the honest answer and not an empty table — and `SyncManifest.of` refuses
	# a version this build does not know rather than writing half a shape.
	#
	# THE CALLER DECIDES WHOSE MANIFEST THIS IS. Every phone freezes one, and
	# only the phone whose clock the take's timestamps are already expressed on
	# should hand it over — see `CamSession.is_clock_reference` and
	# `cam_deck._write_sidecar`. Four manifests against four references would be
	# four coordinate systems in one folder.
	#
	# AND IT IS ALL THE MESH EVER CARRIES OF THIS TAKE. Reconstruction is not
	# here and is not coming: at 30–60 Mbit/s per camera the footage cannot cross
	# the mesh, and splat training is GPU-hours on a desktop card. See
	# `scripts/net/sync_manifest.gd` for the whole ruling. This block is the
	# capture's entire contribution to a solve that happens later, elsewhere.
	var m: Dictionary = SyncManifestScript.of(sync_manifest)
	if not m.is_empty():
		d[SyncManifestScript.KEY] = m
	return d


## ── WHAT A GAUSSIAN-SPLAT SOLVER ASKS FOR THAT AN MP4 CANNOT SAY ─────────────
##
## COLMAP, and every 3DGS/4DGS pipeline behind it, begins by guessing a camera
## matrix and refining it. The guess it makes with no prior is `f = 1.2 × width`,
## which is a shrug — and on a four-phone rig it is four DIFFERENT shrugs about
## four genuinely different lenses, converging four sets of extrinsics onto a
## focal length none of them has. The handset already knows the answer: Camera2
## publishes the focal length in millimetres and the physical sensor size beside
## it, and some devices publish a measured intrinsic calibration outright.
##
## A FABRICATED FOCAL LENGTH IS WORSE THAN A MISSING ONE, and that is the ruling
## this whole function is shaped around. A missing prior makes a solver do what
## it already does today. A WRONG prior — a plausible number invented off a
## default, or a real number from a lens this clip was not shot on — is a solver
## confidently converging on the wrong geometry, and it fails the way every other
## fault in this feature fails: silently, hours later, as geometry. So EVERY road
## out of here is either a number this phone measured or nothing at all. There is
## no default, no typical value and no fallback ladder.
##
## `raw` is whatever the plugin could read (see `IxCap.cap_intrinsics`); off a
## phone it is empty and so is the answer.
##
## ── WHY THE ANSWER IS IN PIXELS OF THIS CLIP AND NOT OF THE SENSOR ───────────
##
## Camera2's numbers describe the ACTIVE ARRAY — the whole sensor — and this clip
## is 1920x1080 of it. The two differ by a scale and, on the 4:3 sensor most
## phones have, by a centred vertical CROP. A downstream tool handed sensor-frame
## intrinsics and clip-frame video would have to know that, and would be guessing
## at exactly the point where guessing is expensive. So the conversion happens
## once, here, where it is pure and testable, and the sidecar quotes fx, fy, cx
## and cy in the pixels a reader can actually count in the file beside it.
static func intrinsics_of(raw: Dictionary, width: int, height: int) -> Dictionary:
	if raw.is_empty() or width <= 0 or height <= 0:
		return {}
	var out: Dictionary = {}
	var focal_mm := _pos(raw, "focal_mm")
	var sensor_w := _pos(raw, "sensor_mm_w")
	var sensor_h := _pos(raw, "sensor_mm_h")
	var array_w := _pos(raw, "active_px_w")
	var array_h := _pos(raw, "active_px_h")

	# THE MEASURED ROAD, WHEN THE HANDSET HAS ONE. `LENS_INTRINSIC_CALIBRATION`
	# is the manufacturer's own fx, fy, cx, cy for this lens, in active-array
	# pixels — a measurement rather than the thin-lens arithmetic below.
	var cal_fx := _pos(raw, "cal_fx")
	var cal_fy := _pos(raw, "cal_fy")
	if cal_fx > 0.0 and cal_fy > 0.0 and array_w > 0.0:
		# ONE SCALE FOR BOTH AXES, because pixels are square and a clip is a
		# resize of the array's WIDTH. The height follows from the crop below and
		# never from a second, different scale — two scales would be an anamorphic
		# camera, which is not what a phone does.
		var s := float(width) / array_w
		out["fx_px"] = cal_fx * s
		out["fy_px"] = cal_fy * s
		out["cx_px"] = _pos(raw, "cal_cx") * s
		# THE CENTRED CROP, and it is the whole reason cy is not simply scaled.
		# A 4:3 array delivered as 16:9 loses equal bands top and bottom, so the
		# principal point moves DOWN the array and UP the clip by half of what
		# was lost. Getting this wrong puts a real number in the wrong place,
		# which is the one outcome worse than an absent one.
		var scaled_h := (array_h * s) if array_h > 0.0 else float(height)
		out["cy_px"] = _pos(raw, "cal_cy") * s - (scaled_h - float(height)) / 2.0
		out["principal"] = "measured"
		out["from"] = "calibration"
	elif focal_mm > 0.0 and sensor_w > 0.0:
		# THE THIN-LENS ROAD. f_px = f_mm × (clip width in px ÷ sensor width in
		# mm), which is exact for the width because the clip spans the array's
		# full width. It says nothing about where the principal point is, so the
		# centre is ASSUMED and SAYS SO — a reader that wants to refine it knows
		# which of these four numbers is a measurement and which is a convention.
		var f := focal_mm * float(width) / sensor_w
		out["fx_px"] = f
		out["fy_px"] = f
		out["cx_px"] = float(width) / 2.0
		out["cy_px"] = float(height) / 2.0
		out["principal"] = "assumed-centre"
		out["from"] = "characteristics"
	else:
		# NEITHER ROAD HAD ITS INPUTS. Nothing is invented to fill the gap.
		return {}

	# ...AND THE OPERANDS RIDE ALONG, for the same reason `clock_offset_ms` does:
	# a number a downstream tool cannot check is a number it has to trust.
	if focal_mm > 0.0:
		out["focal_mm"] = focal_mm
	if sensor_w > 0.0 and sensor_h > 0.0:
		out["sensor_mm"] = [sensor_w, sensor_h]
	if array_w > 0.0 and array_h > 0.0:
		out["active_px"] = [int(array_w), int(array_h)]
	var dist: Variant = raw.get("distortion", null)
	if dist is Array and not (dist as Array).is_empty():
		# CARRIED VERBATIM AND NOT INTERPRETED. Camera2's distortion model is
		# Brown-Conrady in a documented order; converting it into some other
		# tool's ordering is a decision belonging to whoever knows which tool.
		out["distortion"] = (dist as Array).duplicate()
	return out


## WHAT THE ISP WAS ACTUALLY DOING, WHICH IS NOT WHAT IT WAS ASKED TO DO.
##
## `IxCap.lockEverything` REQUESTS an AE/AWB lock and an AF mode of OFF. A
## request is not a state: a phone whose Camera2 layer declines one keeps rolling
## with auto on, deliberately, because a drifting white balance is worse than a
## locked one and better than no clip. THAT DECISION IS ONLY DEFENSIBLE IF THE
## CLIP SAYS WHICH IT GOT — otherwise a rig with one unlocked handset produces
## one clip that disagrees with the others about the colour of a wall, and the
## first anybody knows about it is a splat solver fitting the disagreement as
## geometry.
##
## So this carries the states the capture pipeline REPORTED, plus the exposure
## time and the ISO those states were locked at. Absent means the handset never
## said, which is the honest reading off a phone whose interop layer went quiet
## and the only possible reading off a desktop.
## Camera2's `CONTROL_AE_STATE`, `CONTROL_AWB_STATE` and `CONTROL_AF_STATE`, in
## their own order, said in words. Anything outside these lists is an enum this
## build has never heard of, and it is reported as the NUMBER rather than
## dropped — an unknown state is still evidence, and a sidecar that quietly
## omitted it would be the third field in this feature's history to go missing by
## default.
const _AE_STATES := ["inactive", "searching", "converged", "locked",
	"flash-required", "precapture"]
const _AWB_STATES := ["inactive", "searching", "converged", "locked"]
const _AF_STATES := ["inactive", "passive-scan", "passive-focused",
	"active-scan", "focused-locked", "not-focused-locked", "passive-unfocused"]


static func _state_name(key: String, v: Variant, names: Array) -> Dictionary:
	# A STRING IS TAKEN AT ITS WORD. A bench, or a later plugin that names them
	# on its own side, must not have its answer re-interpreted as an index.
	if v is String:
		return {key + "_state": v} if String(v) != "" else {}
	if not (v is int or v is float):
		return {}
	var i := int(v)
	# NEGATIVE IS "THE PIPELINE NEVER SAID", which is the plugin's own convention
	# and is absence rather than a state.
	if i < 0:
		return {}
	if i >= names.size():
		return {key + "_state": "unknown-%d" % i}
	return {key + "_state": String(names[i])}


static func exposure_of(raw: Dictionary) -> Dictionary:
	if raw.is_empty():
		return {}
	var out: Dictionary = {}
	# THE REQUEST AND THE OUTCOME ARE TWO FIELDS ON PURPOSE. "We asked and it
	# refused" and "we never asked" are different bugs with different fixes.
	if raw.has("requested"):
		out["locked_requested"] = bool(raw["requested"])
	# NAMED HERE AND NOT IN KOTLIN, and named at all rather than passed through
	# as the integers Camera2 uses. A sidecar full of bare enum values is a
	# sidecar that needs the Android documentation open beside it, and the person
	# reading it a year from now is doing so because a reconstruction went wrong.
	# The mapping is pure, so the suite can walk every branch of it with no phone.
	out.merge(_state_name("ae", raw.get("ae", null), _AE_STATES))
	out.merge(_state_name("awb", raw.get("awb", null), _AWB_STATES))
	out.merge(_state_name("af", raw.get("af", null), _AF_STATES))
	var exp_ns := _pos(raw, "exposure_ns")
	if exp_ns > 0.0:
		out["exposure_ns"] = int(exp_ns)
	var iso := _pos(raw, "iso")
	if iso > 0.0:
		out["iso"] = int(iso)
	var frame_ns := _pos(raw, "frame_ns")
	if frame_ns > 0.0:
		out["frame_duration_ns"] = int(frame_ns)
	return out


## WHICH WAY WAS DOWN WHEN THE SHUTTER OPENED.
##
## A reconstruction solves for where the cameras were, and it solves better from
## a starting guess than from nothing. Gravity is the one piece of pose a phone
## knows without being told anything by anybody: two of the three rotational
## degrees of freedom, measured by a sensor that is already running, free, and
## right even in a dark room where feature matching has nothing to work with. It
## fixes the horizon for every clip in the rig at once, which is the axis a
## solver most often gets subtly and expensively wrong.
##
## IT IS A PRIOR AND NOT AN ANSWER, and the field name says so: `gravity`, in the
## handset's own axes, not a world pose it cannot know. The remaining degree of
## freedom — which way each phone is FACING — is what the reconstruction is for.
##
## A ZERO VECTOR IS ABSENCE, NOT A DIRECTION. A desktop reports (0,0,0) because
## it has no accelerometer, and a phone whose reading has not arrived yet reports
## the same thing; writing that into a sidecar would tell a solver the camera was
## in free fall.
## ── WHICH SENSOR ANSWERED ───────────────────────────────────────────────────
## Written into the block, because a prior a reader cannot weigh is a prior a
## reader has to trust. `gravity` is Android's own fused TYPE_GRAVITY; `accel`
## is the raw accelerometer, low-passed over the arm's lead — the same vector at
## rest, and a noticeably worse one if anybody was holding the phone.
const G_GRAVITY := "gravity"
const G_ACCEL := "accel"


## ── ONE VECTOR OUT OF TWO SENSORS (chirp24) ─────────────────────────────────
##
## THE FIELD DEFECT THIS ANSWERS. Both handsets wrote `orientation: {}` because
## the project had never switched a sensor on at all (see `project.godot`). With
## the switch thrown, `Input.get_gravity()` answers on both — but a phone whose
## fused sensor is missing, slow to start, or simply absent still exists, and the
## RAW accelerometer is the same vector at rest to within noise. A rig arms with
## four phones on stands and nobody touching them, which is precisely the
## condition under which the two agree.
##
## PREFERENCE, NOT AVERAGING. The fused sensor is better when it answers, so it
## wins outright; the accelerometer is a fallback and says so in `source`. Two
## silent sensors are still ABSENCE — no direction is invented here, ever, which
## is the same law `intrinsics_of` holds about focal lengths.
static func pick_gravity(gravity: Array, accel: Array) -> Dictionary:
	if _is_vec(gravity) and _len_of(gravity) >= 1.0:
		return {"gravity": gravity.duplicate(), "source": G_GRAVITY}
	if _is_vec(accel) and _len_of(accel) >= 1.0:
		return {"gravity": accel.duplicate(), "source": G_ACCEL}
	return {}


## THE LOW-PASS, and it is a mean: a hand setting a phone down is not gravity,
## and the arm's two seconds of lead is exactly long enough to average it out.
## Arithmetic rather than a filter object so a bench can check the number.
##
## REFUSES WHOLE. One malformed sample poisons the answer rather than being
## quietly skipped — a mean over "the samples that happened to parse" is a
## number nobody can reason about.
static func mean_vec(samples: Array) -> Array:
	if samples.is_empty():
		return []
	var sum: Array = [0.0, 0.0, 0.0]
	for s: Variant in samples:
		if not (s is Array) or not _is_vec(s as Array):
			return []
		for i in 3:
			sum[i] = float(sum[i]) + float((s as Array)[i])
	var n := float(samples.size())
	return [float(sum[0]) / n, float(sum[1]) / n, float(sum[2]) / n]


static func _is_vec(v: Array) -> bool:
	if v.size() != 3:
		return false
	for c: Variant in v:
		if not (c is float or c is int) or not is_finite(float(c)):
			return false
	return true


static func _len_of(v: Array) -> float:
	var sum := 0.0
	for c: Variant in v:
		sum += float(c) * float(c)
	return sqrt(sum)


static func orientation_of(raw: Dictionary) -> Dictionary:
	if raw.is_empty():
		return {}
	var g: Variant = raw.get("gravity", null)
	if not (g is Array) or (g as Array).size() != 3:
		return {}
	var v: Array = g as Array
	var xyz: Array = []
	var sum := 0.0
	for c: Variant in v:
		if not (c is float or c is int):
			return {}
		var f := float(c)
		if not is_finite(f):
			return {}
		xyz.append(f)
		sum += f * f
	# A HANDSET AT REST READS ABOUT 9.8. Anything under a tenth of that is noise
	# or a sensor that never answered, and neither is a direction.
	if sqrt(sum) < 1.0:
		return {}
	# WHICH SENSOR IT CAME OFF, carried through when `pick_gravity` said so. A
	# reader weighting a fused reading against a hand-filtered one needs to know
	# which it is holding; a caller that passed a bare vector gets the fused
	# name, because that is the only road that existed before chirp24.
	var out: Dictionary = {"gravity": xyz, "gravity_ms2": sqrt(sum),
		"at": "t_start", "source": String(raw.get("source", G_GRAVITY))}
	return out


## A POSITIVE NUMBER OUT OF AN UNTYPED DICTIONARY, or zero. Junk, absence, NAN
## and a negative all read the same way, because all four mean "this phone did
## not measure it" and none of them may reach a sidecar as a value.
static func _pos(raw: Dictionary, key: String) -> float:
	var v: Variant = raw.get(key, null)
	if not (v is float or v is int):
		return 0.0
	var f := float(v)
	return f if is_finite(f) and f > 0.0 else 0.0


## A PRIOR SOLVE'S MARKS, out of a `poses` list. A thin pass-through to
## `RigPlan.ghosts_from`, here so the seam that reads the file reaches one
## module rather than two — the deck already holds this script.
static func ghosts_of(poses: Variant) -> Array:
	return RigPlanScript.ghosts_from(poses)


## The filename stem a clip and its sidecar share. Take first so a directory
## listing groups a shoot together, device second so two phones never collide.
static func stem(sid: String, device_id: String) -> String:
	return "%s_%s" % [sid, _tame(device_id)]


## A fabric id is hex on a phone and could be anything on a bench. Anything that
## is not a letter, a digit, a dash or an underscore becomes a dash, so a
## filename is a filename on every filesystem this app will ever see.
static func _tame(s: String) -> String:
	var out := ""
	for i in s.length():
		var c := s[i]
		if (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") \
				or (c >= "0" and c <= "9") or c == "-" or c == "_":
			out += c
		else:
			out += "-"
	return out.substr(0, 40)


## WHERE ONE FILE GOES ON THE PUSH ROAD. The base URL is opaque and is joined
## with a single slash — no query string is built, nothing is appended after a
## `?`, and a base that already ends in a slash does not grow a second one.
static func post_url(base: String, sid: String, device_id: String,
		ext: String) -> String:
	var b := base
	while b.ends_with("/"):
		b = b.substr(0, b.length() - 1)
	return "%s/%s.%s" % [b, stem(sid, device_id), ext]


## ...AND WHERE ONE FILE COMES FROM ON THE PULL ROAD. The initiator asks each
## peer for its own clip by name, over plain HTTP on the LAN.
static func pull_url(host: String, sid: String, device_id: String,
		ext: String) -> String:
	return "http://%s:%d/take/%s/%s.%s" % [host, PORT, sid, _tame(device_id), ext]


## A PRIVATE LAN ADDRESS, OR NOTHING AT ALL.
##
## The seam hands over whatever `IP.get_local_addresses()` said — loopback, link
## local, a VPN's address, sometimes a routable one — and this picks the single
## address a phone on the same WiFi could actually knock on. PURE so the choice
## is testable without a network card in the room.
##
## IT REFUSES ANYTHING ROUTABLE, and that is a privacy ruling rather than a
## technical one. This address goes on the mesh inside a `cam_done`, and a phone
## that told a room its public address would be publishing where on the internet
## to find it. The three RFC1918 ranges and nothing else: a rig is people in one
## room, and the address that reaches them is a private one by definition.
static func lan_host(addresses: Array) -> String:
	for a: Variant in addresses:
		var s := String(a)
		# IPv4 only. An IPv6 address would need brackets in a URL and every
		# phone this ships to gets a v4 lease off the same access point.
		if s.find(":") != -1 or s == "" or s.begins_with("127."):
			continue
		if s.begins_with("169.254."):
			continue  # link-local: a lease that never arrived
		if _is_private(s):
			return s
	return ""


## The three RFC1918 ranges. 10/8, 172.16/12 and 192.168/16, and nothing else.
static func _is_private(ip: String) -> bool:
	if ip.begins_with("10.") or ip.begins_with("192.168."):
		return true
	if not ip.begins_with("172."):
		return false
	var parts := ip.split(".")
	if parts.size() != 4:
		return false
	var second := int(parts[1])
	return second >= 16 and second <= 31


## THE PATH THE LAN SERVER ANSWERS, parsed. Returns {"sid", "device", "ext"} or
## an empty dictionary — and it is strict on purpose: this is the one surface in
## HexCam that a stranger on the same WiFi can reach, so anything that is not
## exactly `/take/<sid>/<device>.<ext>` is refused rather than interpreted.
##
## NO PATH TRAVERSAL IS POSSIBLE THROUGH IT: the three parts are matched against
## the tame alphabet above, so a `..`, a slash or a backslash cannot survive the
## parse, and the seam builds a real path by joining the take directory with a
## stem it made itself rather than with anything the request contained.
static func serve_of(path: String) -> Dictionary:
	if not path.begins_with("/take/"):
		return {}
	var rest := path.substr(6)
	var slash := rest.find("/")
	if slash <= 0:
		return {}
	var sid := rest.substr(0, slash)
	var file := rest.substr(slash + 1)
	var dot := file.rfind(".")
	if dot <= 0:
		return {}
	var device := file.substr(0, dot)
	var ext := file.substr(dot + 1)
	if ext != "mp4" and ext != "json":
		return {}
	for part: String in [sid, device]:
		if part == "" or part != _tame(part):
			return {}
	return {"sid": sid, "device": device, "ext": ext}


## HOW MUCH OF THIS URL A LOG IS ALLOWED TO SAY. An opaque upload URL may carry
## a signature in its path or its query; printing it into a transcript would
## write a credential into a file the person did not know was a keychain. The
## host alone is enough to debug with and carries nothing.
static func url_note(url: String) -> String:
	if url == "":
		return "the phone that armed the rig"
	var s := url
	var scheme := s.find("://")
	if scheme != -1:
		s = s.substr(scheme + 3)
	var slash := s.find("/")
	if slash != -1:
		s = s.substr(0, slash)
	var q := s.find("?")
	if q != -1:
		s = s.substr(0, q)
	return s


# ── the haul itself ──────────────────────────────────────────────────────────

## BEGIN. `base_url` empty means the pull road; anything else means push. The
## queue is one MP4 and one sidecar per device, and it is built up front so the
## progress bar knows its denominator from the first frame.
func begin(sid: String, base_url: String, files: Array) -> bool:
	if sid == "":
		return _refuse("there is no take to send")
	if files.is_empty():
		return _refuse("there are no clips to send")
	_sid = sid
	_base = base_url
	_road = ROAD_PULL if base_url == "" else ROAD_PUSH
	_queue.clear()
	_tries.clear()
	_entries.clear()
	_inflight.clear()
	_sent = 0
	_failed = 0
	_finished = false
	for f: Variant in files:
		if f is Dictionary:
			var e: Dictionary = (f as Dictionary).duplicate()
			_queue.append(e)
			_entries[String(e.get("path", ""))] = e
	# THE SENTENCE COMES FIRST, and that is not a style choice. `_pump` can
	# finish the whole haul before it returns — synchronously, when every file
	# is refused on the spot — and a phone that announced "sending 2 files"
	# AFTER it had already said "there was nothing to send" would be narrating
	# the shoot backwards.
	_say("sending %d files to %s" % [_queue.size(), url_note(base_url)])
	_pump()
	return true


## ONE FILE ARRIVED, OR DID NOT. Called by the seam with the transport's verdict.
##
## `fatal` IS THE HALF THIS FILE SHIPPED WITHOUT, and its absence cost a field
## build a screenful of error spam. A retry is a bet that the world will be
## different in a moment — a flaky access point, a phone that has not finished
## waking its radio. THERE ARE FAILURES THAT WILL NEVER BE DIFFERENT: a file
## that does not exist, a file with nothing in it, a URL with no host in it.
## Retrying one of those three times is not resilience, it is the same mistake
## at three times the volume, and it buries the one line that says what is
## actually wrong.
##
## A non-fatal give-up does not stop the haul: three clips of four is a shoot
## with a hole in it, and no clips at all is a shoot.
func on_result(path: String, ok: bool, fatal := false) -> void:
	# THE ORIGINAL ENTRY, kept rather than rebuilt. The first version of this
	# function reconstructed the queue entry from the path alone and lost the
	# `device` field doing it, which sent every retried upload to
	# `<base>/<sid>_.mp4` — the right bytes under a name no downstream tool
	# would ever look for.
	var entry: Dictionary = _entries.get(path, {})
	_inflight.erase(path)
	if ok:
		_sent += 1
		_note("%s is up" % path.get_file())
	elif fatal:
		# NAMED ONCE AND NEVER RETRIED.
		_failed += 1
		_note("%s cannot be sent at all" % path.get_file())
	else:
		var n := int(_tries.get(path, 0)) + 1
		_tries[path] = n
		# BACK OF THE QUEUE, not the front: a file that failed on a bad access
		# point should not block the ones behind it that might not. A result for
		# a path we never sent has no entry to requeue, and is counted rather
		# than dropped — a silent no-op here would hang the haul forever.
		if n < RETRIES and not entry.is_empty():
			_queue.append(entry)
			_note("%s did not go; trying again" % path.get_file())
		else:
			_failed += 1
			_note("%s would not go after %d tries" % [path.get_file(), n])
	_pump()


## THE ONE ROAD ONTO A NETWORK, and it is deliberately NOT re-entrant.
##
## THE RECURSION THIS GUARD EXISTS FOR. `_pump` emits `wants_post`; the seam
## answers it; if the seam fails SYNCHRONOUSLY — no such file, a URL with no
## host in it — it calls `on_result` before `wants_post` has even returned, and
## `on_result` calls `_pump` again. On a phone with nothing to send that is not
## a slow retry loop, it is a stack that grows one frame per attempt until the
## budget runs out, and the field logs it as a GDScript backtrace through
## `_pump → begin → on_result → _on_wants_fetch` rather than as the empty take
## it actually is.
##
## So a `_pump` running inside a `_pump` sets a flag and returns; the outer loop
## sees the flag and goes round again. Depth stays at one however the seam
## behaves, which means this file is honest even when the seam is not.
func _pump() -> void:
	if _pumping:
		_again = true
		return
	_pumping = true
	while true:
		_again = false
		_pump_once()
		if not _again:
			break
	_pumping = false


func _pump_once() -> void:
	var total := _sent + _failed + _queue.size() + _inflight.size()
	progress.emit(_sent, total, float(_sent) / float(maxi(1, total)))
	if _queue.is_empty():
		# NOT DONE WHILE SOMETHING IS STILL OUT. An asynchronous POST that has
		# not answered yet is not an empty queue, and finishing here would
		# report a haul complete while its last file was still on the wire.
		if not _inflight.is_empty():
			return
		if _finished:
			return
		_finished = true
		haul_done.emit(_sent, _failed)
		if _sent == 0 and _failed == 0:
			_say("there was nothing to send")
		elif _failed == 0:
			_say("all %d files are off this phone" % _sent)
		else:
			_say("%d files went and %d would not" % [_sent, _failed])
		return
	var f: Dictionary = _queue.pop_front()
	var path := String(f.get("path", ""))
	var device := String(f.get("device", ""))
	var ext := String(f.get("ext", "mp4"))
	# OUTSTANDING until the seam answers for it. `_entries` already holds the
	# original, so a retry keeps its device; this only records that something is
	# still on the wire.
	_inflight[path] = true
	if _road == ROAD_PUSH:
		wants_post.emit(path, post_url(_base, _sid, device, ext),
			PackedStringArray(["Content-Type: application/octet-stream"]))
	else:
		wants_fetch.emit(pull_url(String(f.get("host", "")), _sid, device, ext),
			path)


func road() -> String:
	return _road


func pending() -> int:
	return _queue.size()


func sent() -> int:
	return _sent


func failed() -> int:
	return _failed


func state() -> Dictionary:
	# THE DENOMINATOR INCLUDES WHAT IS STILL ON THE WIRE, and it did not always.
	# `_pump_once` has counted `_inflight` since the day it was written; this
	# function did not, so a panel polling it during the last POST of a haul was
	# told `fraction: 1.0` about a haul with a file still outstanding — the same
	# "finished" a completed haul reports. At two phones that is one frame of a
	# progress bar; at four it is a bar that reaches the end three times.
	var total := _sent + _failed + _queue.size() + _inflight.size()
	return {"road": _road, "sid": _sid, "sent": _sent, "failed": _failed,
		"pending": _queue.size(), "total": total,
		"fraction": float(_sent) / float(maxi(1, total)),
		"where": url_note(_base), "line": _last_line, "note": _last_note}


func _say(line: String) -> String:
	_last_line = line
	said.emit(line)
	return line


func _note(line: String) -> void:
	_last_note = line
	noted.emit(line)


func _refuse(line: String) -> bool:
	_say(line)
	return false
