class_name RigPlan
extends RefCounted
## THE RING — where each phone should stand, and how to tell it is standing
## there, using only sensors every handset already has running.
##
## ── WHAT THIS IS FOR ────────────────────────────────────────────────────────
##
## A 4DGS reconstruction wants its cameras spread evenly around the subject and
## roughly level with each other. Four phones on stands, placed by eye, are
## none of those things: two of them end up nearly co-located, one is aimed a
## little high, and the solver spends its whole budget discovering a baseline
## nobody meant to give it. The fix is not more compute, it is thirty seconds of
## walking about with the phone telling you which way to turn.
##
## ── SENSOR-ONLY, AND DELIBERATELY NOT AR ────────────────────────────────────
##
## No plane detection, no camera frames, no ARCore, no new permission and no new
## dependency. A COMPASS and GRAVITY are enough to say "you are 34 degrees round
## from where you should be and aiming six degrees too high", and those two are
## already running for the radar and for the sidecar's own orientation prior.
## The one thing this cannot give a person is their DISTANCE from the centre —
## no sensor on a handset knows that — so the radius is a number the host types
## and the people carry a tape measure or pace it out. Saying so is better than
## inventing a number that reads like a measurement.
##
## ── PURE, LIKE EVERYTHING ELSE IN THIS DIRECTORY ────────────────────────────
##
## Static functions of plain numbers. No node, no sensor, no clock, no signal —
## the seam reads the compass and the gravity vector and hands them in, exactly
## as `cam_session.gd` is handed its clock. `tests/hexcam_smoke.gd` greps for it.

## ── THE RIG NOBODY OWNS ─────────────────────────────────────────────────────
##
## THE THREE RINGS BELOW WERE WRITTEN FOR A ROOM WITH FOUR PHONES IN IT, and
## that room does not exist. The person shooting this owns TWO handsets — a Fold
## and an A22 — and will perhaps one day own three. A ring of six that is filled
## by six phones is not a plan, it is a shopping list, and a guide whose only
## offer is "find four more phones" is a guide that never runs.
##
## So the ring stays, and the way it is FILLED changes. The marks round a circle
## are still N; what is no longer assumed is that N phones stand on them at once.
## Two phones and several passes cover the same N marks — one LEG at a time —
## and the take that comes out is several sub-takes that share a PLACE rather
## than one sub-take that shares an INSTANT.
##
## TWO WAYS TO DO THAT, and they are the same arithmetic wearing two faces:
##
##   SWEEP — the phones move, the subject holds still. Leg 0 puts the two
##           handsets on marks 0 and 1; leg 1 on marks 2 and 3; and so on round.
##           For a statue, a chair, a room, a person who can hold a pose.
##
##   SPIN  — the phones hold still, the subject turns on a marked spot. The two
##           handsets are placed ONCE, on marks 0 and 1, and between legs the
##           person on the spot turns by however much of the circle those two
##           marks just covered. For a body that cannot be asked to freeze but
##           can be asked to rotate — and it is the only one of the two that a
##           single tripod pair can shoot without anybody touching a phone.
##
## Both need ceil(N / phones) legs, both put cam p of leg k on virtual mark
## k*phones + p, and both are refused the same way when the numbers do not
## divide. ONE PIECE OF ARITHMETIC, TWO INSTRUCTIONS — which is why they live in
## the same functions and differ only in the sentence a person is handed.
##
## ── WHAT A SPARSE TAKE HONESTLY IS, AND WHAT IT IS NOT ──────────────────────
##
## Inside one leg, the sync manifest still proves what it always proved: those
## shutters opened on one microsecond, measured. ACROSS LEGS THERE IS NO SHARED
## INSTANT AT ALL, and no chirp will ever give one, because the legs happened
## minutes apart. What the legs share is the ring: one centre, one radius, one
## set of marks, one subject that was asked not to move between them.
##
## THAT IS A CLAIM, NOT A MEASUREMENT, and it is the whole risk of the shape. A
## subject that shifted its weight between leg 1 and leg 2 has handed a solver
## two different objects wearing one take id, and nothing on a handset can see
## that happen. So the claim is WRITTEN DOWN — `stitch_caveat` is a sentence, it
## goes in the block, and it reaches `take.json` — rather than being left for a
## downstream reader to infer from a leg count it might not look at.

## The filled rings: N phones on N marks, all shutters on one instant. What this
## file has always meant by a template.
const RING4 := "ring4"
const RING6 := "ring6"
const RING8 := "ring8"
const RINGS := [RING4, RING6, RING8]

