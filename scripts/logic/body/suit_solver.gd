extends RefCounted
## THE STRAPPED-PHONE SUIT — Phase 18c, the body half.
##
## A drawer of old phones, one taped to each limb, becomes a full-body rig. This
## file is the model that turns "six orientations, on one clock" into "a
## skeleton", and its entire claim is that it is HONEST AND SMALL. There is no
## filter here, no learned prior, no inverse kinematics and no machine that
## guesses the limbs nobody strapped a phone to. What a phone measured is used.
## What no phone measured is stated as not measured.
##
## PURE, like `imu_stream.gd`: no sensor, no socket, no clock
## call. Orientations and instants come in as arguments and a skeleton goes out,
## which is what lets `tests/mocap_smoke.gd` drive a whole body from arithmetic.
##
## ═══ WHY THERE IS NO POSITION IN THIS FILE, AND WHY THAT IS NOT A GAP ═══════
##
## Every few years somebody looks at an accelerometer and thinks: acceleration
## integrated once is velocity, integrated twice is position, so a phone knows
## where it is. IT DOES NOT, AND THE ARITHMETIC OF WHY IS SHORT ENOUGH TO WRITE
## DOWN HERE SO NOBODY HAS TO REDISCOVER IT ON A SHOOT.
##
## A consumer MEMS accelerometer has a bias it cannot know about — call it b,
## and a few milli-g is ordinary, so b ~ 0.03 m/s^2. A constant bias integrated
## twice is not a constant error, it is a PARABOLA:
##
##     position error = 0.5 * b * t^2
##
##     after  1 second   0.5 * 0.03 * 1     =  1.5 cm     (fine)
##     after 10 seconds  0.5 * 0.03 * 100   =  1.5 m      (the person is in the
##                                                         next room)
##     after 60 seconds  0.5 * 0.03 * 3600  =  54 m
##
## And that is the EASY error. The hard one is that an accelerometer strapped to
## a limb measures gravity plus motion, and separating them needs the very
## orientation we are solving for — so a one-degree orientation error injects
## 9.81 * sin(1 deg) = 0.17 m/s^2 of phantom acceleration, which is SIX TIMES
## the bias above, and produces 8 cm of drift in the first second and 8 metres
## in the first ten. There is no threshold, no zero-velocity update and no
## complementary filter that repairs this on a limb that never stops moving; the
## products that do it well use per-segment biomechanical constraints and a
## solver this build has no business pretending to.
##
## SO THIS FILE REFUSES. Positions come from FORWARD KINEMATICS ONLY — the
## skeleton's own fixed bone lengths, walked from the hips outward, driven by
## measured ROTATIONS. Bone lengths do not drift because they are not measured;
## they are a table. The cost is real and is stated plainly: THE BODY CANNOT
## WALK ACROSS A ROOM. The hips stay where the hips are put, the person turns
## and bends and kicks and punches faithfully, and translation through space is
## somebody else's sensor — a camera, `ixloc`, a lens anchor. An avatar that
## poses correctly and stays put is a thing an audience believes. An avatar that
## slides 54 metres into the floor over one minute is not.
## ═══════════════════════════════════════════════════════════════════════════
##
## ── THE AXES, AND WHY NOTHING IS CONVERTED HERE ─────────────────────────────
##
## The table below is written in VMC's own convention — Unity's left-handed,
## Y-up, Z-forward space, a T-pose with the left arm along +X and the legs along
## -Y — because that is the space `vmc_out.gd` has to emit into and
## `ix64-havata`'s `vmc_producer.gd` has to receive. The handedness flip and the
## per-bone roll correction are the RECEIVER's, done by
## `addons/godot_vmc_tracker/vmc_source.gd` exactly as it does for MeowFace and
## XR Animator, and re-deriving them on this end would be the same correction
## applied twice. One conversion, in one codebase, that already ships.
##
## ── WHAT THE CALIBRATION IS, AND WHY IT IS NOT OPTIONAL ─────────────────────
##
## A phone taped to a forearm is at some arbitrary roll around that forearm and
## some arbitrary yaw against the room, and nobody tapes it the same way twice.
## So a limb's rotation is never the phone's rotation: it is the phone's
## rotation RELATIVE TO WHERE THAT PHONE WAS WHEN THE PERSON STOOD IN A T-POSE.
## [rest] records that instant per limb, and
##
##     bone_world = sample * rest^-1                                        (1)
##
## which is identity at the moment of calibration, whatever angle the tape was
## at. A limb with no rest pose is a limb whose phone is saying something true
## about a coordinate frame nobody knows, and it is REFUSED rather than drawn at
## a plausible angle.

const ImuStream = preload("res://scripts/logic/body/imu_stream.gd")

