extends SceneTree
## THE MOCAP SUIT, DRIVEN WITH NO PHONE ON ANYBODY'S ARM. Phase 18c.
##
## All three files are pure — `imu_stream.gd` takes a Quaternion and an integer,
## `suit_solver.gd` takes orientations and instants, `vmc_out.gd`'s encoders are
## static — so a whole body can be built here out of arithmetic and be exactly
## as real as a person in a room full of taped-on handsets.
##
## What is asserted, in order:
##   1. THE ORIENTATION IN FOUR BYTES — smallest-three there and back, to inside
##      a fifth of a degree, over rotations chosen to land on every dropped
##      component,
##   2. THE FRAME — round trip, byte for byte, and every one of the five ways a
##      malformed one is refused,
##   3. THE BUDGET — 62 bytes a frame, and the whole stream under 2 kB/s with
##      base64 and the envelope counted in,
##   4. THE SOLVER — a known limb rotation gives a known bone pose, the
##      calibration cancels an arbitrary strap angle, and an unmeasured bone is
##      rigid with its parent,
##   5. THE CLOCK — a peer's stamps land on our clock through the offset, and a
##      limb that is stale on OUR clock is refused even though it is fresh on
##      its own,
##   6. THE REFUSALS, IN WORDS — no hips, no T-pose, gone quiet, wrong peer, no
##      clock road,
##   7. THE PACKET — a real bundle decoded back to bone, position and quaternion
##      by a reader written from `ix64-havata`'s parser, not from ours.
## Prints === ALL PASS === or fails.

const Imu = preload("res://scripts/logic/body/imu_stream.gd")
const Suit = preload("res://scripts/logic/body/suit_solver.gd")
const Vmc = preload("res://scripts/logic/body/vmc_out.gd")

## A round nanosecond to start every bench on, so a printed stamp is readable.
const T0 := 1_700_000_000_000_000

var _fails := 0
const MIN_CHECKS := 46
var _checks := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)


func _initialize() -> void:
	_the_orientation_in_four_bytes()
	_the_frame()
	_the_budget()
	_the_solver()
	_the_clock()
	_the_refusals()
	_the_packet()

	print("\nchecks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	else:
		printerr("=== ", _fails, " FAILED ===")
	quit(1 if _fails > 0 else 0)


## The angle between two rotations, in degrees — the only honest way to compare
## quaternions, since q and -q are the same rotation and a component-by-
## component diff would call them opposites.
func _angle_deg(a: Quaternion, b: Quaternion) -> float:
	var d: float = absf(a.normalized().dot(b.normalized()))
	return rad_to_deg(2.0 * acos(clampf(d, -1.0, 1.0)))


# ── 1. the orientation in four bytes ─────────────────────────────────────────

func _the_orientation_in_four_bytes() -> void:
	print("\n-- smallest-three: a rotation in 32 bits, and what it costs --")
	var worst := 0.0
	var seen := {}
	# Rotations chosen so that each of the four components in turn is the largest
	# and therefore the dropped one — an encoder that only ever drops `w` would
	# pass a lazier bench and fail on a raised arm.
	var axes := [Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1),
		Vector3(1, 1, 0).normalized(), Vector3(1, 1, 1).normalized()]
	for ax: Vector3 in axes:
		for deg in [0, 17, 90, 137, 179, 250, 350]:
			var q := Quaternion(ax, deg_to_rad(float(deg)))
			var bits := Imu.pack_quat(q)
			seen[(bits >> 30) & 0x3] = true
			worst = maxf(worst, _angle_deg(q, Imu.unpack_quat(bits)))
	_check(seen.size() == 4,
		"across 35 rotations every one of the four components gets dropped in "
		+ "turn - the index bits are real")
	_check(worst < 0.2,
		("AND THE ROTATION SURVIVES TO INSIDE 0.2 DEGREES (worst %.3f) - a "
		+ "twentieth of the slop in a phone taped to a sleeve") % worst)

	var ident := Imu.unpack_quat(Imu.pack_quat(Quaternion.IDENTITY))
	# EXACTLY, not approximately. See [QUANT_ZERO]: identity is what every T-pose
	# calibration records and what every unmoved limb reports, and a quantizer
	# with no code for zero would make a body standing perfectly still tremble
	# 0.14 degrees on every limb at once, forever.
	_check(ident == Quaternion.IDENTITY,
		"IDENTITY SURVIVES BIT FOR BIT - zero has its own code, so a body "
		+ "standing still does not tremble")
	_check(ident.is_normalized(),
		"and every decoded rotation comes back ON the unit sphere, so a chain of "
		+ "compositions cannot drift off it")

	# q and -q are one rotation, and the encoder normalizes the sign by choosing
	# the dropped component positive. Both must decode to the same pose.
	var q2 := Quaternion(Vector3(0, 1, 0), deg_to_rad(120.0))
	var neg := Quaternion(-q2.x, -q2.y, -q2.z, -q2.w)
	_check(_angle_deg(Imu.unpack_quat(Imu.pack_quat(q2)),
			Imu.unpack_quat(Imu.pack_quat(neg))) < 0.01,
		"q and -q are the same rotation and encode to the same pose - the sign "
		+ "is what pays for the fourth component")