## The sparse rigs: N marks, fewer phones, several legs. `sweep` moves the
## cameras and `spin` moves the subject; the number is the MARKS, never the
## handsets, so `sweep8` means the same eight viewpoints whether two phones or
## three cover them.
const SWEEP6 := "sweep6"
const SWEEP8 := "sweep8"
const SPIN6 := "spin6"
const SPIN8 := "spin8"
const SPARSE := [SWEEP6, SWEEP8, SPIN6, SPIN8]

## THE WHOLE OF THE VOCABULARY, in the order one button walks. Named for what
## they are so a sidecar, a take.json and a button all say the same word — and
## `TEMPLATES` keeps its name because every reader outside this file asks it the
## one question it ever asked: is this a template at all.
const TEMPLATES := [RING4, RING6, RING8, SWEEP6, SWEEP8, SPIN6, SPIN8]

## THE MARKS each template wants — NOT the phones. A rig with fewer phones than
## marks and no leg plan still works the way it always did: the missing slots are
## simply empty, and a solver is told nothing about a camera that was not there.
## For a sparse template the same number is the marks a whole SWEEP or SPIN
## covers once all its legs are shot.
const SIZES := {RING4: 4, RING6: 6, RING8: 8,
	SWEEP6: 6, SWEEP8: 8, SPIN6: 6, SPIN8: 8}

## WHO MOVES BETWEEN LEGS. A filled ring has no legs and nobody moves; a sweep
## moves the cameras; a spin moves the subject. It is the only thing that differs
## between the two sparse shapes, and it is the only thing a person needs told.
const MOVES_NOBODY := "nobody"
const MOVES_CAMERAS := "cameras"
const MOVES_SUBJECT := "subject"

## WHAT HOLDS THE LEGS OF A SPARSE TAKE TOGETHER, said in one word so a reader
## cannot mistake it for the other one. `place` — the marks, the centre, the
## radius. NEVER `time`: the chirp clock proves a leg, and no clock anywhere
## proves the gap between two of them.
const STITCH_BY := "place"

## WHAT THE RING IS AIMED AT: its own centre, at the height of a standing
## person's chest. Every camera in the ring converges on ONE point, because a
## ring of cameras each aimed at its own idea of the middle is a ring with no
## common subject — and the tilt a phone should hold is entirely a function of
## which point that is.
##
## 1.2 m rather than the ground: a rig pointed at everyone's feet wastes half of
## every frame on floor, and the thing being reconstructed is almost always a
## person or an object on a stand.
const AIM_H_M := 1.2

## HOW CLOSE IS CLOSE ENOUGH, in degrees, for each of the two axes.
##
## Five degrees of azimuth at a two-metre radius is about 17 cm of arc — inside
## the width of the phone's own stand, and far inside what a person can hold
## still. Tighter would be a guide that never goes green; looser would be a ring
## visibly lopsided in the reconstruction.
const AZ_TOL_DEG := 5.0
const TILT_TOL_DEG := 5.0

## The default ring, when a host presses the button rather than typing numbers.
## Two metres is a living room; 1.4 m is a phone on an ordinary tripod.
const DEF_RADIUS_M := 2.0
const DEF_HEIGHT_M := 1.4


## IS THIS A TEMPLATE THIS BUILD KNOWS. A phone on a newer build may name a ring
## this one has never heard of; the honest answer is to ignore the plan rather
## than to guess at a slot count.
static func known(template: String) -> bool:
	return TEMPLATES.has(template)


static func size_of(template: String) -> int:
	return int(SIZES.get(template, 0))


## IS THIS ONE OF THE SHAPES THAT IS SHOT IN LEGS. A filled ring is not: it is
## one instant and one sub-take, and asking it for a leg plan would be inventing
## a second pass nobody was asked to shoot.
static func sparse(template: String) -> bool:
	return SPARSE.has(template)


## WHO WALKS BETWEEN LEGS — see [MOVES_CAMERAS]. An unknown template moves
## nobody, the same way it lays out nothing.
static func moves(template: String) -> String:
	if template == SWEEP6 or template == SWEEP8:
		return MOVES_CAMERAS
	if template == SPIN6 or template == SPIN8:
		return MOVES_SUBJECT
	return MOVES_NOBODY


## ── HOW MANY PASSES THIS RIG NEEDS ──────────────────────────────────────────
##
## ceil(marks / phones), and the ceiling is deliberate: two phones on a ring of
## six is three legs, and two phones on a ring of eight is four. A floor would
## quietly drop the last mark or two, which is the ring being lopsided again in a
## new place.
##
## A FILLED RING IS ONE LEG, always, whatever the phone count — it is one instant
## by definition and the missing cameras are missing, not deferred.
##
## NO PHONES IS NO LEGS. Zero is the honest answer to "how many passes do zero
## cameras need", and every caller already treats a zero leg count as "there is
## no plan here" — the same road an unknown template takes.
static func legs_for(template: String, phones: int) -> int:
	var n: int = size_of(template)
	if n <= 0 or phones <= 0:
		return 0
	if not sparse(template):
		return 1
	return int(ceil(float(n) / float(phones)))


