extends RefCounted
## ONE PHONE'S ORIENTATION, FRAMED FOR THE MESH — Phase 18c, the wire half.
##
## A phone taped to a forearm has one useful thing to say and it says it fifty
## times a second: WHICH WAY THIS LIMB IS POINTING, RIGHT NOW, ON A CLOCK THE
## ROOM SHARES. This file is the framing of that sentence into bytes and back.
## It solves nothing and draws nothing — `suit_solver.gd` is downstream of it,
## `vmc_out.gd` is downstream of that.
##
## PURE. No sensor call, no clock call, no
## socket: a sample arrives as a Quaternion and an integer, and a frame leaves
## as a PackedByteArray. That is what lets the whole wire be proven headless in
## `tests/mocap_smoke.gd` against samples generated from arithmetic, with no
## phone on anybody's arm.
##
## ═══ THE BUDGET, COUNTED RATHER THAN HOPED ══════════════════════════════════
##
## The ROADMAP allows this workload "IMU streams at ~2 kB/s per phone". That is
## not a lot, and the arithmetic below is the whole reason the format looks the
## way it does. Every line of it is a subtraction from 2000.
##
##   SAMPLE RATE.  [RATE_HZ] = 50. A limb swings at a few hertz — a fast punch
##   is maybe 8 Hz of joint angle — so 50 Hz is six times Nyquist on the fastest
##   thing a body does, and the platform's fused rotation vector at
##   SENSOR_DELAY_GAME lands near it anyway. 100 Hz would double every number
##   below and buy motion nobody can see.
##
##   BYTES PER SAMPLE.  5, and here is where they go:
##     * the orientation: 4 bytes. NOT 16. See [pack_quat] — smallest-three, the
##       trick every networked game engine uses, which drops the largest of the
##       four components (recoverable from the unit norm), keeps its index in
##       2 bits and the other three in 10 bits each. 32 bits, total, for a
##       rotation good to about 0.16 degrees.
##     * the stamp: 1 byte, as a millisecond DELTA from the frame's base stamp.
##       At 50 Hz a delta is 20 ms and a byte holds 255, so a frame can stretch a
##       quarter of a second before a delta stops fitting — and a sample whose
##       delta does not fit is DROPPED, out loud, rather than folded onto a lie.
##
##   FRAME SIZE.  [FRAME_SAMPLES] = 10, so a frame is 200 ms of one limb and
##   there are 5 frames per second. Header is [HEADER_BYTES] = 12 (magic,
##   version, limb tag, count, and one full 8-byte base stamp), so
##
##       12 + 10 x 5  =  62 bytes per frame
##       62 x 5       = 310 bytes per second of actual motion
##
##   AND THEN THE MESH TAXES IT TWICE. The body of a mesh event is JSON, which
##   cannot carry raw bytes, so the frame travels base64 — 4 bytes of text for
##   every 3 of payload, 310 -> 413 B/s. And every event carries the envelope's
##   own routing, which `clock_graph.gd` measured generously at
##   [ENVELOPE_BYTES] = 320:
##
##       5 x 320  = 1600 B/s of ENVELOPE
##         413    =  413 B/s of MOTION
##                 ─────────
##                  2013 B/s
##
##   READ THAT COLUMN AGAIN, BECAUSE IT IS THE DESIGN. Four fifths of this
##   stream is postage. The motion itself is a rounding error, and that is
##   exactly why frames are 200 ms long instead of 20: sending one sample per
##   event would cost 50 x 320 = 16 kB/s of envelope to carry 250 bytes of
##   truth. The batching is not a compression trick, it is the ONLY lever that
##   matters, and [FRAME_SAMPLES] is the knob it is spelled on.
##
##   WHAT IS DROPPED TO STAY UNDER, stated plainly so nobody adds it back by
##   accident:
##     * POSITION. Never sent, at any rate, in any form. See `suit_solver.gd`'s
##       refusal to double-integrate — there is no position in an IMU to send.
##     * LINEAR ACCELERATION and ANGULAR RATE. The raw vectors are 12 bytes each
##       and would quadruple the payload to feed a filter this build does not
##       run. The platform already fused them into the rotation we do send.
##     * ANY RATE ABOVE 50 Hz, and any orientation precision past ten bits.
##     * ACCURACY / CALIBRATION FLAGS per sample. They belong to the LIMB, not to
##       the sample, and a limb-level fact does not deserve 50 copies a second.
## ═══════════════════════════════════════════════════════════════════════════
##
## WHERE THE SAMPLES COME FROM, AND WHY NO PLUGIN GREW A VERSION FOR THIS.
## Godot 4 already exposes the handset's sensors to GDScript directly —
## `Input.get_gyroscope()`, `get_accelerometer()`, `get_magnetometer()`,
## `get_gravity()` — with no plugin between. `android_plugin/ixloc` does own a
## SensorManager and a fused TYPE_ROTATION_VECTOR, but everything it learns from
## it crosses the JNI boundary as a SCALAR AZIMUTH (`heading_changed`, one
## double) plus a posture string, because a compass dial is all it was ever
## asked for. Adding a quaternion signal beside it would be a second path to a
## sensor the engine already hands us, bought with a `PLUGIN_VERSION` bump and a
## rebuilt AAR. So `ixloc/1` is untouched, `scripts/social/geo.gd`'s `NEEDS` is
## untouched, and the caller composes the sample from `Input` itself.
##
## AND NO BROKER RESOURCE IS TAKEN. `scripts/broker.gd` arbitrates FRONT_LENS,
## BACK_LENS, MIC and SPEAKER — the four things on a handset that genuinely
## cannot be shared, because two holders would fight over one piece of hardware.
## An IMU is not one of them: it is a read-only sensor with no exclusive open, no
## mode, and no state a second reader could disturb, and Android hands the same
## rotation vector to every listener at once. Inventing an IMU resource would add
## a lock with nothing on the other side of it, and a reader that could be
## REFUSED for no physical reason. Mocap therefore takes nothing and can run
## while the camera is filming and the mic is chirping — which is precisely the
## arrangement a shoot wants.