# ── 2. the frame ─────────────────────────────────────────────────────────────

## Ten samples of one limb, 20 ms apart, sweeping an axis so no two are equal.
func _samples(t0: int, n: int = Imu.FRAME_SAMPLES) -> Array:
	var out: Array = []
	for i in n:
		out.append({
			"t_ns": t0 + i * 20_000_000,
			"q": Quaternion(Vector3(0, 0, 1), deg_to_rad(float(i) * 7.0)),
		})
	return out


func _the_frame() -> void:
	print("\n-- one frame of a forearm, there and back --")
	var src := _samples(T0)
	var v := Imu.pack_frame_verdict("l_lower_arm", src)
	var buf: PackedByteArray = v["bytes"]
	_check(int(v["kept"]) == 10 and int(v["dropped"]) == 0,
		"ten samples in, ten kept, none dropped")
	_check(buf.size() == 62, "and the frame is 62 bytes (got %d)" % buf.size())

	var back := Imu.unpack_frame(buf)
	_check(bool(back["ok"]), "it unpacks")
	_check(String(back["limb"]) == "l_lower_arm",
		"...as the LEFT FOREARM - the limb tag survives as one byte")
	var rows: Array = back["samples"]
	_check(rows.size() == 10, "with all ten samples")
	var worst_t := 0
	var worst_q := 0.0
	for i in 10:
		worst_t = maxi(worst_t, absi(int((rows[i] as Dictionary)["t_ns"])
			- int((src[i] as Dictionary)["t_ns"])))
		worst_q = maxf(worst_q, _angle_deg((rows[i] as Dictionary)["q"],
			(src[i] as Dictionary)["q"]))
	_check(worst_t == 0,
		"EVERY STAMP IS EXACT - the base is carried whole and the deltas are "
		+ "whole milliseconds, so nothing is rounded onto a time it did not have")
	_check(worst_q < 0.2, "and every orientation inside 0.2 deg (worst %.3f)" % worst_q)

	# A SAMPLE THAT OUTRAN ITS OWN BASE STAMP IS DROPPED, NOT FOLDED. 300 ms past
	# the base does not fit in the delta byte, and the honest answer is nine
	# samples rather than ten with one at the wrong instant.
	var stalled := _samples(T0)
	(stalled[9] as Dictionary)["t_ns"] = T0 + 300_000_000
	var sv := Imu.pack_frame_verdict("l_lower_arm", stalled)
	_check(int(sv["dropped"]) == 1 and int(sv["kept"]) == 9,
		"a sample 300 ms past the base is DROPPED - a delta byte holds 255 ms and "
		+ "a stamp that does not fit is not given a nearby one")
	_check((sv["bytes"] as PackedByteArray).size() == 57,
		"and the frame shrinks to match, so the header's count is never a lie")

	# ── the five refusals of a malformed frame ─────────────────────────────
	_check(Imu.pack_frame("l_elbow", src).is_empty(),
		"there is no limb called 'l_elbow' to strap anything to")
	_check(Imu.pack_frame("hips", []).is_empty(), "a frame of no samples is none")
	_check(Imu.pack_frame("hips", _samples(T0, 11)).is_empty(),
		"eleven samples is past the budget and is refused whole")

	_check(not bool(Imu.unpack_frame(PackedByteArray([1, 2, 3]))["ok"]),
		"three bytes is not a frame header")
	var bad := buf.duplicate()
	bad[0] = 0x5A
	_check(String(Imu.unpack_frame(bad)["why"]) == "this is not an IMU frame",
		"a wrong magic says exactly that, rather than decoding garbage")
	bad = buf.duplicate()
	bad[1] = 9
	_check(String(Imu.unpack_frame(bad)["why"]).contains("different build"),
		"A VERSION FROM ANOTHER BUILD IS NAMED AS SUCH - which is the sentence "
		+ "that sends somebody to the right phone")
	bad = buf.duplicate()
	bad[2] = 99
	_check(not bool(Imu.unpack_frame(bad)["ok"]), "a limb tag past the table is refused")
	bad = buf.duplicate()
	bad[3] = 7
	_check(not bool(Imu.unpack_frame(bad)["ok"]),
		"and a count that disagrees with the length is refused rather than "
		+ "read short")

	# ── the mesh body ───────────────────────────────────────────────────────
	var body := Imu.make_imu("abcdef01:9abcdef", buf)
	var got := Imu.imu_of(body)
	_check(String(got.get("id", "")) == "abcdef01:9abcdef",
		"the mesh body names WHOSE clock the stamps inside are on")
	_check((got["frame"] as PackedByteArray) == buf,
		"and the frame survives base64 byte for byte")
	_check(Imu.imu_of({"nonsense": 1}).is_empty() and Imu.imu_of("x").is_empty(),
		"junk reads as absence, never as a limb at the origin")
	_check(Imu.IMU_TTL == 1,
		"IMU EVENTS GO ONE HOP. Five a second per phone at the mesh's default "
		+ "ttl of 3 would spend the room's whole radio relaying a body only the "
		+ "room can use")