## THE VIRTUAL MARK cam `p` stands on during leg `k`, or -1 for a camera this leg
## has nothing for. -1 rather than a wrapped index: the last leg of a six-mark
## sweep shot on four phones covers marks 4 and 5 and leaves two handsets idle,
## and folding them back onto marks 0 and 1 would re-shoot two viewpoints while
## telling their sidecars they were new ones.
static func mark_for(template: String, leg: int, cam: int, phones: int) -> int:
	var n: int = size_of(template)
	if n <= 0 or phones <= 0 or leg < 0 or cam < 0 or cam >= phones:
		return -1
	if not sparse(template):
		return cam if cam < n else -1
	# A SPIN NEVER MOVES A CAMERA. Its handsets sit on the first `phones` marks
	# for every leg of the shoot; what advances is the subject, and that is
	# [spin_turn_deg]'s answer rather than a different mark.
	if moves(template) == MOVES_SUBJECT:
		return cam if cam < n else -1
	var m: int = leg * phones + cam
	return m if m < n else -1


## ── WHERE THE PHONES STAND ON ONE LEG ───────────────────────────────────────
##
## The same dictionaries [slots_for] hands back — `cam`, `azimuth_deg`,
## `tilt_deg` — so every reader downstream, the guide line and the sidecar block
## included, works on a leg exactly as it works on a ring. What changes is only
## WHICH bearing each cam is sent to.
##
## `cam` stays the HANDSET's slot, 0..phones-1, and not the virtual mark. The
## phone holding cam 1 is cam 1 in every leg of the shoot, in its sidecar, in the
## sync manifest and on the glass; renumbering it per leg would break the one
## join key the whole take is stitched on.
##
## A CAMERA WITH NO MARK THIS LEG GETS NO SLOT, so `slot_of` answers {} for it
## and its phone says the honest "I have no mark" instead of pointing at a wall.
##
## Degenerate on purpose: enough phones to fill the ring gives ONE leg whose
## slots are the filled ring's own, mark for mark. A sweep is not a different
## geometry, it is the same circle walked in instalments.
static func leg_slots(template: String, host_heading_deg: float,
		radius_m: float, height_m: float, leg: int, phones: int) -> Array:
	var n: int = size_of(template)
	if n <= 0 or phones <= 0 or leg < 0 or leg >= legs_for(template, phones):
		return []
	if not sparse(template):
		return slots_for(template, host_heading_deg, radius_m, height_m)
	var tilt: float = tilt_for(radius_m, height_m)
	var out: Array = []
	for p in phones:
		var m: int = mark_for(template, leg, p, phones)
		if m < 0:
			continue
		out.append({
			"cam": p,
			"azimuth_deg": wrap_deg(host_heading_deg + 360.0 * float(m) / float(n)),
			"tilt_deg": tilt,
		})
	return out


## ── HOW FAR THE SUBJECT TURNS BEFORE THIS LEG ───────────────────────────────
##
## Zero on leg 0, because leg 0 is where the subject already is, and 360/N per
## mark the previous legs covered after that. CLOCKWISE, positive, the same sign
## `arc_deg` uses for "turn right" — a person given a bare number turns the way
## the arrow on the glass has been turning all along.
##
## 0.0 for anything that is not a spin: a sweep moves its cameras and a filled
## ring moves nothing, and a non-zero turn handed to either would be this file
## asking somebody to spoil a take.
static func spin_turn_deg(template: String, leg: int, phones: int) -> float:
	if moves(template) != MOVES_SUBJECT:
		return 0.0
	var n: int = size_of(template)
	if n <= 0 or phones <= 0 or leg <= 0 or leg >= legs_for(template, phones):
		return 0.0
	return wrap_deg(360.0 * float(leg * phones) / float(n))