## ── THE SKELETON, T-POSE, IN METRES ──────────────────────────────────────────
##
## A FIXED TABLE AND NOT A MEASUREMENT. These are one adult's proportions and
## every body they drive will be slightly wrong in the same consistent way,
## which is worth far more than a per-session estimate that is differently wrong
## every take. `offset` is the vector from the PARENT joint to this one, in the
## parent's rest frame; `limb` is the tag whose phone rotates it, or "" for a
## bone that follows its parent rigidly.
##
## ORDER IS TOPOLOGICAL: every parent appears before its children, which is what
## lets [solve] be one pass instead of a graph walk.
const BONES := [
	{"name": "Hips", "parent": "", "offset": Vector3(0.0, 0.90, 0.0), "limb": "hips"},
	{"name": "Spine", "parent": "Hips", "offset": Vector3(0.0, 0.10, 0.0), "limb": ""},
	{"name": "Chest", "parent": "Spine", "offset": Vector3(0.0, 0.15, 0.0), "limb": ""},
	{"name": "Neck", "parent": "Chest", "offset": Vector3(0.0, 0.16, 0.0), "limb": ""},
	{"name": "Head", "parent": "Neck", "offset": Vector3(0.0, 0.08, 0.0), "limb": "head"},

	{"name": "LeftUpperArm", "parent": "Chest", "offset": Vector3(0.15, 0.10, 0.0), "limb": "l_upper_arm"},
	{"name": "LeftLowerArm", "parent": "LeftUpperArm", "offset": Vector3(0.28, 0.0, 0.0), "limb": "l_lower_arm"},
	{"name": "LeftHand", "parent": "LeftLowerArm", "offset": Vector3(0.25, 0.0, 0.0), "limb": ""},

	{"name": "RightUpperArm", "parent": "Chest", "offset": Vector3(-0.15, 0.10, 0.0), "limb": "r_upper_arm"},
	{"name": "RightLowerArm", "parent": "RightUpperArm", "offset": Vector3(-0.28, 0.0, 0.0), "limb": "r_lower_arm"},
	{"name": "RightHand", "parent": "RightLowerArm", "offset": Vector3(-0.25, 0.0, 0.0), "limb": ""},

	{"name": "LeftUpperLeg", "parent": "Hips", "offset": Vector3(0.09, 0.0, 0.0), "limb": "l_upper_leg"},
	{"name": "LeftLowerLeg", "parent": "LeftUpperLeg", "offset": Vector3(0.0, -0.42, 0.0), "limb": "l_lower_leg"},
	{"name": "LeftFoot", "parent": "LeftLowerLeg", "offset": Vector3(0.0, -0.40, 0.0), "limb": ""},

	{"name": "RightUpperLeg", "parent": "Hips", "offset": Vector3(-0.09, 0.0, 0.0), "limb": "r_upper_leg"},
	{"name": "RightLowerLeg", "parent": "RightUpperLeg", "offset": Vector3(0.0, -0.42, 0.0), "limb": "r_lower_leg"},
	{"name": "RightFoot", "parent": "RightLowerLeg", "offset": Vector3(0.0, -0.40, 0.0), "limb": ""},
]

## THE LIMB WITHOUT WHICH THERE IS NO BODY. Every other limb is a refinement of
## a pose; the hips are the frame everything else is expressed in, and a suit
## with no hips phone is six arms rotating around nothing.
const ROOT_LIMB := "hips"

## HOW OLD A LIMB'S LAST SAMPLE MAY BE, in milliseconds. 250 ms is five frames
## of the 200 ms stream plus a little — a limb that has said nothing in a
## quarter of a second is a phone that fell off, ran out of battery, or lost the
## mesh, and freezing its last known angle onto a moving body is the single most
## convincing-looking lie this file could tell.
const LIMB_STALE_MS := 250

## THE CLOCK A LIMB'S STAMPS MUST BE ON. A remote phone's `t_ns` is on ITS boot
## clock and means nothing here until `chirp_sync`/`clock_graph` has measured the
## pair; [set_clock] is where that measured number arrives. A limb whose phone
## this one has no clock road to is REFUSED — see [solve]'s second refusal —
## because two limbs stamped on two unrelated clocks compose into a body whose
## arm belongs to a different second than its leg.

## limb -> {peer: String}
var _assigned: Dictionary = {}
## limb -> Quaternion, the phone's orientation at the T-pose instant.
var _rest: Dictionary = {}
## limb -> {q: Quaternion, t_ns: int}, already on THIS phone's clock.
var _latest: Dictionary = {}
## peer id -> offset in ms (peer's clock minus ours), the sign convention
## `clock_graph.via_offset_ms` uses. Our own id is never in here and never needs
## to be — see [OURS].
var _clock: Dictionary = {}
## The peer name a limb strapped to THIS phone is filed under. A phone solving
## its own hips has no clock to measure against itself.
const OURS := "me"