# ── 3. the budget ────────────────────────────────────────────────────────────

func _the_budget() -> void:
	print("\n-- the 2 kB/s the ROADMAP allowed, counted out --")
	_check(Imu.frame_bytes(Imu.FRAME_SAMPLES)
			== Imu.HEADER_BYTES + Imu.FRAME_SAMPLES * Imu.BYTES_PER_SAMPLE,
		"a frame is its header plus five bytes a sample")
	var per_s := Imu.stream_bytes_per_s()
	print("   50 Hz, 10 to a frame -> %d B/s (budget %d)"
		% [per_s, Imu.BUDGET_BYTES_PER_S])
	_check(per_s <= Imu.BUDGET_BYTES_PER_S,
		("THE WHOLE STREAM IS %d B/s, base64 and envelope counted in - under the "
		+ "2 kB/s the swarm table allowed") % per_s)

	# THE POINT OF BATCHING, MEASURED. One sample per event pays the envelope
	# fifty times a second and blows the budget by an order of magnitude — which
	# is why FRAME_SAMPLES is the only knob that matters.
	var unbatched := Imu.stream_bytes_per_s(Imu.RATE_HZ, 1)
	_check(unbatched > 8 * Imu.BUDGET_BYTES_PER_S,
		("one sample per event would cost %d B/s - FOUR FIFTHS OF THIS STREAM IS "
		+ "POSTAGE, and the batching is the only thing paying for it") % unbatched)
	_check(Imu.stream_bytes_per_s(50, 0) == 0,
		"and a frame of zero samples is zero bytes rather than a division")


# ── 4. the solver ────────────────────────────────────────────────────────────

func _wear(suit: Suit, limb: String, rest: Quaternion = Quaternion.IDENTITY) -> void:
	suit.assign(limb, Suit.OURS)
	suit.calibrate(limb, rest)