## The limb a phone can be strapped to. THE ORDER IS THE WIRE ORDER: a tag
## travels as its index in this array, one byte, and inserting into the middle
## of this list would silently re-label every frame in flight. Append only.
##
## Eight tags, and the list is deliberately shorter than a skeleton. These are
## the segments whose orientation a body actually needs measured; everything
## else — the spine, the hands, the feet — follows rigidly from them in
## `suit_solver.gd`, because a drawer of old phones has six or seven phones in
## it, not twenty.
const LIMB_TAGS := [
	"hips",
	"head",
	"l_upper_arm", "l_lower_arm",
	"r_upper_arm", "r_lower_arm",
	"l_upper_leg", "l_lower_leg",
	"r_upper_leg", "r_lower_leg",
]

## The sample rate the budget above was counted at.
const RATE_HZ := 50
## Samples per frame — 200 ms of one limb. See the budget: this is the ONE knob
## that moves the total, because the envelope dominates the payload.
const FRAME_SAMPLES := 10
## magic(1) + version(1) + limb(1) + count(1) + base stamp(8)
const HEADER_BYTES := 12
const BYTES_PER_SAMPLE := 5
## What `clock_graph.gd` measured a mesh envelope at, reused here so the two
## budgets in this build are counted against the same number.
const ENVELOPE_BYTES := 320
## The ceiling the ROADMAP set, in bytes per second. Asserted in the suite
## against the arithmetic above, so the budget cannot rot into a comment.
const BUDGET_BYTES_PER_S := 2048

## 'I', for a stream that is not JSON and must not be mistaken for it by a
## reader that got the wrong body key.
const MAGIC := 0x49
const VERSION := 1