func _init() -> void:
	_clock[OURS] = 0.0


## ── wiring the suit ──────────────────────────────────────────────────────────

## STRAP A PHONE TO A LIMB. `peer` is the mesh id of the phone wearing it, or
## [OURS] for this handset. Returns false for a limb that is not on
## `ImuStream.LIMB_TAGS` — the two tables are pinned to each other in the suite.
func assign(limb: String, peer: String) -> bool:
	if not ImuStream.LIMB_TAGS.has(limb) or peer == "":
		return false
	_assigned[limb] = peer
	return true


func unassign(limb: String) -> void:
	_assigned.erase(limb)
	_rest.erase(limb)
	_latest.erase(limb)


func assigned_limbs() -> Array:
	return _assigned.keys()


func peer_for(limb: String) -> String:
	return String(_assigned.get(limb, ""))


## THE T-POSE, RECORDED. Whatever the phone reads at the instant the person
## stands with their arms out IS this limb's rest, and every later sample is
## read against it by (1). Calling it again re-calibrates, which is what a phone
## that slipped down a sleeve needs.
func calibrate(limb: String, q: Quaternion) -> bool:
	if not _assigned.has(limb):
		return false
	_rest[limb] = q.normalized()
	return true


func is_calibrated(limb: String) -> bool:
	return _rest.has(limb)


## WHAT THIS PHONE KNOWS ABOUT THE CLOCK OF THE PHONE ON A LIMB. `offset_ms` is
## `clock_graph.via_offset_ms(me, peer, now).offset_ms` — the peer's clock minus
## ours — and it arrives here rather than being recomputed, because the graph
## search, the jitter budget and the staleness rule all live there and there is
## nothing this file could add to them but a second opinion.
func set_clock(peer: String, offset_ms: float) -> bool:
	if peer == "" or is_nan(offset_ms):
		return false
	_clock[peer] = offset_ms
	return true


func forget_clock(peer: String) -> void:
	if peer != OURS:
		_clock.erase(peer)


## ── the samples ──────────────────────────────────────────────────────────────

## FEED ONE UNPACKED FRAME. `limb` and `samples` are exactly what
## `ImuStream.unpack_frame` returned, and `peer` is who sent it.
##
## Returns `{ok, kept, why}`. The refusals are the two that matter and they are
## different repairs: a frame for a limb nobody strapped a phone to (wire out of
## step with the wiring) and a frame from a phone we share no clock with (chirp
## again).
func feed_frame(peer: String, limb: String, samples: Array) -> Dictionary:
	var out := {"ok": false, "kept": 0, "why": ""}
	if peer_for(limb) != peer:
		out["why"] = ("a frame for the %s arrived from %s, and that limb is %s"
			% [limb, peer, ("nobody's" if peer_for(limb) == ""
				else "strapped to " + peer_for(limb))])
		return out
	if not _clock.has(peer):
		out["why"] = ("%s and I have no clock together, so its %s samples belong "
			+ "to no instant I can place") % [peer, limb]
		return out
	# THE ONE CONVERSION. A peer's stamp is on its clock; ours is ours; the offset
	# is the peer's minus ours, so ours is the peer's MINUS the offset. Done once,
	# here, so nothing downstream ever holds a foreign instant.
	var off_ns := int(round(float(_clock[peer]) * 1_000_000.0))
	var newest := -1
	var best: Quaternion = Quaternion.IDENTITY
	for s: Dictionary in samples:
		var t := int(s["t_ns"]) - off_ns
		if t > newest:
			newest = t
			best = s["q"]
	if newest < 0:
		out["why"] = "the frame carried no sample with a usable instant"
		return out
	# ONLY THE NEWEST SAMPLE IN THE FRAME SURVIVES, and that is deliberate. The
	# stream sends 50 Hz because the WIRE is cheap in batches; the SOLVER runs at
	# the display's rate and only ever wants the freshest angle. Keeping all ten
	# would be a history nothing reads. The rate is in the frame for a filter this
	# build does not run, and for a recording that may later want it.
	var held: Variant = _latest.get(limb, null)
	if held is Dictionary and int((held as Dictionary)["t_ns"]) >= newest:
		out["ok"] = true
		return out
	_latest[limb] = {"q": (best as Quaternion).normalized(), "t_ns": newest}
	out["kept"] = 1
	out["ok"] = true
	return out


## A SAMPLE FROM THIS PHONE'S OWN SENSOR, already on our clock. The short road
## for the limb the solving handset is itself wearing.
func feed_local(limb: String, q: Quaternion, t_ns: int) -> bool:
	if peer_for(limb) != OURS:
		return false
	_latest[limb] = {"q": q.normalized(), "t_ns": t_ns}
	return true


## ── the solve ────────────────────────────────────────────────────────────────