func _the_solver() -> void:
	print("\n-- a known rotation on one arm gives a known elbow --")
	var suit := Suit.new()
	_wear(suit, "hips")
	_wear(suit, "l_upper_arm")
	suit.feed_local("hips", Quaternion.IDENTITY, T0)
	# NINETY DEGREES ABOUT Z takes the T-pose's +X arm and points it at +Y: the
	# arm goes straight up. Every number below follows from the table's own
	# lengths and can be checked on paper.
	var up := Quaternion(Vector3(0, 0, 1), deg_to_rad(90.0))
	suit.feed_local("l_upper_arm", up, T0)

	var r := suit.solve(T0)
	_check(bool(r["ok"]), "two phones, both calibrated, both fresh: a body")
	var bones: Dictionary = r["bones"]
	_check(bones.size() == Suit.BONES.size(),
		"and every one of the %d bones is placed" % Suit.BONES.size())

	var hips: Dictionary = bones["Hips"]
	_check((hips["pos"] as Vector3).is_equal_approx(Vector3(0, 0.90, 0)),
		"the hips sit at the table's own 0.90 m and nowhere else")
	var chest: Dictionary = bones["Chest"]
	_check((chest["pos"] as Vector3).is_equal_approx(Vector3(0, 1.15, 0)),
		"the chest is 0.90 + 0.10 + 0.15 up the unbent spine")
	var sh: Dictionary = bones["LeftUpperArm"]
	_check((sh["pos"] as Vector3).is_equal_approx(Vector3(0.15, 1.25, 0)),
		"the left shoulder is out and up from the chest")
	# THE ANSWER THE WHOLE FILE IS FOR: the elbow is 0.28 m ABOVE the shoulder,
	# not beside it, because the measured rotation turned the bone.
	var el: Dictionary = bones["LeftLowerArm"]
	_check((el["pos"] as Vector3).is_equal_approx(Vector3(0.15, 1.53, 0)),
		"AND THE ELBOW IS 0.28 m ABOVE THE SHOULDER - the arm is up, by forward "
		+ "kinematics through a bone length that cannot drift")
	_check(_angle_deg(sh["rot"], up) < 0.01,
		"the upper arm's LOCAL rotation is the measured one, because its parent "
		+ "did not turn")

	# AN UNMEASURED BONE IS RIGID WITH ITS PARENT — not floppy, not guessed.
	_check(_angle_deg(el["rot"], Quaternion.IDENTITY) < 0.01,
		"the forearm has no phone on it, so it is RIGID with the upper arm: its "
		+ "local rotation is identity and nothing was invented for it")
	var hand: Dictionary = bones["LeftHand"]
	_check((hand["pos"] as Vector3).is_equal_approx(Vector3(0.15, 1.78, 0)),
		"and the hand rides on out along the same straight arm")

	# THE CALIBRATION CANCELS THE TAPE. The same person in the same pose, with
	# the phone stuck on at a ridiculous angle, must produce the same skeleton.
	var strap := Quaternion(Vector3(1, 1, 1).normalized(), deg_to_rad(200.0))
	var twisted := Suit.new()
	_wear(twisted, "hips")
	twisted.assign("l_upper_arm", Suit.OURS)
	twisted.calibrate("l_upper_arm", strap)
	twisted.feed_local("hips", Quaternion.IDENTITY, T0)
	twisted.feed_local("l_upper_arm", up * strap, T0)
	var t2: Dictionary = twisted.solve(T0)
	_check(bool(t2["ok"]), "a phone taped on crooked still solves")
	var el2: Dictionary = (t2["bones"] as Dictionary)["LeftLowerArm"]
	_check((el2["pos"] as Vector3).is_equal_approx(Vector3(0.15, 1.53, 0)),
		"TO THE SAME ELBOW, TO THE MILLIMETRE - the T-pose is what the tape angle "
		+ "is measured against, so nobody has to tape it the same way twice")

	# A BODY WITH ONLY HIPS IS A BODY. Not a refusal — a coarser person.
	var lonely := Suit.new()
	_wear(lonely, "hips")
	lonely.feed_local("hips", Quaternion.IDENTITY, T0)
	var lr := lonely.solve(T0)
	_check(bool(lr["ok"]) and (lr["live"] as Array).size() == 1,
		"ONE PHONE IS ALREADY A SUIT - the unstrapped limbs follow rigidly and "
		+ "the drawer decides how fine the body is, not this file")

	# The two tables must agree about what a limb is called.
	var unknown := 0
	for b: Dictionary in Suit.BONES:
		if String(b["limb"]) != "" and not Imu.LIMB_TAGS.has(String(b["limb"])):
			unknown += 1
	_check(unknown == 0,
		"every limb the skeleton names is one the wire can carry - the two "
		+ "tables are pinned to each other")