## THE WIRE KIND, and its own body key, the same shape every chirp kind has.
const KIND_IMU := "imu"

## ttl=1, AND IT IS THE LOWEST TTL IN THIS BUILD FOR A REASON. Five events a
## second per phone, times six phones, is thirty events a second; at the mesh's
## default ttl of 3 every one of them would be re-forwarded by every peer that
## heard it and the room would spend its whole radio on relaying a body nobody
## outside the room can use. The solver is IN the room by definition — it is one
## of the phones on the person — so one hop is the whole distance this needs to
## travel, and a phone that cannot hear a limb directly has no business solving
## for it.
const IMU_TTL := 1

## 1/sqrt(2) — the largest any of the three SMALLEST components of a unit
## quaternion can be, which is the range the ten bits are spent across.
const SMALLEST_MAX := 0.70710678118654752
## Ten bits, AND THEY ARE CENTRED ON ZERO RATHER THAN SPREAD EVENLY ACROSS THE
## RANGE. The obvious mapping — `u = round((v + 1)/2 * 1023)` — has no code that
## means exactly zero, because 1023 is odd and the midpoint 511.5 is not an
## integer. It sounds like a rounding detail and it is not: IDENTITY is the
## quaternion (0,0,0,1), it is the pose every T-pose calibration records and
## every unmoved limb reports, and under the even mapping it came back 0.14
## degrees off — a body that trembles very slightly while standing perfectly
## still, forever, on every limb at once.
##
## So zero gets its own code: `u = round(v * 511) + 512`, and 512 IS exactly
## zero. The cost is code 0 going unused (511 steps each side of centre instead
## of 511.5), the precision is unchanged at K/511 = 0.00138 per component, and
## the worst-case angular error stays about 0.16 degrees — an order of magnitude
## finer than the several degrees of slop in a phone taped to a sleeve, which is
## the error that actually limits this suit.
const QUANT_HALF := 511
const QUANT_ZERO := 512
const QUANT_MAX := 1023


## ── the orientation, in four bytes ───────────────────────────────────────────

## SMALLEST-THREE. A unit quaternion has three degrees of freedom, not four, and
## the fourth component is `sqrt(1 - a^2 - b^2 - c^2)` — so it is not sent. What
## IS sent is which one was dropped (2 bits) and the other three at ten bits
## apiece.
##
## THE SIGN IS FREE, and that is the other half of the trick: q and -q are the
## SAME rotation, so the quaternion is first negated if need be to make the
## dropped component positive, and the square root above never has to guess a
## sign it cannot recover.
static func pack_quat(q: Quaternion) -> int:
	var n := q.normalized()
	var c := [n.x, n.y, n.z, n.w]
	var idx := 0
	var big := -1.0
	for i in 4:
		var m: float = absf(float(c[i]))
		if m > big:
			big = m
			idx = i
	if float(c[idx]) < 0.0:
		for i in 4:
			c[i] = -float(c[i])
	var bits := idx << 30
	var shift := 20
	for i in 4:
		if i == idx:
			continue
		var v: float = clampf(float(c[i]) / SMALLEST_MAX, -1.0, 1.0)
		var u := int(round(v * float(QUANT_HALF))) + QUANT_ZERO
		bits |= clampi(u, 0, QUANT_MAX) << shift
		shift -= 10
	return bits


## The other way. Always returns a normalized quaternion — a decoder that hands
## back something slightly off the unit sphere would have every downstream
## composition drift a little further off it.
static func unpack_quat(bits: int) -> Quaternion:
	var idx := (bits >> 30) & 0x3
	var out := [0.0, 0.0, 0.0, 0.0]
	var shift := 20
	var sum := 0.0
	for i in 4:
		if i == idx:
			continue
		var u := (bits >> shift) & 0x3FF
		var v := float(u - QUANT_ZERO) / float(QUANT_HALF) * SMALLEST_MAX
		out[i] = v
		sum += v * v
		shift -= 10
	out[idx] = sqrt(maxf(0.0, 1.0 - sum))
	return Quaternion(float(out[0]), float(out[1]), float(out[2]),
		float(out[3])).normalized()