## ── WHAT THE HOST IS TOLD BEFORE THEY PRESS ANYTHING ────────────────────────
##
## One sentence, the shape of the whole shoot in it: how many handsets, how many
## marks, how many passes. A person who owns two phones and is offered a ring of
## eight needs to be told, in the same breath, that it is four passes — before
## they discover it at pass two with a subject already tired of standing still.
static func coverage_line(template: String, phones: int) -> String:
	var n: int = size_of(template)
	if n <= 0:
		return "that is not a rig I know"
	if phones <= 0:
		return "no cameras have joined, so there is nothing to place"
	var legs: int = legs_for(template, phones)
	if not sparse(template):
		if phones >= n:
			return "%d cameras on %d marks, one take" % [phones, n]
		return "%d cameras for %d marks - %d of the ring will be empty" \
			% [phones, n, n - phones]
	if phones == 1:
		return "one phone can walk all %d marks in %d passes, but nothing in " \
			% [n, legs] + "the take will be simultaneous"
	if legs <= 1:
		return "%d cameras already cover all %d marks - one pass" % [phones, n]
	if moves(template) == MOVES_SUBJECT:
		return "%d cameras, %d marks - %d passes, the subject turning between them" \
			% [phones, n, legs]
	return "%d cameras, %d marks - %d passes, the cameras moving between them" \
		% [phones, n, legs]


## THE LINE FOR ONE LEG, said when it is about to be shot. It names the pass, the
## count, and the ONE instruction that differs between the two sparse shapes —
## and for a spin it names the angle, because "turn a bit" is not a number
## anybody can stand on.
static func leg_line(template: String, leg: int, phones: int) -> String:
	var legs: int = legs_for(template, phones)
	if legs <= 0:
		return "there is no pass to shoot"
	if leg < 0 or leg >= legs:
		return "there is no pass %d - this rig has %d" % [leg + 1, legs]
	if legs == 1:
		return "one pass, everybody on their mark"
	var head := "pass %d of %d" % [leg + 1, legs]
	if leg == 0:
		return "%s - take your first marks and hold the subject still" % head
	if moves(template) == MOVES_SUBJECT:
		return "%s - the phones stay put, turn the subject %d to the right" \
			% [head, int(round(spin_turn_deg(template, leg, phones)))]
	return "%s - move to the next marks, the subject holds still" % head


## ── THE SENTENCE A SPARSE TAKE MUST NOT BE READ WITHOUT ─────────────────────
##
## Said here, carried in the block, and repeated in `docs/take-format.md`,
## because it is the one fact about this shape that a leg count does not state
## and a downstream solver will otherwise assume the other way round.
static func stitch_caveat() -> String:
	return "the passes of this take share a place, not an instant - " \
		+ "only the cameras inside one pass were measured against each other"


## ── THE SPARSE BLOCK, WHICH RIDES INSIDE THE RING BLOCK ─────────────────────
##
## `group` is what makes several sub-takes one shoot: the same string on every
## leg, minted once by the host. It is NOT a take id — each leg keeps its own,
## with its own clips, its own sidecars and its own sync manifest — and it is not
## derived from one either, because a leg re-shot after a fumble is a new take id
## belonging to the same group.
##
## {} for a filled ring or a template this build does not know, which is the same
## absence every other reader in this file answers with.
static func sweep_block(group: String, template: String, leg: int,
		phones: int) -> Dictionary:
	if not sparse(template) or group == "":
		return {}
	var legs: int = legs_for(template, phones)
	if legs <= 0 or leg < 0 or leg >= legs:
		return {}
	return {
		"group": group,
		"leg": leg,
		"legs": legs,
		"phones": phones,
		"moves": moves(template),
		"stitched_by": STITCH_BY,
		# THE MARKS THIS LEG'S CAMERAS ACTUALLY STOOD ON, in cam order. A reader
		# holding four legs of a sweep8 needs to know which eighth of the circle
		# each clip saw, and `cam` alone cannot say it — cam 0 is a different
		# mark in every leg, which is the entire point of the shape.
		"marks": _marks_of(template, leg, phones),
		"note": stitch_caveat(),
	}


static func _marks_of(template: String, leg: int, phones: int) -> Array:
	var out: Array = []
	for p in phones:
		var m: int = mark_for(template, leg, p, phones)
		if m >= 0:
			out.append(m)
	return out


## READ ONE BACK. Junk, a leg outside its own count, a `legs` of zero: all {},
## the same whole-or-nothing law `block_of` keeps, because half a sweep would
## tell a reader that three legs of a four-leg shoot are the whole circle.
static func sweep_of(raw: Variant) -> Dictionary:
	if not (raw is Dictionary):
		return {}
	var d: Dictionary = raw as Dictionary
	for k: String in ["group", "leg", "legs", "phones", "moves"]:
		if not d.has(k):
			return {}
	var group := String(d["group"])
	var leg := int(d["leg"])
	var legs := int(d["legs"])
	if group == "" or legs <= 0 or leg < 0 or leg >= legs:
		return {}
	var moved := String(d["moves"])
	if moved != MOVES_CAMERAS and moved != MOVES_SUBJECT:
		return {}
	var marks: Array = []
	if d.get("marks", null) is Array:
		for m: Variant in d["marks"] as Array:
			if m is float or m is int:
				marks.append(int(m))
	return {
		"group": group,
		"leg": leg,
		"legs": legs,
		"phones": int(d["phones"]),
		"moves": moved,
		"stitched_by": String(d.get("stitched_by", STITCH_BY)),
		"marks": marks,
		# RESTATED RATHER THAN TRUSTED. The caveat is this build's own sentence
		# about what a sparse take is; a file that arrived carrying a different
		# one, or none, does not get to change what is true about it.
		"note": stitch_caveat(),
	}