## THE SKELETON, OR A SENTENCE SAYING WHY NOT.
##
## Returns, always:
##   ok      bool        whether the pose may be sent anywhere
##   bones   Dictionary  bone name -> {pos: Vector3, rot: Quaternion}, LOCAL
##                       rotation on the parent, which is what VMC carries
##   live    Array       the limbs a real measurement drove
##   why     String      empty when ok, ONE PLAIN SENTENCE otherwise
##
## THE THREE REFUSALS, and each is one sentence a person can act on:
##   * no hips — there is nothing to hang a body on,
##   * a strapped limb never calibrated — its angles are in a frame nobody knows,
##   * a strapped limb gone quiet — the phone fell off, and its last angle would
##     be a convincing lie.
## A limb NOBODY strapped a phone to is not a refusal at all: it follows its
## parent rigidly and the body is simply a coarser body, which is the honest
## behaviour for a suit built out of however many phones the drawer had.
func solve(now_ns: int) -> Dictionary:
	var out := {"ok": false, "bones": {}, "live": [], "why": ""}

	if peer_for(ROOT_LIMB) == "":
		out["why"] = ("no phone is strapped to the hips, and without them there is "
			+ "no body for the other limbs to hang on")
		return out

	# WORLD ROTATION PER LIMB, FIRST AND SEPARATELY, so a refusal happens before
	# any bone has been placed and a half-built skeleton never leaves this
	# function.
	var world_limb: Dictionary = {}
	var live: Array = []
	for limb: String in _assigned.keys():
		if not _rest.has(limb):
			out["why"] = ("the phone on the %s has never seen a T-pose, so its "
				+ "angles are measured against a frame nobody knows") % limb
			return out
		var s: Variant = _latest.get(limb, null)
		if not (s is Dictionary):
			out["why"] = "the phone on the %s has not said anything yet" % limb
			return out
		var age_ms := (now_ns - int((s as Dictionary)["t_ns"])) / 1_000_000
		if age_ms > LIMB_STALE_MS:
			out["why"] = ("the phone on the %s went quiet %d ms ago, and its last "
				+ "angle is not where that limb is now") % [limb, age_ms]
			return out
		# (1): the phone's rotation, read against where it was at the T-pose.
		world_limb[limb] = ((s as Dictionary)["q"] as Quaternion) \
			* (_rest[limb] as Quaternion).inverse()
		live.append(limb)

	# ── FORWARD KINEMATICS, ONE PASS, PARENTS FIRST ─────────────────────────
	#
	# A measured limb takes its world rotation straight from its phone — that is
	# the whole point of a phone per limb, and it is why no error accumulates
	# down the chain the way it does in a rig driven by joint angles. An
	# UNMEASURED bone inherits its parent's world rotation exactly, i.e. it is
	# rigid with the segment above it: a hand is the forearm's hand, a foot is
	# the shin's foot, and a spine with no phone on it does not bend.
	#
	# The POSITION is then the only thing that is chained, and it is chained
	# through the TABLE's lengths and nothing measured:
	#
	#     pos[b]      = pos[parent] + rot_world[parent] * offset[b]
	#     rot_world[b] = measured, or rot_world[parent]
	#     rot_local[b] = rot_world[parent]^-1 * rot_world[b]      <- what VMC wants
	var world: Dictionary = {}
	var pos: Dictionary = {}
	var bones: Dictionary = {}
	for b: Dictionary in BONES:
		var name := String(b["name"])
		var parent := String(b["parent"])
		var pw: Quaternion = world.get(parent, Quaternion.IDENTITY)
		var pp: Vector3 = pos.get(parent, Vector3.ZERO)
		var limb := String(b["limb"])
		var rw: Quaternion = world_limb[limb] if world_limb.has(limb) else pw
		world[name] = rw
		pos[name] = pp + pw * (b["offset"] as Vector3)
		bones[name] = {"pos": pos[name], "rot": pw.inverse() * rw}

	out["bones"] = bones
	out["live"] = live
	out["ok"] = true
	return out


## Everything a panel would print, and the shape a refusal is read off in the
## deck. Ages are milliseconds against the instant handed in, because an instant
## on a boot clock means nothing to a reader.
func state(now_ns: int) -> Dictionary:
	var rows: Array = []
	for limb: String in _assigned.keys():
		var s: Variant = _latest.get(limb, null)
		rows.append({
			"limb": limb,
			"peer": String(_assigned[limb]),
			"calibrated": _rest.has(limb),
			"clock": _clock.has(String(_assigned[limb])),
			"age_ms": (-1 if not (s is Dictionary)
				else maxi(0, (now_ns - int((s as Dictionary)["t_ns"])) / 1_000_000)),
		})
	rows.sort_custom(func(a, b): return String(a["limb"]) < String(b["limb"]))
	return {"limbs": rows, "bones": BONES.size()}