## ── the frame ────────────────────────────────────────────────────────────────

## WHAT ONE FRAME COSTS, for a panel and for the suite's budget assertion.
static func frame_bytes(samples: int) -> int:
	return HEADER_BYTES + samples * BYTES_PER_SAMPLE


## THE WHOLE STREAM'S COST, in bytes per second, base64 and envelope included.
## The number the ROADMAP's "~2 kB/s per phone" is checked against.
static func stream_bytes_per_s(rate_hz: int = RATE_HZ,
		per_frame: int = FRAME_SAMPLES) -> int:
	if per_frame <= 0:
		return 0
	var frames := float(rate_hz) / float(per_frame)
	# base64 is 4 characters per 3 bytes, rounded up to a multiple of 4.
	var b64 := int(ceil(float(frame_bytes(per_frame)) / 3.0)) * 4
	return int(round(frames * float(b64 + ENVELOPE_BYTES)))


## PACK ONE FRAME. `samples` is an Array of `{q: Quaternion, t_ns: int}`, oldest
## first; `limb` is one of [LIMB_TAGS].
##
## THE STAMPS ARE THE POINT OF THE WHOLE FILE. `t_ns` is the instant the sensor
## delivered that sample ON THIS PHONE'S MONOTONIC NANOSECOND CLOCK — the same
## base `chirp_clock.gd` stamps a window's first frame on, the same base
## `clock_graph.via_offset_ms` converts between. It is carried WHOLE and ONCE, as
## the frame's base, and the rest of the frame is deltas against it. A frame
## whose base stamp were dropped would be a frame of orientations belonging to
## no time at all, and a limb with no time cannot be composed with another limb —
## which is the entire difference between a mocap suit and six phones each
## drawing its own arm.
##
## Returns an empty array when the frame cannot be built honestly: an unknown
## limb, no samples, or more than [FRAME_SAMPLES]. Also returns `dropped`
## through [pack_frame_verdict] for a caller that wants to know.
static func pack_frame(limb: String, samples: Array) -> PackedByteArray:
	return pack_frame_verdict(limb, samples)["bytes"]


## The same, with the refusal and the drop count attached: `{bytes, kept,
## dropped, why}`. `pack_frame` is the one-line form for a caller that does not
## care; this one is for the panel and the suite.
static func pack_frame_verdict(limb: String, samples: Array) -> Dictionary:
	var out := {"bytes": PackedByteArray(), "kept": 0, "dropped": 0, "why": ""}
	var tag := LIMB_TAGS.find(limb)
	if tag < 0:
		out["why"] = "'%s' is not a limb anything can be strapped to" % limb
		return out
	if samples.is_empty():
		out["why"] = "a frame of no samples is not a frame"
		return out
	if samples.size() > FRAME_SAMPLES:
		out["why"] = ("%d samples in one frame - the budget is %d, and a longer "
			+ "frame is a stamp delta that stops fitting in a byte") \
			% [samples.size(), FRAME_SAMPLES]
		return out

	var base := int((samples[0] as Dictionary)["t_ns"])
	# THE DELTAS ARE DECIDED BEFORE ANY BYTE IS WRITTEN, because the count in the
	# header must equal the number of samples that survived. A sample more than
	# 255 ms past the base — a sensor that stalled, a frame assembled out of two
	# bursts — is DROPPED and counted, never folded onto the nearest millisecond
	# that fits. The house law on time: a thing whose instant we
	# cannot state does not get an approximate one.
	var kept: Array = []
	for s: Dictionary in samples:
		var d := (int(s["t_ns"]) - base) / 1_000_000
		if d < 0 or d > 255:
			out["dropped"] = int(out["dropped"]) + 1
			continue
		kept.append({"d": d, "q": s["q"]})
	if kept.is_empty():
		out["why"] = "every sample in this frame fell outside its own base stamp"
		return out

	var buf := PackedByteArray()
	buf.resize(frame_bytes(kept.size()))
	buf[0] = MAGIC
	buf[1] = VERSION
	buf[2] = tag
	buf[3] = kept.size()
	buf.encode_s64(4, base)
	var at := HEADER_BYTES
	for k: Dictionary in kept:
		buf[at] = int(k["d"])
		buf.encode_u32(at + 1, pack_quat(k["q"]))
		at += BYTES_PER_SAMPLE
	out["bytes"] = buf
	out["kept"] = kept.size()
	return out