## ── WHERE EVERY CAMERA SHOULD STAND ─────────────────────────────────────────
##
## One slot per camera, evenly spaced round the circle, starting at the HOST'S
## OWN HEADING. The host is slot 0 and does not have to move at all: it is
## already pointing somewhere, and the rig is defined relative to that. A ring
## anchored to north instead would ask every person in the room to walk,
## including the one who chose where the ring was.
##
## `azimuth_deg` is the compass bearing that CAMERA should read — the direction
## it faces, which for a camera aimed at the ring centre is the direction from
## itself towards the middle. `tilt_deg` is how far above (positive) or below
## (negative) the horizon its optical axis should point, which is the same for
## every slot because they all share a radius, a height and an aim point.
##
## Refuses nothing and invents nothing: an unknown template gives an empty plan,
## which every reader downstream already treats as "there is no ring".
static func slots_for(template: String, host_heading_deg: float,
		radius_m: float, height_m: float) -> Array:
	var n: int = size_of(template)
	if n <= 0:
		return []
	var tilt: float = tilt_for(radius_m, height_m)
	var out: Array = []
	for i in n:
		out.append({
			"cam": i,
			"azimuth_deg": wrap_deg(host_heading_deg + 360.0 * float(i) / float(n)),
			"tilt_deg": tilt,
		})
	return out


## HOW FAR DOWN TO AIM, given how far out and how high up the phone is. Negative
## is downward, which is the ordinary case: a phone on a 1.4 m tripod looking at
## a 1.2 m aim point is tipped very slightly down.
##
## A radius of zero has no answer — a camera at the centre of its own ring is not
## a camera in the ring — and 0.0 is the flat, honest reply rather than an
## infinity dressed as an angle.
static func tilt_for(radius_m: float, height_m: float) -> float:
	if radius_m <= 0.0 or not is_finite(radius_m) or not is_finite(height_m):
		return 0.0
	return rad_to_deg(atan2(AIM_H_M - height_m, radius_m))


## 0..360, for any input including a negative one or a full turn's worth.
static func wrap_deg(deg: float) -> float:
	if not is_finite(deg):
		return 0.0
	return fposmod(deg, 360.0)


## ── THE SHORTEST WAY ROUND ──────────────────────────────────────────────────
##
## Signed, -180..180: POSITIVE means the target is clockwise of where the phone
## is pointing, which is the direction a person turns to reach it. The same
## meaning `Geo.heading_delta` carries for the radar's arrow, restated here
## rather than imported because `scripts/net` does not reach into
## `scripts/social` — and `hexcam_smoke` pins the two against each other over a
## sweep of angles, so one meaning cannot quietly become two.
static func arc_deg(from_deg: float, to_deg: float) -> float:
	var d: float = wrap_deg(to_deg) - wrap_deg(from_deg)
	if d > 180.0:
		d -= 360.0
	elif d < -180.0:
		d += 360.0
	return d


## ── HOW FAR ABOVE THE HORIZON THIS PHONE'S CAMERA IS POINTING ───────────────
##
## Out of the gravity vector alone, in the handset's own axes: X right, Y up the
## screen, Z out of the screen towards the person holding it — so the REAR
## camera looks along -Z, which is the axis a rig cares about.
##
## Upright, screen facing you, camera level: gravity is (0, -g, 0) and the answer
## is 0. Flat on its back, camera at the ceiling: gravity is (0, 0, -g) and the
## answer is -90 — the rear lens is pointed straight down. It is one `asin` and
## it is exact; there is no filter and no fusion here, because a phone on a stand
## is not moving and a phone in a hand is not yet placed.
##
## A ZERO OR ABSENT VECTOR HAS NO ANSWER, and the caller is told so by NAN rather
## than by a plausible zero — "level" and "no sensor" are different facts and a
## guide that confused them would go green on a desk.
static func tilt_of(gravity: Array) -> float:
	if gravity.size() != 3:
		return NAN
	var sum := 0.0
	for c: Variant in gravity:
		if not (c is float or c is int) or not is_finite(float(c)):
			return NAN
		sum += float(c) * float(c)
	var mag: float = sqrt(sum)
	if mag < 1.0:
		return NAN
	return rad_to_deg(asin(clampf(float(gravity[2]) / mag, -1.0, 1.0)))