# ── 5. the clock ─────────────────────────────────────────────────────────────

func _the_clock() -> void:
	print("\n-- a peer's stamps, landed on our clock --")
	var suit := Suit.new()
	_wear(suit, "hips")
	suit.feed_local("hips", Quaternion.IDENTITY, T0)
	suit.assign("l_lower_arm", "peerB")
	suit.calibrate("l_lower_arm", Quaternion.IDENTITY)

	# PEER B'S CLOCK RUNS 50 ms AHEAD OF OURS, which is what
	# `clock_graph.via_offset_ms(me, peerB)` would have said. So a sample it
	# stamps at T means T - 50 ms here, and that subtraction is the ONE
	# conversion in the whole build.
	_check(suit.set_clock("peerB", 50.0), "the measured offset is handed in, "
		+ "not recomputed - the graph search and its jitter budget stay in "
		+ "clock_graph")
	var peer_t := T0 + 50_000_000
	var f := suit.feed_frame("peerB", "l_lower_arm",
		[{"t_ns": peer_t, "q": Quaternion.IDENTITY}])
	_check(bool(f["ok"]), "and its frame is taken")

	# THE PROOF IS IN THE STALENESS. That sample is stamped T0 + 50 ms on the
	# peer's clock, which is T0 exactly on ours. At T0 + 200 ms it is 200 ms old
	# and fine; at T0 + 300 ms it is past the gate. If the offset had NOT been
	# applied it would read 150 ms and 250 ms and the second one would pass.
	_check(bool(suit.solve(T0 + 200_000_000)["ok"]),
		"200 ms later the arm is still fresh")
	var late := suit.solve(T0 + 300_000_000)
	_check(not bool(late["ok"]),
		"AT 300 ms IT IS NOT - and it would have read 250 ms and squeaked through "
		+ "if the peer's 50 ms had never been subtracted")
	_check(String(late["why"]).contains("went quiet"),
		"...and the refusal says the phone went quiet, which is a thing to go "
		+ "and look at")

	# A stamp older than one already held does not walk the arm backwards.
	suit.feed_frame("peerB", "l_lower_arm",
		[{"t_ns": peer_t - 100_000_000, "q": Quaternion(Vector3(1, 0, 0), 1.0)}])
	var rows: Array = suit.state(T0)["limbs"]
	var arm: Dictionary = rows[0] if String(rows[0]["limb"]) == "l_lower_arm" else rows[1]
	_check(int(arm["age_ms"]) == 0,
		"a straggler that took two hops to arrive does not replace a newer angle")


# ── 6. the refusals, in words ────────────────────────────────────────────────

func _the_refusals() -> void:
	print("\n-- what it says when it will not answer --")

	var no_hips := Suit.new()
	_wear(no_hips, "l_upper_arm")
	no_hips.feed_local("l_upper_arm", Quaternion.IDENTITY, T0)
	var a := no_hips.solve(T0)
	_check(not bool(a["ok"]) and String(a["why"]).contains("no phone is strapped to the hips"),
		"NO HIPS: \"%s\"" % String(a["why"]))

	var uncal := Suit.new()
	_wear(uncal, "hips")
	uncal.feed_local("hips", Quaternion.IDENTITY, T0)
	uncal.assign("r_upper_leg", Suit.OURS)
	uncal.feed_local("r_upper_leg", Quaternion.IDENTITY, T0)
	var b := uncal.solve(T0)
	_check(not bool(b["ok"]) and String(b["why"]).contains("never seen a T-pose"),
		"NEVER CALIBRATED: \"%s\"" % String(b["why"]))
	_check(not uncal.is_calibrated("r_upper_leg"),
		"...and the limb says so itself, so a deck can put the T-pose button "
		+ "beside the right leg")

	var silent := Suit.new()
	_wear(silent, "hips")
	var c := silent.solve(T0)
	_check(not bool(c["ok"]) and String(c["why"]).contains("has not said anything"),
		"NOTHING HEARD YET: \"%s\"" % String(c["why"]))

	var suit := Suit.new()
	_wear(suit, "hips")
	suit.set_clock("peerB", 0.0)
	var d := suit.feed_frame("peerB", "l_lower_arm",
		[{"t_ns": T0, "q": Quaternion.IDENTITY}])
	_check(not bool(d["ok"]) and String(d["why"]).contains("nobody's"),
		"A LIMB NOBODY IS WEARING: \"%s\"" % String(d["why"]))

	suit.assign("l_lower_arm", "peerC")
	var e := suit.feed_frame("peerC", "l_lower_arm",
		[{"t_ns": T0, "q": Quaternion.IDENTITY}])
	_check(not bool(e["ok"]) and String(e["why"]).contains("no clock together"),
		"NO CLOCK ROAD: \"%s\"" % String(e["why"]))
	_check(not suit.assign("l_ear", "peerC"),
		"and a limb that is not on the wire's table cannot be strapped at all")