## UNPACK ONE FRAME back into `{ok, limb, samples: [{q, t_ns}], why}`.
##
## DEFENSIVE ALL THE WAY DOWN, the way `clock_graph.unpack_edge` is: a frame off
## the mesh is a stranger's bytes, and the honest response to a malformed one is
## a refusal with a reason, never a partial body. A short buffer, a wrong magic,
## a version from a phone running last month's build, a limb tag past the end of
## the table, or a count that disagrees with the length — each of them is a
## different sentence, so a person reading a log knows which of the five it was.
static func unpack_frame(buf: PackedByteArray) -> Dictionary:
	var out := {"ok": false, "limb": "", "samples": [], "why": ""}
	if buf.size() < HEADER_BYTES:
		out["why"] = "%d bytes is shorter than a frame header" % buf.size()
		return out
	if buf[0] != MAGIC:
		out["why"] = "this is not an IMU frame"
		return out
	if buf[1] != VERSION:
		out["why"] = ("IMU frame version %d, and I speak %d - that phone is on a "
			+ "different build") % [buf[1], VERSION]
		return out
	var tag := int(buf[2])
	if tag < 0 or tag >= LIMB_TAGS.size():
		out["why"] = "limb tag %d is not one I know" % tag
		return out
	var count := int(buf[3])
	if count <= 0 or buf.size() != frame_bytes(count):
		out["why"] = ("the header claims %d samples and the frame is %d bytes, "
			+ "which is not the length that would be") % [count, buf.size()]
		return out
	var base := buf.decode_s64(4)
	var rows: Array = []
	var at := HEADER_BYTES
	for _i in count:
		rows.append({
			"t_ns": base + int(buf[at]) * 1_000_000,
			"q": unpack_quat(buf.decode_u32(at + 1)),
		})
		at += BYTES_PER_SAMPLE
	out["limb"] = String(LIMB_TAGS[tag])
	out["samples"] = rows
	out["ok"] = true
	return out


## ── the mesh body ────────────────────────────────────────────────────────────

## THE EVENT BODY, ready for `mesh_fabric.emit_event(KIND_IMU, body, IMU_TTL)`.
## `id` is the emitting phone's mesh id — the key `suit_solver` files the limb's
## clock under, so a solver knows WHOSE clock the stamps inside are on. base64
## because a mesh body is JSON and JSON has no bytes.
static func make_imu(id: String, frame: PackedByteArray) -> Dictionary:
	return {KIND_IMU: {"id": id, "f": Marshalls.raw_to_base64(frame)}}


## The other way. `{}` for anything that is not one, exactly as
## `clock_graph.graph_of` does — junk reads as absence and never as a body at
## the origin.
static func imu_of(body: Variant) -> Dictionary:
	if not (body is Dictionary):
		return {}
	var d: Variant = (body as Dictionary).get(KIND_IMU, null)
	if not (d is Dictionary):
		return {}
	var g := d as Dictionary
	var id := String(g.get("id", ""))
	var b64 := String(g.get("f", ""))
	if id == "" or b64 == "":
		return {}
	var raw := Marshalls.base64_to_raw(b64)
	if raw.is_empty():
		return {}
	return {"id": id, "frame": raw}