## THE SLOT WITH THIS CAMERA NUMBER, or {} — a phone whose slot is past the end
## of the ring (a fifth phone in a ring of four) is honestly unplaced rather than
## quietly folded onto somebody else's mark.
static func slot_of(slots: Array, cam: int) -> Dictionary:
	for s: Variant in slots:
		if s is Dictionary and int((s as Dictionary).get("cam", -1)) == cam:
			return s as Dictionary
	return {}


## IS THIS PHONE WHERE IT SHOULD BE. Both axes, both inside tolerance. A NAN on
## either axis is NOT in place: an unmeasured angle is not a satisfied one.
static func placed(az_err: float, tilt_err: float) -> bool:
	if not is_finite(az_err) or not is_finite(tilt_err):
		return false
	return absf(az_err) <= AZ_TOL_DEG and absf(tilt_err) <= TILT_TOL_DEG


## ── WHAT THE PHONE SAYS WHILE SOMEBODY IS WALKING ROUND WITH IT ─────────────
##
## One line, in the VIDEO tray, beside the buttons it is about. Whole degrees:
## a decimal place on a number a person is acting on with their feet is noise
## dressed as precision.
##
## `cam` is the slot, so a person holding one of four identical phones can see
## which one they are holding. It reads `cam 2 - turn right 34 - tilt up 6`,
## and `cam 2 - in place` when both axes are good.
static func guide_line(cam: int, az_err: float, tilt_err: float) -> String:
	if not is_finite(az_err) or not is_finite(tilt_err):
		return "cam %d  -  no compass here" % cam
	if placed(az_err, tilt_err):
		return "cam %d  -  in place" % cam
	var parts: Array = []
	if absf(az_err) > AZ_TOL_DEG:
		parts.append("turn %s %d" % ["right" if az_err > 0.0 else "left",
			int(round(absf(az_err)))])
	if absf(tilt_err) > TILT_TOL_DEG:
		parts.append("tilt %s %d" % ["up" if tilt_err > 0.0 else "down",
			int(round(absf(tilt_err)))])
	return "cam %d  -  %s" % [cam, "  -  ".join(PackedStringArray(parts))]


## THE WHOLE RIG'S LINE, for a host who wants to know whether to press ARM.
## `in_place` of `wanted`; green only when every slot the ring has is standing
## where it should be.
static func rig_line(in_place: int, wanted: int) -> String:
	if wanted <= 0:
		return "no ring"
	if in_place >= wanted:
		return "all %d cameras are in place" % wanted
	return "%d of %d cameras are in place" % [in_place, wanted]


static func rig_ready(in_place: int, wanted: int) -> bool:
	return wanted > 0 and in_place >= wanted


## ── THE BLOCK A SIDECAR AND A take.json BOTH CARRY ──────────────────────────
##
## THE RING IS A CAPTURE FACT, which is why it may ride a sidecar at all. A
## sidecar says what was true when the shutter opened; "these cameras were asked
## to stand in a ring of four, two metres out, 1.4 m up" is exactly that, and it
## is the one thing a downstream solver cannot recover from the pixels. It is
## written by the HOST — the phone holding slot 0 — so a take has one copy of it
## and not four disagreeing ones.
##
## `ghost` is optional and additive: a prior take's SOLVED positions for the same
## ring, expressed as the azimuth and tilt each slot actually turned out to have.
## Absent means "this ring has never been solved", which is every first take.
##
## `sweep` is optional and additive in the same way: [sweep_block] for one leg of
## a sparse rig, {} for a filled ring. It rides INSIDE the ring block rather than
## beside it because a leg is not a different kind of rig — it is the same ring,
## the same centre, the same radius, shot in instalments — and a reader that
## ignores the key still reads a correct set of marks.
static func block(template: String, radius_m: float, height_m: float,
		slots: Array, from_solve: bool = false,
		sweep: Dictionary = {}) -> Dictionary:
	if not known(template) or slots.is_empty():
		return {}
	var out: Array = []
	for s: Variant in slots:
		if not (s is Dictionary):
			continue
		var d: Dictionary = s as Dictionary
		out.append({
			"cam": int(d.get("cam", 0)),
			"azimuth_deg": round(float(d.get("azimuth_deg", 0.0)) * 1000.0) / 1000.0,
			"tilt_deg": round(float(d.get("tilt_deg", 0.0)) * 1000.0) / 1000.0,
		})
	var made: Dictionary = {
		"template": template,
		"radius_m": radius_m,
		"height_m": height_m,
		# WHERE THESE MARKS CAME FROM. False is an ideal circle; true means they
		# are a prior solve's own camera positions, re-anchored to today's
		# heading. A downstream reader weighting a take against its own solve
		# needs to know which — the two are not the same claim.
		"from_solve": from_solve,
		"slots": out,
	}
	# ABSENT, NEVER EMPTY. A filled ring carries no `sweep` key at all, the same
	# law `rig` itself follows in a take.json — an empty object would be a third
	# case every reader has to tell apart from the missing one.
	var s: Dictionary = sweep_of(sweep)
	if not s.is_empty():
		made["sweep"] = s
	return made