# ── 7. the packet ────────────────────────────────────────────────────────────

## A READER WRITTEN FROM THE CONSUMER'S PARSER, NOT FROM OURS. This mirrors
## `ix64-havata/scripts/producers/vmc_producer.gd`'s `_read_string`, `_read_int`
## and `_read_float` — big-endian, four-byte-aligned — so what it decodes is
## what that file will decode. An encoder checked against its own decoder would
## agree with itself about anything.
func _decode(data: PackedByteArray) -> Array:
	var out: Array = []
	_decode_element(data, 0, data.size(), out)
	return out


func _decode_element(data: PackedByteArray, from: int, to: int, out: Array) -> void:
	var head := _read_string(data, from, to)
	if head.is_empty():
		return
	var name: String = head[0]
	var pos: int = head[1]
	if name == "#bundle":
		pos += 8
		while pos + 4 <= to:
			var size := _read_int(data, pos)
			pos += 4
			if size <= 0 or pos + size > to:
				return
			_decode_element(data, pos, pos + size, out)
			pos += size
		return
	var tag_read := _read_string(data, pos, to)
	if tag_read.is_empty():
		return
	var tags: String = tag_read[0]
	pos = tag_read[1]
	var args: Array = []
	for i in range(1, tags.length()):
		match tags[i]:
			"f":
				args.append(_read_float(data, pos))
				pos += 4
			"i":
				args.append(_read_int(data, pos))
				pos += 4
			"s":
				var s := _read_string(data, pos, to)
				if s.is_empty():
					return
				args.append(s[0])
				pos = s[1]
			_:
				return
	out.append([name, args, tags])


func _read_string(data: PackedByteArray, from: int, to: int) -> Array:
	var i := from
	while i < to and data[i] != 0:
		i += 1
	if i >= to:
		return []
	var s := data.slice(from, i).get_string_from_utf8()
	var next := from + (((i - from) >> 2) + 1) * 4
	if next > to:
		return []
	return [s, next]


func _read_int(data: PackedByteArray, at: int) -> int:
	return (data[at] << 24) | (data[at + 1] << 16) | (data[at + 2] << 8) | data[at + 3]


func _read_float(data: PackedByteArray, at: int) -> float:
	var be := PackedByteArray([data[at + 3], data[at + 2], data[at + 1], data[at]])
	return be.decode_float(0)