## READ ONE BACK, refusing anything that is not a ring this build understands.
## Junk, a template from a newer phone, a slot list of the wrong shape: all of
## them are {}, which every reader treats as "no ring", because a HALF-understood
## ring would place people on marks that are not the ones the host meant.
static func block_of(raw: Variant) -> Dictionary:
	if not (raw is Dictionary):
		return {}
	var d: Dictionary = raw as Dictionary
	var template: String = String(d.get("template", ""))
	if not known(template):
		return {}
	var slots: Variant = d.get("slots", null)
	if not (slots is Array) or (slots as Array).is_empty():
		return {}
	var out: Array = []
	for s: Variant in slots as Array:
		if not (s is Dictionary):
			return {}
		var sd: Dictionary = s as Dictionary
		if not sd.has("cam") or not sd.has("azimuth_deg") or not sd.has("tilt_deg"):
			return {}
		out.append({
			"cam": int(sd["cam"]),
			"azimuth_deg": float(sd["azimuth_deg"]),
			"tilt_deg": float(sd["tilt_deg"]),
		})
	var read: Dictionary = {
		"template": template,
		"radius_m": float(d.get("radius_m", 0.0)),
		"height_m": float(d.get("height_m", 0.0)),
		# ADDITIVE AND OPTIONAL, the way `hops` is on the envelope: a ring from a
		# phone that predates ghosts carries no flag, and false is the truth
		# about it.
		"from_solve": bool(d.get("from_solve", false)),
		"slots": out,
	}
	# A SPARSE TEMPLATE WITH NO LEG BLOCK IS STILL A RING OF MARKS, and reading
	# it as one is right: it says where the circle is, and says nothing about
	# passes because whoever wrote it knew of none. Refusing it whole would throw
	# away marks over a key that is optional by construction.
	var s: Dictionary = sweep_of(d.get("sweep", null))
	if not s.is_empty():
		read["sweep"] = s
	return read


## THE NEXT RING IN THE CYCLE, for one button that has to reach every state.
## "" (no ring) -> ring4 -> ring6 -> ring8 -> sweep6 -> sweep8 -> spin6 -> spin8
## -> "" again, so a host who overshoots gets back round rather than being stuck
## in a rig they did not want. The filled rings come first because they are what
## a room full of phones wants and they are one press away; the sparse ones come
## after because a person shooting two-handed will be pressing this button on
## purpose, not by accident.
static func next_template(current: String) -> String:
	var i: int = TEMPLATES.find(current)
	if i < 0:
		return RING4
	return String(TEMPLATES[i + 1]) if i + 1 < TEMPLATES.size() else ""


## ── GHOSTS: A PRIOR SOLVE'S MARKS, USED AS THIS TAKE'S TARGETS ──────────────
##
## THE SECOND TIME YOU SHOOT THE SAME RING, the numbers to stand on are not the
## ideal ones — they are the ones that WORKED. A solver has already said where
## the four cameras really were the last time; standing there again is how a
## second take lines up with the first, and how a person who liked one setup
## gets it back without measuring anything.
##
## HEXCAM COMPUTES NO POSE, EVER. These arrive from outside — a `take.json` or a
## `take.solved.json` a person put on the phone — and everything here does is
## read the direction each camera was facing out of numbers somebody else
## solved.
##
## THE CONVENTION, and it is the consumer's, stated once and obeyed exactly:
##
##   R and t are CAMERA-FROM-WORLD, OpenCV/COLMAP — x_cam = R * x_world + t
##   R is nine numbers, ROW-MAJOR
##   the world is GRAVITY-UP with +Z up, origin at the ring centre
##
## So the camera's optical axis in world coordinates is R-transpose times
## (0, 0, 1) — the third ROW of R, because transposing turns rows into columns —
## and that vector is the whole of what a ring guide needs.
const POSE_FRAME := "clip-px"