func _the_packet() -> void:
	print("\n-- the bundle, decoded by the consumer's own arithmetic --")

	# THE PADDING RULE, ON ITS OWN, because it is the one that fails silently.
	var pad := PackedByteArray()
	Vmc.put_string(pad, "Hips")
	_check(pad.size() == 8,
		"a FOUR-character string is EIGHT bytes - the terminator may not be "
		+ "optimised away, and a receiver that reads type tags out of a bone "
		+ "name drops the whole packet without a word")
	pad = PackedByteArray()
	Vmc.put_string(pad, "#bundle")
	_check(pad.size() == 8, "and a seven-character one is eight too")

	var be := PackedByteArray()
	Vmc.put_i32(be, 1)
	_check(be == PackedByteArray([0, 0, 0, 1]),
		"an int32 goes out BIG-ENDIAN, which is the opposite of everything else "
		+ "in this build")

	# A whole solved body, encoded and read back.
	var suit := Suit.new()
	_wear(suit, "hips")
	_wear(suit, "l_upper_arm")
	suit.feed_local("hips", Quaternion.IDENTITY, T0)
	var up := Quaternion(Vector3(0, 0, 1), deg_to_rad(90.0))
	suit.feed_local("l_upper_arm", up, T0)
	var solved := suit.solve(T0)
	var order := Vmc.order_from(Suit.BONES)
	var packet := Vmc.frame(solved["bones"], order)

	_check(packet.size() <= Vmc.MAX_PACKET,
		("a whole %d-bone body is %d bytes - ONE datagram, unfragmented, because "
		+ "a fragmented VMC frame is a frame the receiver drops whole")
		% [order.size(), packet.size()])

	var msgs := _decode(packet)
	_check(msgs.size() == order.size(),
		"the consumer's parser finds all %d bone messages in the bundle"
		% order.size())
	var addrs_ok := true
	var tags_ok := true
	for m: Array in msgs:
		if String(m[0]) != Vmc.ADDR_BONE:
			addrs_ok = false
		if String(m[2]) != ",sfffffff":
			tags_ok = false
	_check(addrs_ok, "every one of them is /VMC/Ext/Bone/Pos")
	_check(tags_ok,
		"with the type tags ,sfffffff - a string and seven floats, which is the "
		+ "shape vmc_producer._dispatch demands before it will pass an entry on")

	# ORDER IS TOPOLOGICAL ON THE WIRE, because the addon walks relative poses
	# into absolute ones and a child ahead of its parent composes against a stale
	# frame.
	var first: Array = msgs[0]
	_check(String((first[1] as Array)[0]) == "Hips",
		"and the HIPS COME FIRST - parents before children, so the receiver's "
		+ "relative-to-absolute walk never meets a child it has no parent for")

	# THE NUMBERS THEMSELVES, off the elbow, decoded from big-endian float32.
	var elbow: Array = []
	for m: Array in msgs:
		if String((m[1] as Array)[0]) == "LeftLowerArm":
			elbow = m[1] as Array
	_check(not elbow.is_empty(), "the left forearm is in the packet")
	var p := Vector3(float(elbow[1]), float(elbow[2]), float(elbow[3]))
	_check(p.distance_to(Vector3(0.15, 1.53, 0.0)) < 1e-5,
		("ITS POSITION DECODES BACK TO THE SOLVED ELBOW (%.3f, %.3f, %.3f) - the "
		+ "arm this suite raised in section 4 is the arm on the wire")
		% [p.x, p.y, p.z])
	var q := Quaternion(float(elbow[4]), float(elbow[5]), float(elbow[6]),
		float(elbow[7]))
	_check(_angle_deg(q, Quaternion.IDENTITY) < 0.01,
		"and its rotation decodes to identity with W LAST, which is VMC's "
		+ "argument order and not a Godot constructor's")

	var shoulder: Array = []
	for m: Array in msgs:
		if String((m[1] as Array)[0]) == "LeftUpperArm":
			shoulder = m[1] as Array
	var sq := Quaternion(float(shoulder[4]), float(shoulder[5]),
		float(shoulder[6]), float(shoulder[7]))
	_check(_angle_deg(sq, up) < 0.01,
		"the shoulder carries the 90 degrees that raised the arm, unmangled by "
		+ "the byte order")

	# The aliveness ping, and the two refusals of the socket half.
	var ok := _decode(Vmc.ok_message())
	_check(ok.size() == 1 and String((ok[0] as Array)[0]) == Vmc.ADDR_OK,
		"/VMC/Ext/OK encodes as its own message, for a sender that is between "
		+ "takes and still there")
	var out := Vmc.new()
	_check(not out.send(packet),
		"a sender with no socket open sends nothing rather than pretending")
	_check(Vmc.frame({}, order).is_empty(),
		"and an empty body is an empty packet - never a bundle with no bones in "
		+ "it for the receiver to time out on")