## WHERE ONE SOLVED CAMERA WAS LOOKING: a bearing in the world's own frame and
## an elevation above its horizon. {} for a pose that is not the agreed shape —
## a HALF-read pose would aim somebody at a direction nobody solved.
static func pose_bearing(r: Array, t: Array) -> Dictionary:
	if not _numbers(r, 9) or not _numbers(t, 3):
		return {}
	# The third row of R IS the third column of R-transpose, which is where
	# (0,0,1) — the camera's own optical axis — lands in the world.
	var fx := float(r[6])
	var fy := float(r[7])
	var fz := float(r[8])
	var mag: float = sqrt(fx * fx + fy * fy + fz * fz)
	if mag < 1e-6:
		return {}
	# A BEARING, MEASURED LIKE A COMPASS: 0 along +Y, growing clockwise towards
	# +X, so it reads the same way as the azimuths in every slot on the ring.
	return {
		"azimuth_deg": wrap_deg(rad_to_deg(atan2(fx, fy))),
		"tilt_deg": rad_to_deg(asin(clampf(fz / mag, -1.0, 1.0))),
	}


static func _numbers(v: Array, n: int) -> bool:
	if v.size() != n:
		return false
	for c: Variant in v:
		if not (c is float or c is int) or not is_finite(float(c)):
			return false
	return true


## ── A SOLVE, READ BACK ──────────────────────────────────────────────────────
##
## The `poses` list out of a `take.json` or a `take.solved.json`, reduced to the
## only two numbers a placement guide can use. Refuses per-pose rather than
## whole: a solve with one bad camera in it still has three good marks, and
## throwing all four away would be this file being tidy at the person's expense.
##
## RELATIVE TO CAM 0, and that is the honest part. A solver's world frame has no
## idea where magnetic north is — nothing in a photograph does — so an ABSOLUTE
## bearing out of a solve would be a compass reading invented from geometry.
## What a solve genuinely knows is the SPACING: cam 1 was 87 degrees round from
## cam 0, not the ideal 90. Those offsets are re-anchored to whatever the host
## is pointing at today, exactly as an ideal ring is.
##
## TILT IS ABSOLUTE and kept as solved, because the world frame IS gravity-up:
## an elevation above the horizon means the same thing in every take.
static func ghosts_from(poses: Variant) -> Array:
	if not (poses is Array):
		return []
	var found: Dictionary = {}
	for p: Variant in poses as Array:
		if not (p is Dictionary):
			continue
		var d: Dictionary = p as Dictionary
		if not d.has("cam") or not d.has("R") or not d.has("t"):
			continue
		if not (d["R"] is Array) or not (d["t"] is Array):
			continue
		var b: Dictionary = pose_bearing(d["R"] as Array, d["t"] as Array)
		if b.is_empty():
			continue
		found[int(d["cam"])] = b
	if not found.has(0):
		# NO CAM 0, NO ANCHOR. Every offset in this list is measured from slot
		# 0's own bearing, and a solve that does not contain slot 0 has nothing
		# to measure from — which is absence, not an excuse to pick another.
		return []
	var base: float = float((found[0] as Dictionary)["azimuth_deg"])
	var out: Array = []
	var cams: Array = found.keys()
	cams.sort()
	for cam: int in cams:
		var b: Dictionary = found[cam]
		out.append({
			"cam": cam,
			"d_azimuth_deg": wrap_deg(float(b["azimuth_deg"]) - base),
			"tilt_deg": float(b["tilt_deg"]),
		})
	return out


## THE MARKS, MOVED ONTO WHERE THE CAMERAS ACTUALLY WERE. A slot with no ghost
## keeps its ideal position — a ring of six solved for four is four real marks
## and two ideal ones, which is better than four real marks and two refusals.
static func apply_ghosts(slots: Array, ghosts: Array, host_heading_deg: float) -> Array:
	if ghosts.is_empty():
		return slots
	var by_cam: Dictionary = {}
	for g: Variant in ghosts:
		if g is Dictionary:
			by_cam[int((g as Dictionary).get("cam", -1))] = g
	var out: Array = []
	for s: Variant in slots:
		var d: Dictionary = (s as Dictionary).duplicate()
		var cam: int = int(d.get("cam", -1))
		if by_cam.has(cam):
			var g: Dictionary = by_cam[cam]
			d["azimuth_deg"] = wrap_deg(host_heading_deg
				+ float(g["d_azimuth_deg"]))
			d["tilt_deg"] = float(g["tilt_deg"])
		out.append(d)
	return out
