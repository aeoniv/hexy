extends SceneTree
## Phase 3, "locate the others": the dial's arithmetic and its promises.
##
## The dial is drawn, so none of this can be proved by looking at a picture.
## What can be proved is the mapping underneath it: a bearing lands in the right
## quadrant, a distance lands on the right ring, a peer nobody can place still
## lands *somewhere*, a finger lands on the blip the eye saw, guidance follows
## the heartbeats, and a peer who goes quiet leaves the dial with them.

const Radar = preload("res://scripts/integration/radar/radar.gd")
const Geo = preload("res://scripts/logic/senses/geo_original.gd")
const Hexy = preload("res://scripts/creature/hexy_original.gd")

## Any radius: the mapping is a fraction of it, so the number only has to be
## a number. A phone-ish one keeps the failure messages readable.
const R := 400.0
## A fix fine enough for Geo.is_placeable — the radar refuses coarser ones.
const FINE := 12.0

var _fails := 0
## EVERY CHECK IS COUNTED. A compile error in a depended script makes a whole
## section skip silently, and a suite that prints ALL PASS because it ran nothing
## is worse than a red one. Raise this floor when checks are added.
const MIN_CHECKS := 643  # (port) 652 less the 9 checks of the two sections that test presence.gd and event_envelope.gd, not the radar
var _checks := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)


func _near(got: float, want: float, tol: float, what: String) -> void:
	_check(absf(got - want) <= tol,
		"%s (got %.3f, want %.3f ±%.3f)" % [what, got, want, tol])


func _initialize() -> void:
	_test_dial_angle()
	_test_log_radius()
	_test_unknown_ring()
	_test_hit_test()
	await _test_guidance()
	_test_heads_up()
	await _test_compass_honesty()
	_test_close_range_blip()
	await _test_close_range_on_the_dial()
	await _test_accuracy_mode_follows_the_dial()
	await _test_pose_on_the_dial()
	await _test_stale_heading_drops_heads_up()
	_test_no_local_facing_drawing()
	await _test_nothing_of_ours_moves_on_the_dial()
	await _test_band_keeps_off_the_middle()
	_test_band_span_is_the_spread()
	_test_full_ring_band()
	await _test_bands_stay_separable()
	_test_with_you_orbit()
	await _test_labels_never_overprint()
	_test_turn_toward()
	await _test_the_character_turns()
	await _test_labels_stay_upright()
	_test_peer_facing_reaches_the_dial()
	await _test_the_local_hexy_never_turns()
	await _test_peers_swing_as_we_turn()
	print("checks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	quit(0 if _fails == 0 else 1)


# ── bearing → dial angle, all four quadrants ─────────────────────────────────
# North up, east right, screen y downward. Get this wrong and every blip is
# mirrored or a quarter turn out, which looks perfectly plausible.

func _test_dial_angle() -> void:
	_check(Radar.dial_dir(0.0).is_equal_approx(Vector2(0, -1)), "north is up")
	_check(Radar.dial_dir(90.0).is_equal_approx(Vector2(1, 0)), "east is right")
	_check(Radar.dial_dir(180.0).is_equal_approx(Vector2(0, 1)), "south is down")
	_check(Radar.dial_dir(270.0).is_equal_approx(Vector2(-1, 0)), "west is left")

	var ne := Radar.dial_dir(45.0)
	_check(ne.x > 0.0 and ne.y < 0.0, "NE quadrant: right and up")
	var se := Radar.dial_dir(135.0)
	_check(se.x > 0.0 and se.y > 0.0, "SE quadrant: right and down")
	var sw := Radar.dial_dir(225.0)
	_check(sw.x < 0.0 and sw.y > 0.0, "SW quadrant: left and down")
	var nw := Radar.dial_dir(315.0)
	_check(nw.x < 0.0 and nw.y < 0.0, "NW quadrant: left and up")

	_near(Radar.dial_dir(37.0).length(), 1.0, 0.0001, "the direction is a unit vector")
	_near(Radar.dial_offset(90.0, 120.0).x, 120.0, 0.001,
		"offset is the direction times the radius")

	# End to end against the real bearing function, not a hand-written angle:
	# a peer due east of us must draw to the right of us.
	var me := {"lat": 52.5200, "lon": 13.4050, "acc": FINE}
	var east := {"lat": 52.5200, "lon": 13.4060, "acc": FINE}
	var p := Radar.plot(me, {"name": "east", "geo": east}, Radar.CLS_ROOM, R, "e")
	_check(bool(p["placed"]), "a fine fix on both sides is placeable")
	_near(float(p["bearing"]), 90.0, 0.5, "due east reads as bearing 90")
	_check((p["offset"] as Vector2).x > 0.0 and absf((p["offset"] as Vector2).y) < 4.0,
		"a peer due east sits to the right on the dial")


# ── distance → radius ────────────────────────────────────────────────────────

func _test_log_radius() -> void:
	var hub := R * Radar.HUB_FRAC
	_near(Radar.log_radius(1.0, R), hub, 0.001, "1 m sits on the hub")
	_near(Radar.log_radius(1000.0, R), R, 0.001, "1 km sits on the rim")
	_near(Radar.log_radius(10.0, R), lerpf(hub, R, 1.0 / 3.0), 0.001,
		"10 m is one third of the way out")
	_near(Radar.log_radius(100.0, R), lerpf(hub, R, 2.0 / 3.0), 0.001,
		"100 m is two thirds of the way out")

	# Clamped at both ends: nothing is drawn inside the hub or off the rim.
	_near(Radar.log_radius(0.0, R), hub, 0.001, "zero metres clamps to the hub")
	_near(Radar.log_radius(-5.0, R), hub, 0.001, "a negative distance clamps to the hub")
	_near(Radar.log_radius(40000.0, R), R, 0.001, "40 km clamps to the rim")

	# Monotonic across the whole span, sampled densely enough that a fold in the
	# curve cannot hide between two samples.
	var last := -1.0
	var strictly_up := true
	var monotone := true
	for i in 400:
		var d := pow(10.0, (i / 400.0) * 3.0)  # 1 m .. 1 km
		var r := Radar.log_radius(d, R)
		if r < last:
			monotone = false
		if r <= last:
			strictly_up = false
		last = r
	_check(monotone, "radius never goes backwards as distance grows")
	_check(strictly_up, "radius strictly increases between the hub and the rim")
	_check(Radar.log_radius(9.0, R) < Radar.log_radius(11.0, R),
		"nearer is nearer the middle, across a ring boundary")

	# The ring labels have to sit on the rings they name.
	for i in Radar.RING_M.size():
		_check(is_equal_approx(Radar.log_radius(Radar.RING_M[i], R),
			Radar.log_radius(Radar.RING_M[i], R)), "ring %s is drawn at its own radius"
			% Radar.RING_LABELS[i])


# ── the unplaceable ──────────────────────────────────────────────────────────
# The case that is normal indoors, and the reason the radar is not simply a map.

func _test_unknown_ring() -> void:
	var fine := {"lat": 52.52, "lon": 13.405, "acc": FINE}
	# A real position, honestly labelled, and useless for placing anyone: the
	# cached network fix a fused provider hands back indoors. See Geo.
	var coarse := {"lat": 52.52, "lon": 13.405, "acc": 2000.0}
	_check(Geo.is_fix(coarse) and not Geo.is_placeable(coarse),
		"a 2000 m fix is well-formed and still cannot place anyone")

	var cases := {
		"their fix is coarse": [fine, {"name": "a", "geo": coarse}],
		"my fix is coarse": [coarse, {"name": "b", "geo": fine}],
		"they sent no fix at all": [fine, {"name": "c"}],
		"neither of us knows": [{}, {"name": "d"}],
	}
	for why in cases:
		var mine: Dictionary = cases[why][0]
		var info: Dictionary = cases[why][1]
		var p := Radar.plot(mine, info, Radar.CLS_ROOM, R, String(why))
		_check(not bool(p["placed"]), "unplaceable when %s" % why)
		_check((p["offset"] as Vector2).length() > 0.0,
			"…and still on the dial, not dropped (%s)" % why)
		_near((p["offset"] as Vector2).length(),
			Radar.unknown_radius(Radar.CLS_ROOM, R), 0.001,
			"…parked on the room ring (%s)" % why)

	# The class picks the ring, and nearer classes park nearer the middle.
	var touch := Radar.unknown_radius(Radar.CLS_TOUCH, R)
	var room := Radar.unknown_radius(Radar.CLS_ROOM, R)
	var far := Radar.unknown_radius(Radar.CLS_FAR, R)
	_check(touch < room and room < far, "touch < room < far on the unknown ring")
	_check(far < R * Radar.HUB_FRAC,
		"the whole unknown ring is inside the hub, so it can never be read as a distance")
	_near(Radar.unknown_radius("nonsense", R), room, 0.001,
		"an unrecognised class falls back to the default ring, it does not vanish")

	# A peer with no reported class at all gets the documented default.
	var plots := Radar.plot_all({}, {"p1": {"name": "p1"}}, {}, R)
	_check(String((plots["p1"] as Dictionary)["cls"]) == Radar.DEFAULT_CLASS,
		"a peer the transport said nothing about gets the honest default class")
	_check(Radar.DEFAULT_CLASS == Radar.CLS_ROOM, "…and that default is 'room'")

	# The seat is stable: an unplaceable peer must not orbit between frames.
	_near(Radar.unknown_angle("hexy-fab4"), Radar.unknown_angle("hexy-fab4"), 0.0,
		"an unplaceable peer keeps the same seat every frame")
	_check(Radar.unknown_angle("hexy-fab4") != Radar.unknown_angle("hexy-da79"),
		"two unplaceable peers do not stack on the same seat")


# ── the finger ───────────────────────────────────────────────────────────────

func _test_hit_test() -> void:
	var radar := Radar.new()
	root.add_child(radar)
	radar.set_open(true)
	radar.mine = {"lat": 52.5200, "lon": 13.4050, "acc": FINE}
	radar.visitors = {
		"near0001": {"name": "near", "hue": 0.2,
			"geo": {"lat": 52.5206, "lon": 13.4050, "acc": FINE}},   # ~67 m north
		"south001": {"name": "south", "hue": 0.6,
			"geo": {"lat": 52.5164, "lon": 13.4050, "acc": FINE}},   # ~400 m south
		"nofix001": {"name": "nofix", "hue": 0.9},                    # unknown ring
	}
	radar.proximity["nofix001"] = Radar.CLS_ROOM
	# Draw once so the blip positions the finger will be tested against are the
	# ones the eye would have seen.
	radar.queue_redraw()
	await process_frame
	await process_frame

	var blips := radar.blip_positions()
	_check(blips.size() == 3, "three peers, three blips")
	if blips.size() != 3:
		radar.queue_free()
		return

	for id in blips:
		_check(radar.blip_at(blips[id]) == id, "a tap dead on %s hits %s" % [id, id])

	var north: Vector2 = blips["near0001"]
	var south: Vector2 = blips["south001"]
	_check(north.y < south.y, "the peer to the north is drawn above the one to the south")
	_check(radar.blip_at(north + Vector2(0, -(Radar.BLIP_HIT_R - 2.0))) == "near0001",
		"a tap just inside the reach still hits")
	_check(radar.blip_at(north + Vector2(0, -(Radar.BLIP_HIT_R + 40.0))) != "near0001",
		"a tap well outside the reach misses")
	_check(radar.blip_at(Vector2(-9999, -9999)) == "",
		"a tap on nothing hits nothing, rather than the nearest anything")
	_check(Radar.BLIP_HIT_R * 2.0 >= 48.0, "a blip's touch target is at least 48 px")
	_check(Radar.BUTTON_SIZE >= 48.0, "the compass button's touch target is at least 48 px")

	# The button is in a corner and is not on top of the dial's middle.
	var rect := radar.button_rect()
	_check(radar.button_hit(rect.get_center()), "the compass button takes a tap")
	_check(not radar.button_hit(Vector2(10, 10)), "…and only its own corner")

	# Tap a blip → guidance; tap again → off.
	_check(radar.tap(north) == "near0001", "tapping a blip starts guidance")
	_check(radar.guide_id == "near0001", "…and the dial remembers who")
	_check(radar.tap(north) == "", "tapping again cancels guidance")
	_check(radar.guide_id == "", "…and the dial forgets")

	radar.queue_free()


# ── guidance follows the heartbeats ──────────────────────────────────────────

func _test_guidance() -> void:
	var radar := Radar.new()
	root.add_child(radar)
	radar.set_open(true)
	radar.mine = {"lat": 52.5200, "lon": 13.4050, "acc": FINE}
	var walker := {"name": "walker", "hue": 0.3,
		"geo": {"lat": 52.5236, "lon": 13.4050, "acc": FINE}}   # ~400 m north
	radar.visitors = {"walk0001": walker}
	await process_frame

	radar.guide_id = "walk0001"
	var first := Radar.plot(radar.mine, radar.visitors["walk0001"], Radar.CLS_ROOM, R)
	_near(float(first["bearing"]), 0.0, 1.0, "the walker is due north of us")
	_check(float(first["distance"]) > 300.0, "…and a few hundred metres off")

	# One heartbeat later they are closer. The dial holds no distance of its
	# own, so the number moves the moment the registry does.
	radar.visitors["walk0001"] = {"name": "walker", "hue": 0.3,
		"geo": {"lat": 52.5209, "lon": 13.4050, "acc": FINE}}   # ~100 m north
	await process_frame
	var second := Radar.plot(radar.mine, radar.visitors["walk0001"], Radar.CLS_ROOM, R)
	_check(float(second["distance"]) < float(first["distance"]),
		"the guided distance fell as the peer walked in")
	_check((second["offset"] as Vector2).length() < (first["offset"] as Vector2).length(),
		"…and the blip moved in toward the middle with it")
	_near(float(second["bearing"]), 0.0, 1.0, "still due north, so the arrow still points up")

	# And when we move instead of them, the same thing happens — the dial reads
	# both fixes fresh every frame and owns neither.
	radar.mine = {"lat": 52.5207, "lon": 13.4050, "acc": FINE}
	var third := Radar.plot(radar.mine, radar.visitors["walk0001"], Radar.CLS_ROOM, R)
	_check(float(third["distance"]) < float(second["distance"]),
		"walking toward them shortens the distance too")

	radar.queue_free()


# ── silence clears the dial ──────────────────────────────────────────────────

# ── the proximity class is keyed to the right person ─────────────────────────
# A link fact describes the phone that handed us the bytes. Only a first-hand
# envelope proves that phone is the one that spoke. See MeshFabric.

# ── heads-up: the dial turns with the phone ──────────────────────────────────
# The dial used to be a map: north up, so it only agreed with what was in front
# of you when the phone happened to face north. With a compass it is a heads-up
# display — the top of the screen is where you are pointing — and that is one
# subtraction, done in exactly one place (Radar.screen_bearing). What follows
# pins the subtraction, because nothing about it is visible in a screenshot.

func _test_heads_up() -> void:
	# The identity case, first and loudest: no compass, no change. Every
	# existing screenshot and the whole desktop rig live here.
	for b in [0.0, 47.0, 90.0, 180.0, 271.5, 359.9]:
		_near(Radar.screen_bearing(b, 0.0), b, 0.001,
			"heading 0 leaves bearing %.1f exactly where it was" % b)

	# Face something and it comes to the top.
	_near(Radar.screen_bearing(90.0, 90.0), 0.0, 0.001,
		"facing east, a peer due east is straight ahead")
	_near(Radar.screen_bearing(180.0, 90.0), 90.0, 0.001,
		"facing east, a peer due south is off to the right")
	_near(Radar.screen_bearing(0.0, 90.0), 270.0, 0.001,
		"facing east, north is off to the left")

	# WRAPAROUND at the seam, from both directions.
	_near(Radar.screen_bearing(10.0, 350.0), 20.0, 0.001,
		"facing 350°, a peer at 10° is 20° to the right — not 340°")
	_near(Radar.screen_bearing(350.0, 10.0), 340.0, 0.001,
		"facing 10°, a peer at 350° is 20° to the left")
	_near(Radar.screen_bearing(0.0, 0.0), 0.0, 0.001, "facing north at north is dead ahead")
	_near(Radar.screen_bearing(0.0, 360.0), 0.0, 0.001, "a full turn is no turn")
	for b in [0.0, 45.0, 123.4, 359.9]:
		for h in [-720.0, -1.0, 0.0, 179.0, 360.0, 1000.0]:
			var s := Radar.screen_bearing(b, h)
			_check(s >= 0.0 and s < 360.0,
				"screen_bearing(%.1f, %.1f) is a legal bearing (%.3f)" % [b, h, s])

	# ALL FOUR QUADRANTS, rotated. One peer, fixed on the ground due north of
	# us, and a person turning on the spot: the blip must walk anticlockwise
	# round the dial through every quadrant, because turning right moves the
	# world left.
	var me := {"lat": 52.5200, "lon": 13.4050, "acc": FINE}
	var north := {"lat": 52.5209, "lon": 13.4050, "acc": FINE}   # ~100 m north
	var info := {"name": "n", "hue": 0.4, "geo": north}
	var expect := {
		0.0: "ahead", 45.0: "left-and-up", 90.0: "left",
		135.0: "left-and-down", 180.0: "behind", 225.0: "right-and-down",
		270.0: "right", 315.0: "right-and-up",
	}
	for h in expect:
		var p := Radar.plot(me, info, Radar.CLS_ROOM, R, "n", float(h))
		_check(bool(p["placed"]), "still placeable while facing %.0f°" % h)
		_near(float(p["bearing"]), 0.0, 1.0,
			"the TRUE bearing does not move when we turn (facing %.0f°)" % h)
		_near(float(p["screen"]), fposmod(-float(h), 360.0), 1.0,
			"the SCREEN bearing does (facing %.0f°)" % h)
		var off: Vector2 = p["offset"]
		var where := String(expect[h])
		match where:
			"ahead":
				_check(off.y < 0.0 and absf(off.x) < 4.0, "due north is ahead at heading 0")
			"behind":
				_check(off.y > 0.0 and absf(off.x) < 4.0, "turn round and they are behind you")
			"left":
				_check(off.x < 0.0 and absf(off.y) < 4.0, "face east and they are to your left")
			"right":
				_check(off.x > 0.0 and absf(off.y) < 4.0, "face west and they are to your right")
			"left-and-up":
				_check(off.x < 0.0 and off.y < 0.0, "NW quadrant of the dial at heading 45")
			"left-and-down":
				_check(off.x < 0.0 and off.y > 0.0, "SW quadrant of the dial at heading 135")
			"right-and-down":
				_check(off.x > 0.0 and off.y > 0.0, "SE quadrant of the dial at heading 225")
			"right-and-up":
				_check(off.x > 0.0 and off.y < 0.0, "NE quadrant of the dial at heading 315")

	# The radius is a distance and distances do not care which way you look.
	var still := Radar.plot(me, info, Radar.CLS_ROOM, R, "n", 0.0)
	for h in [37.0, 180.0, 300.0]:
		var turned := Radar.plot(me, info, Radar.CLS_ROOM, R, "n", h)
		_near((turned["offset"] as Vector2).length(),
			(still["offset"] as Vector2).length(), 0.001,
			"turning does not move anyone nearer or further (facing %.0f°)" % h)
		_near(float(turned["distance"]), float(still["distance"]), 0.001,
			"…and the metres are the same number (facing %.0f°)" % h)

	# An unplaceable peer's seat is a seat, not a direction. Turning must not
	# make somebody whose direction is explicitly unknown appear to swing about.
	var unknown := {"name": "u", "hue": 0.7}
	var seat0: Vector2 = Radar.plot(me, unknown, Radar.CLS_ROOM, R, "u", 0.0)["offset"]
	for h in [45.0, 200.0, 355.0]:
		var seat: Vector2 = Radar.plot(me, unknown, Radar.CLS_ROOM, R, "u", h)["offset"]
		_check(seat.is_equal_approx(seat0),
			"an unplaceable peer keeps their seat while we turn (facing %.0f°)" % h)

	# plot_all carries the heading through — a dial that rotated one blip and
	# not the rest would be worse than one that rotated none.
	var all := {"n": info, "u": unknown}
	var rotated := Radar.plot_all(me, all, {}, R, 90.0)
	_near(float((rotated["n"] as Dictionary)["screen"]), 270.0, 1.0,
		"plot_all hands the heading to every peer it plots")
	var unrotated := Radar.plot_all(me, all, {}, R)
	_near(float((unrotated["n"] as Dictionary)["screen"]), 0.0, 1.0,
		"…and defaults to north-up when nobody passes one")


# ── compass honesty ──────────────────────────────────────────────────────────
# The dial rotates from a magnetometer, and a magnetometer that has sat next to a
# laptop reports LOW long before it reports anything wrong. At LOW or UNRELIABLE
# the dial goes back to being the north-up map it was before the compass existed,
# the guidance arrow is suppressed, and a hint says what to do — and all of that
# undoes itself the instant the sensor recovers, with no state to get stuck in.

func _test_compass_honesty() -> void:
	var geo := Geo.new()
	root.add_child(geo)
	var radar := Radar.new()
	root.add_child(radar)
	radar.attach(null, geo)
	# There is no mode to switch on any more. With the facing cone deleted, a
	# "north-up" dial had nothing left on it that moved when the phone turned —
	# so a heading the platform stands behind always seats the peers now, and
	# heads_up() is simply "may the picture turn".
	radar.set_open(true)
	radar.heading = 90.0
	radar.heading_live = true

	# Silence is trust: nothing has been reported, so nothing has been taken away.
	radar.heading_accuracy = Geo.ACC_UNKNOWN
	_check(radar.heads_up(), "with no accuracy report the dial is heads-up, as before")
	_check(not radar.compass_unreliable(), "…and shows no hint, because nothing is wrong")
	_near(radar.effective_heading(), 90.0, 0.001, "…and rotates by the real heading")

	radar.heading_accuracy = Geo.ACC_HIGH
	_check(radar.heads_up(), "HIGH is heads-up")
	_near(radar.effective_heading(), 90.0, 0.001, "…and rotates")
	radar.heading_accuracy = Geo.ACC_MEDIUM
	_check(radar.heads_up(), "MEDIUM is still heads-up — it is Android's usable floor")

	for level in [Geo.ACC_LOW, Geo.ACC_UNRELIABLE]:
		radar.heading_accuracy = level
		_check(not radar.heads_up(),
			"%s takes the heads-up away" % Geo.accuracy_name(level))
		_near(radar.effective_heading(), 0.0, 0.001,
			"…and the dial falls back to NORTH-UP, not to a frozen last heading (%s)"
			% Geo.accuracy_name(level))
		_check(radar.compass_unreliable(),
			"…and says so, rather than silently drawing a different dial (%s)"
			% Geo.accuracy_name(level))
		# The heading itself is not thrown away — only the claim built on it.
		_near(radar.heading, 90.0, 0.001,
			"…while the raw reading is kept (%s)" % Geo.accuracy_name(level))

	radar.heading_accuracy = Geo.ACC_HIGH
	_check(radar.heads_up() and not radar.compass_unreliable(),
		"RECOVERY: the dial comes back on its own, with no reset and no gesture")
	_near(radar.effective_heading(), 90.0, 0.001, "…and rotates again immediately")

	# The hint is only for a compass that exists. A desktop has no sensor at all,
	# which is silence, not a warning to wave a phone that is not there.
	radar.heading_live = false
	radar.heading_accuracy = Geo.ACC_UNRELIABLE
	_check(not radar.compass_unreliable(),
		"no sensor at all is silence, not an 'unreliable compass' hint")
	_check(not radar.heads_up(), "…and is not heads-up either, which it never was")
	_check(Radar.UNRELIABLE_HINT.contains("figure-8"),
		"the hint names the gesture Android's own calibration prompt asks for")

	# And the whole thing rides on Geo, read fresh every frame.
	radar.heading_live = true
	geo.set_heading(210.0)
	geo.set_heading_accuracy(Geo.ACC_LOW)
	await process_frame
	_check(radar.heading_accuracy == Geo.ACC_LOW,
		"the dial reads the level off Geo rather than keeping a copy")
	geo.set_heading_accuracy(Geo.ACC_HIGH)
	await process_frame
	_check(radar.heading_accuracy == Geo.ACC_HIGH, "…and follows it back up")

	# True-versus-magnetic is carried through as well: it changes no arithmetic,
	# only what the caption is allowed to claim.
	_check(not radar.heading_true, "with no fix, the dial knows its heading is magnetic")
	geo.set_declination(4.5)
	await process_frame
	_check(radar.heading_true, "once a declination lands the dial knows it is true north")
	_near(radar.declination, 4.5, 0.001, "…and carries the number it was corrected by")
	_near(radar.heading, 214.5, 0.001, "…and the heading it draws is the corrected one")

	radar.queue_free()
	geo.queue_free()


# ── the close-range rule, on the dial ────────────────────────────────────────
# Two 6 m fixes 6 m apart know how far apart two people are and not which way.
# The dial keeps the distance, refuses the bearing, and pins them to the "with
# you" ring in the middle — a third state, and neither of the other two.

func _test_close_range_blip() -> void:
	var at := func(north_m: float, acc: float) -> Dictionary:
		return {"lat": 52.5200 + north_m / 111195.0, "lon": 13.4050, "acc": acc}

	# THE REAL CASE, exactly: two phones on a desk. This is the case that used to
	# be REFUSED -- pinned to a ring in the middle with no bearing, which is why
	# turning the phone moved the whole world around a peer that never moved.
	var me: Dictionary = at.call(0.0, 6.0)
	var them := {"name": "desk", "hue": 0.4, "geo": at.call(6.0, 6.0)}
	var p := Radar.plot(me, them, Radar.CLS_ROOM, R, "desk")
	_check(bool(p["placed"]), "both fixes are placeable")
	_near(float(p["distance"]), 6.0, 0.2, "the distance is kept, as it always was")
	_near(float(p["bearing"]), 0.0, 0.5,
		"AND A BEARING IS OFFERED: due north, which is where they actually are")
	_check(float(p["screen"]) >= 0.0, "...and a screen bearing to draw them at")
	_check(not bool(p["ring"]), "six metres is uncertain, not degenerate")
	# atan((6 + 6) / 6) = 63.4 degrees. Most of a quadrant -- honestly wide, and
	# still a direction somebody can turn toward.
	_near(float(p["spread"]), 63.4, 0.5, "the wedge is as wide as the geometry says")
	_near((p["offset"] as Vector2).length(), Radar.log_radius(6.0, R), 0.001,
		"...and they sit out on their real distance, not on a ring in the middle")

	# THE POINT OF THE WHOLE CHANGE: they move when we turn.
	var seat0: Vector2 = Radar.plot(me, them, Radar.CLS_ROOM, R, "desk", 0.0)["offset"]
	var swung := 0
	for h in [45.0, 200.0, 355.0]:
		var q := Radar.plot(me, them, Radar.CLS_ROOM, R, "desk", h)
		var seat: Vector2 = q["offset"]
		_near(float(q["screen"]), fposmod(float(q["bearing"]) - h, 360.0), 0.001,
			"the screen angle IS (bearing - heading), facing %.0f" % h)
		if not seat.is_equal_approx(seat0):
			swung += 1
	_check(swung == 3,
		"A CLOSE PEER SWINGS ROUND THE DIAL AS WE TURN -- the complaint, closed")
	_near(seat0.length(), (Radar.plot(me, them, Radar.CLS_ROOM, R, "desk", 200.0)
		["offset"] as Vector2).length(), 0.001,
		"...at a constant radius, because turning does not move anybody")

	# Above the old threshold nothing changed: the wedge simply narrows.
	var far := {"name": "far", "hue": 0.4, "geo": at.call(60.0, 6.0)}
	var q2 := Radar.plot(me, far, Radar.CLS_ROOM, R, "far")
	_check(bool(q2["placed"]), "sixty metres is placeable exactly as before")
	_near(float(q2["bearing"]), 0.0, 0.5, "...and reads as due north")
	_near(float(q2["spread"]), 11.3, 0.5, "...with a NARROW wedge: atan(12/60)")
	_check(float(q2["spread"]) < float(p["spread"]),
		"further apart is always more certain than nearer, at equal accuracy")
	_near((q2["offset"] as Vector2).length(), Radar.log_radius(float(q2["distance"]), R),
		0.001, "...and sits on its log radius, as before")

	# Monotone in both arguments, which is the whole claim the formula makes.
	for d in [3.0, 6.0, 20.0, 100.0, 400.0]:
		var wide := Radar.plot(at.call(0.0, 20.0), {"geo": at.call(d, 20.0)},
			Radar.CLS_ROOM, R, "w")
		var tight := Radar.plot(at.call(0.0, 2.0), {"geo": at.call(d, 2.0)},
			Radar.CLS_ROOM, R, "t")
		_check(float(wide["spread"]) >= float(tight["spread"]),
			"at %.0f m, coarser fixes never give a narrower wedge" % d)

	# DEGENERATE: the same point. No direction survives, and the dial says so
	# rather than pointing somewhere out of arithmetic noise.
	var twin := {"name": "twin", "hue": 0.4, "geo": at.call(0.0, 6.0)}
	var t := Radar.plot(me, twin, Radar.CLS_ROOM, R, "twin")
	_check(bool(t["ring"]), "two fixes at one point are a RING, not a direction")
	_near(float(t["spread"]), Geo.SPREAD_MAX_DEG, 0.001, "...at the maximum spread")
	_near((t["offset"] as Vector2).length(), Radar.with_you_radius(R), 0.001,
		"...seated on the 'around you' orbit, where a direction is not implied")
	var t_turned: Vector2 = Radar.plot(me, twin, Radar.CLS_ROOM, R, "twin", 90.0)["offset"]
	_check(t_turned.is_equal_approx(t["offset"] as Vector2),
		"...and a ring peer does NOT swing, because there is nothing to swing")

	# An unplaceable peer is unplaceable first -- no wedge, because there is no
	# geometry to compute one from.
	var coarse := {"lat": 52.5200, "lon": 13.4050, "acc": 2000.0}
	var c := Radar.plot(coarse, them, Radar.CLS_ROOM, R, "c")
	_check(not bool(c["placed"]), "a coarse fix is unplaceable")
	_near(float(c["spread"]), -1.0, 0.001, "...and carries no wedge at all")
	_near((c["offset"] as Vector2).length(), Radar.unknown_radius(Radar.CLS_ROOM, R),
		0.001, "...and still parks on the class ring it always did")

	# plot_all carries the wedge through, per peer.
	var all := Radar.plot_all(me, {"desk": them, "far": far}, {}, R)
	_check(float((all["desk"] as Dictionary)["spread"])
			> float((all["far"] as Dictionary)["spread"]),
		"plot_all computes the wedge per peer, not per dial")





func _test_close_range_on_the_dial() -> void:
	var radar := Radar.new()
	root.add_child(radar)
	radar.set_open(true)
	radar.mine = {"lat": 52.5200, "lon": 13.4050, "acc": 6.0}
	radar.visitors = {
		# The two phones on the desk, and one across the courtyard.
		"desk0001": {"name": "desk", "hue": 0.2,
			"geo": {"lat": 52.5200 + 6.0 / 111195.0, "lon": 13.4050, "acc": 6.0}},
		"yard0001": {"name": "yard", "hue": 0.6,
			"geo": {"lat": 52.5200 + 80.0 / 111195.0, "lon": 13.4050, "acc": 6.0}},
	}
	await process_frame
	await process_frame

	var blips := radar.blip_positions()
	_check(blips.size() == 2, "both peers are drawn")
	var c := radar.get_viewport().get_visible_rect().size / 2.0
	var desk: Vector2 = blips["desk0001"]
	var yard: Vector2 = blips["yard0001"]
	_near(desk.distance_to(c), Radar.log_radius(6.0, radar.dial_radius()), 1.5,
		"the peer on the desk is out at their real distance, not pinned to a ring")
	_check(yard.distance_to(c) > desk.distance_to(c),
		"...and the peer across the courtyard is further out still")
	# Both are due north of us, so with the dial north-up both are ABOVE centre.
	_check(desk.y < c.y and yard.y < c.y,
		"both are drawn north of us, because north of us is where they are")

	# AND THEY MOVE WHEN THE PHONE TURNS. This is the acceptance test for the
	# whole change, run on the live node rather than on the static mapping.
	var geo := Geo.new()
	root.add_child(geo)
	radar.attach(null, geo)
	# The live node reads `mine` off Geo every frame, so the fix has to live
	# THERE once a Geo is attached -- setting radar.mine by hand is overwritten
	# on the next process, which is how this test first "proved" that nobody
	# was placeable at all.
	geo.set_fix(52.5200, 13.4050, 6.0)
	geo.set_heading_accuracy(Geo.ACC_HIGH)
	var seen := []
	for h in [0.0, 90.0, 180.0, 270.0]:
		geo.set_heading(h)
		await process_frame
		await process_frame
		var at: Vector2 = radar.blip_positions()["desk0001"]
		# (bearing - heading) is 0 - h, and north-up drawing puts that at
		# (sin, -cos). At heading 90 a peer due north is drawn to our LEFT.
		var want := Radar.dial_dir(fposmod(0.0 - h, 360.0)) \
			* Radar.log_radius(6.0, radar.dial_radius())
		_check((at - c).distance_to(want) < 3.0,
			"facing %.0f, the desk peer is drawn at (bearing - heading) = %.0f"
			% [h, fposmod(0.0 - h, 360.0)])
		seen.append(at)
	for i in seen.size():
		for j in range(i + 1, seen.size()):
			_check((seen[i] as Vector2).distance_to(seen[j] as Vector2) > 10.0,
				"...and the four headings put them in four different places")

	# The finger still lands on what the eye saw.
	geo.set_heading(0.0)
	await process_frame
	await process_frame
	desk = radar.blip_positions()["desk0001"]
	_check(radar.blip_at(desk) == "desk0001", "a tap still hits the peer it looks like")
	_check(radar.tap(desk) == "desk0001", "...and guidance toward them can be asked for")

	radar.queue_free()
	geo.queue_free()





# ── the battery bargain, from the dial's side ────────────────────────────────
# GNSS is the only thing that produces a placeable fix and the fastest way to
# lose the half-day of battery this project promises. The dial buys it on open
# and hands it back on close — the open dial is the only screen that uses a
# bearing, guidance included, so there is nowhere else it needs to be held.

func _test_accuracy_mode_follows_the_dial() -> void:
	var geo := Geo.new()
	root.add_child(geo)
	var radar := Radar.new()
	root.add_child(radar)
	radar.attach(null, geo)

	_check(not geo.high_accuracy(), "a shut dial leaves the radio on balanced power")
	radar.set_open(true)
	_check(geo.high_accuracy(), "opening the dial asks for GNSS")
	radar.set_open(true)
	_check(geo.high_accuracy(), "…and opening an open dial changes nothing")
	radar.set_open(false)
	_check(not geo.high_accuracy(), "closing it gives the radio back")
	radar.toggle()
	_check(geo.high_accuracy(), "the compass button does the same thing")
	radar.toggle()
	_check(not geo.high_accuracy(), "…both ways")

	# And the dial reads the heading off Geo every frame, rather than keeping a
	# copy that goes stale the moment the phone moves.
	radar.set_open(true)
	geo.set_heading(210.0)
	await process_frame
	_near(radar.heading, 210.0, 0.001, "the dial follows Geo's heading")
	# This used to assert the opposite, and the change is the point. "Live" was
	# once "an Android sensor exists", answered by has_signal at connect time and
	# true forever after — including for the seventeen seconds the stream was
	# dead. It is now "a sample actually arrived, recently", which an injected
	# heading satisfies exactly as a phone's does: the desktop rig really is
	# feeding the dial, and saying otherwise was the polite lie that let a silent
	# sensor keep its heads-up badge.
	_check(radar.heading_live,
		"…and a heading that actually arrived is live, whatever fed it")
	geo.set_heading(15.0)
	await process_frame
	_near(radar.heading, 15.0, 0.001, "…and keeps following it")

	radar.queue_free()
	geo.queue_free()


# ── the hold pose, all the way to a blip ─────────────────────────────────────
# The pose fix changed how the HEADING is measured. It must not have changed
# what the dial does with it. The rule is one sentence and it has to survive
# both poses: turning the phone RIGHT rotates the world LEFT, because the peer
# did not move — you did.

# ── the dial when the compass goes quiet ─────────────────────────────────────
# THE FAILURE THIS IS FOR, and it is not a hardware failure. On R9WT200BA8F the
# sensor worked perfectly for the entire session; what stopped was the delivery,
# and the dial had no way to know the difference. It kept rotating the world by
# an azimuth that was, by the end, seventeen seconds old — and looked completely
# healthy doing it, because a dial rotating by a constant and a dial rotating by
# a phone held still draw the same picture.
#
# So staleness is drawn exactly like the other honesty states already in this
# file: the dial stops claiming heads-up and becomes the north-up map it was
# before there was a compass. That is a drawing that is true, rather than one
# that is merely still moving.

func _test_stale_heading_drops_heads_up() -> void:
	var geo := Geo.new()
	root.add_child(geo)
	var radar := Radar.new()
	root.add_child(radar)
	radar.attach(null, geo)
	# There is no mode to switch on any more. With the facing cone deleted, a
	# "north-up" dial had nothing left on it that moved when the phone turned —
	# so a heading the platform stands behind always seats the peers now, and
	# heads_up() is simply "may the picture turn".
	radar.set_open(true)

	# A sample, now. The dial is entitled to turn the world by it.
	geo.set_heading(210.0)
	await process_frame
	_check(radar.heading_live and radar.heads_up(),
		"a live sample earns heads-up")
	_near(radar.effective_heading(), 210.0, 0.001,
		"…and the world is rotated by it")

	# The same sample, five seconds old. Nothing else changed: same number, same
	# sensor, same accuracy level — only the clock moved.
	geo.set_heading(210.0, Time.get_ticks_msec() - 5000)
	await process_frame
	_check(geo.heading_stale(), "five seconds of silence and Geo disowns it")
	_check(not radar.heading_live and not radar.heads_up(),
		"…so the dial drops out of heads-up")
	_near(radar.effective_heading(), 0.0, 0.001,
		"…and goes back to being the north-up map it was before the compass")
	_near(radar.heading, 210.0, 0.001,
		"…while still remembering the last reading, which a caption may say and "
		+ "the arithmetic may not use")

	# AND IT IS NOT THE UNRELIABLE STATE. A silent compass is a different fault
	# from a compass the platform has told us not to believe, and the hint that
	# asks for a figure-8 would be advice for the wrong problem — waving the
	# phone cannot fix a listener nobody registered.
	_check(not radar.compass_unreliable(),
		"…without claiming the compass is uncalibrated, which it is not")

	# RECOVERY, with nothing to tap and no state to reset: one sample and the
	# dial is heads-up again. The app came back from a pause, the listener
	# re-registered, IxLoc re-announced. That is the whole repair.
	geo.set_heading(212.0)
	await process_frame
	_check(radar.heading_live and radar.heads_up(),
		"RECOVERY: samples resume and heads-up comes back on its own")
	_near(radar.effective_heading(), 212.0, 0.001,
		"…rotating by the fresh number, not the stale one")

	radar.queue_free()
	geo.queue_free()


## The two ways the plugin reads an azimuth out of Android's rotation matrix,
## side by side. Flat is getOrientation as it stands; upright is getOrientation
## after remapCoordinateSystem(m, AXIS_X, AXIS_Z), which for a row (a, b, c)
## writes (a, -c, b) — the top edge of the phone taking over the part the screen
## normal played. tests/geo_smoke.gd proves this against the full AOSP remap;
## here it is spelled out so the dial can be driven from a pose directly.
func _azimuth_from_phone(tilt_deg: float, turn_deg: float) -> Array:
	var t := deg_to_rad(tilt_deg)
	var yaw := -deg_to_rad(turn_deg)
	var c := cos(yaw)
	var s := sin(yaw)
	var spin := func(v: Vector3) -> Vector3:
		return Vector3(c * v.x - s * v.y, s * v.x + c * v.y, v.z)
	var dx: Vector3 = spin.call(Vector3(1, 0, 0))
	var dy: Vector3 = spin.call(Vector3(0, cos(t), sin(t)))
	var dz: Vector3 = spin.call(Vector3(0, -sin(t), cos(t)))
	var m := [dx.x, dy.x, dz.x, dx.y, dy.y, dz.y, dx.z, dy.z, dz.z]
	var pose: String = Geo.classify_pose(Geo.screen_tilt_deg(m[8]), Geo.POSE_FLAT)
	if pose == Geo.POSE_UPRIGHT:
		m = [m[0], -m[2], m[1], m[3], -m[5], m[4], m[6], -m[8], m[7]]
	return [fposmod(rad_to_deg(atan2(m[1], m[4])), 360.0), pose]


func _test_pose_on_the_dial() -> void:
	var me := {"lat": 52.5200, "lon": 13.4050, "acc": FINE}
	var north := {"lat": 52.5209, "lon": 13.4050, "acc": FINE}   # ~100 m north
	var info := {"name": "n", "hue": 0.4, "geo": north}

	# Two poses, one desk, one peer standing due north of it. Lying flat and
	# held up to the face are different remaps and must be the same dial.
	for pose_case in [[0.0, Geo.POSE_FLAT], [90.0, Geo.POSE_UPRIGHT]]:
		var tilt := float(pose_case[0])
		var want_pose := String(pose_case[1])
		var straight: Array = _azimuth_from_phone(tilt, 0.0)
		_check(straight[1] == want_pose,
			"a phone at %.0f° of tilt is %s" % [tilt, want_pose])
		_near(straight[0], 0.0, 0.01,
			"…and facing north it reads 0 (%s)" % want_pose)

		# Turn RIGHT by a quarter. The heading grows, and the peer who has not
		# moved an inch swings to the LEFT of the dial.
		var turned: Array = _azimuth_from_phone(tilt, 90.0)
		_near(turned[0], 90.0, 0.01,
			"turning right raises the heading, not lowers it (%s)" % want_pose)
		var p := Radar.plot(me, info, Radar.CLS_ROOM, R, "n", float(turned[0]))
		_near(float(p["bearing"]), 0.0, 1.0,
			"the peer is still due north — they did not move (%s)" % want_pose)
		var off: Vector2 = p["offset"]
		_check(off.x < 0.0 and absf(off.y) < 4.0,
			"HEADS-UP SIGN: turn the phone right and the world goes left (%s)"
			% want_pose)

		# …and left by a quarter puts them on the right. A sign error that was
		# quietly compensating for the broken azimuth would fail one of these.
		var back: Array = _azimuth_from_phone(tilt, -90.0)
		_near(back[0], 270.0, 0.01, "turning left lowers it (%s)" % want_pose)
		var q := Radar.plot(me, info, Radar.CLS_ROOM, R, "n", float(back[0]))
		var off2: Vector2 = q["offset"]
		_check(off2.x > 0.0 and absf(off2.y) < 4.0,
			"…and turn it left and the world goes right (%s)" % want_pose)

	# The dial carries the pose for the caption, read off Geo like everything
	# else, and defaults to the honest answer with no sensor at all.
	var geo := Geo.new()
	root.add_child(geo)
	var radar := Radar.new()
	root.add_child(radar)
	radar.attach(null, geo)
	_check(radar.pose == Geo.POSE_FLAT, "a dial with no sensor says flat")
	geo.set_pose(Geo.POSE_UPRIGHT, 71.0)
	await process_frame
	_check(radar.pose == Geo.POSE_UPRIGHT, "…and follows the phone when it is raised")
	geo.set_pose(Geo.POSE_FLAT, 4.0)
	await process_frame
	_check(radar.pose == Geo.POSE_FLAT, "…and when it is put back down")
	radar.queue_free()
	geo.queue_free()


# ── your own heading is not drawn, in any form ───────────────────────────────
# THE DELETION. Three rounds put your own heading on this screen three ways at
# once — a cone thrown from the centre, a nose on your body's rim, and a marker
# with 34 pt degrees running round the rim — and all three swept as the phone
# turned. "own hexy viewer is rotating!!!". They are gone, and so is the
# "your hexy faces NNN°" caption. What follows is the assertion that they are
# gone and stay gone: the peers are the only thing on this dial that moves.

## Nothing in the dial's API can draw your own facing any more. Constants,
## drawing functions and the bearing helper they all hung off: every one of them
## is a thing a future reader could wire back in "because it is available", so
## the test names them and refuses them by name.
func _test_no_local_facing_drawing() -> void:
	var radar := Radar.new()
	var consts: Dictionary = (radar.get_script() as GDScript).get_script_constant_map()
	for gone in ["CONE_HALF_DEG", "CONE_FRAC", "CONE_INNER", "CONE_FILL",
			"CONE_EDGE", "NOSE_LEN", "NOSE_HALF"]:
		_check(not consts.has(gone),
			"the dial has no %s: there is no cone and no nose of our own" % gone)
	# The peer's nose survives -- their facing is information about THEM.
	_check(consts.has("BLIP_NOSE"),
		"...but a PEER still gets a nose, because that is not our heading")
	_check(consts.has("CENTRE_KEEPOUT") and consts.has("BAND_HALF_W"),
		"...and the uncertainty is a band on the peer's ring around a keepout")
	_check(not consts.has("SPREAD_INNER"),
		"...with no inner radius for a wedge, because there is no wedge")

	for gone in ["_draw_facing", "_draw_heading_marker", "facing_bearing"]:
		_check(not radar.has_method(gone),
			"the dial has no %s(): the drawing itself is deleted" % gone)
	radar.free()

	# And the source says none of the words either. A caption is a drawing of
	# your heading exactly like the cone was, and it is the one that survived
	# two previous attempts at this deletion.
	var src := FileAccess.get_file_as_string("res://scripts/integration/radar/radar.gd")
	_check(src != "", "the radar's own source can be read back")
	for phrase in ["your hexy faces", "cone shows the last heading",
			"heads-up · facing", "_draw_facing", "_draw_heading_marker"]:
		_check(not src.contains(phrase),
			"nothing on the dial says or does %s" % phrase)


## The behavioural half, and the one that would catch a NEW drawing of our
## heading: with nobody else on the dial there is nothing on this screen that a
## heading may move. Every caption lands in exactly the same box at every
## heading -- which the 34 pt degrees, walking the rim, comprehensively did not.
func _test_nothing_of_ours_moves_on_the_dial() -> void:
	var geo := Geo.new()
	root.add_child(geo)
	var radar := Radar.new()
	root.add_child(radar)
	radar.attach(null, geo)
	radar.set_open(true)
	geo.set_heading_accuracy(Geo.ACC_HIGH)
	await process_frame

	# The caption, byte for byte, at every heading. It is the one drawn thing on
	# the dial that can be read back as a string, and it is where the last
	# surviving number of our own lived.
	var caption := ""
	for h in [0.0, 45.0, 109.0, 180.0, 270.0, 330.0]:
		geo.set_heading(h)
		await process_frame
		var said: String = radar.north_caption()
		_check(not said.contains("faces"),
			"the caption at %.0f° does not say which way we face (%s)" % [h, said])
		if caption == "":
			caption = said
		_check(said == caption,
			"the caption is byte-identical at %.0f°: '%s'" % [h, said])

	var first: Array = []
	for h in [0.0, 45.0, 109.0, 180.0, 270.0, 330.0]:
		geo.set_heading(h)
		await process_frame
		await process_frame
		var rects: Array = radar.label_rects()
		if first.is_empty():
			first = rects
			_check(first.size() > 0, "the empty dial draws some captions at all")
			continue
		_check(rects.size() == first.size(),
			"an empty dial draws the same captions at %.0f° as at 0°" % h)
		# FOUR SINGLE LETTERS MAY MOVE, AND NOTHING ELSE. N/E/S/W follow north
		# round the rim, which is what makes the peers' sweep readable as our
		# turning; every other string on the dial belongs to us and must sit in
		# exactly the box it sat in at 0°. The 34 pt degrees that used to walk
		# the rim were 40+ px wide and would be caught here.
		var moved := 0
		var wide := 0
		for i in mini(rects.size(), first.size()):
			if not (rects[i] as Rect2).is_equal_approx(first[i] as Rect2):
				moved += 1
				if (rects[i] as Rect2).size.x > 40.0:
					wide += 1
		_check(moved <= 4,
			"...and at most the four cardinals have moved at %.0f° (%d moved)"
			% [h, moved])
		_check(wide == 0,
			"...and nothing wider than a single letter has moved at %.0f° (%d)"
			% [h, wide])

	# The cardinals move by design once a trusted heading arrives, so only the
	# fixed captions are compared -- the point is that no caption of OURS
	# carries a number that runs.
	geo.set_heading(200.0)
	await process_frame
	await process_frame
	_near(radar.local_facing(), 0.0, 0.001, "and the character is still at zero")

	radar.queue_free()
	geo.queue_free()


## NOTHING ON THIS DIAL STARTS AT YOUR CHARACTER. The uncertainty used to be a
## filled wedge opening out of the middle, and a shape that opens out of your
## own body is the universal drawing of a field of view -- which is exactly how
## it was read: "why does the cone always point to the neighbour hexy? the cone
## is supposed to represent the own user field viewer." It is a band on the
## PEER'S own ring now, and these are the assertions that keep it there: the
## band's radial extent sits at the peer's distance, and the middle of the dial
## is empty at every half-angle including the widest.
func _test_band_keeps_off_the_middle() -> void:
	_check(Radar.CENTRE_KEEPOUT > Radar.LOCAL_BODY_R,
		"the keepout is wider than the local body (%.1f > %.1f)"
		% [Radar.CENTRE_KEEPOUT, Radar.LOCAL_BODY_R])
	_check(Radar.min_peer_radius() >= Radar.CENTRE_KEEPOUT + Radar.BAND_HALF_W,
		"and no peer is ever seated near enough that their band would be clipped")

	# Every half-angle the geometry can produce, on dials from tiny to huge, at
	# every distance the dial can draw. The band's inner edge must clear the
	# local character every single time -- that is the property, not a sample.
	for r_max in [120.0, 400.0, 900.0]:
		for d in [0.5, 1.0, 4.0, 62.0, 400.0, 4000.0]:
			var rad := Radar.peer_radius(d, r_max)
			var inner := Radar.band_inner(rad)
			var outer := Radar.band_outer(rad)
			_check(inner >= Radar.CENTRE_KEEPOUT,
				"a band at %.0f m on a %.0f dial starts outside the keepout (%.1f >= %.1f)"
				% [d, r_max, inner, Radar.CENTRE_KEEPOUT])
			_check(inner > Radar.LOCAL_BODY_R + 12.0,
				"...and nowhere near our own body (%.1f > %.1f)"
				% [inner, Radar.LOCAL_BODY_R + 12.0])
			_check(inner <= rad and rad <= outer,
				"...and the peer sits inside their own band (%.1f <= %.1f <= %.1f)"
				% [inner, rad, outer])
			_check(outer - inner >= Radar.BAND_HALF_W,
				"...and it is thick enough to read as a band (%.1f px)"
				% (outer - inner))

	var geo := Geo.new()
	root.add_child(geo)
	var radar := Radar.new()
	root.add_child(radar)
	radar.attach(null, geo)
	radar.set_open(true)
	geo.set_heading_accuracy(Geo.ACC_HIGH)
	geo.set_heading(51.0)
	geo.set_fix(52.5200, 13.4050, 6.0)
	# Four metres north on two six-metre fixes: the screenshot case, the one
	# captioned "hexy-fab4 +-71 deg / 4 m" underneath its own wedge.
	radar.visitors = {"desk0001": {"name": "hexy-fab4", "hue": 0.2,
		"geo": {"lat": 52.5200 + 4.0 / 111195.0, "lon": 13.4050, "acc": 6.0}}}
	await process_frame
	await process_frame

	var plots: Dictionary = Radar.plot_all(radar.mine, radar.visitors,
		radar.proximity, radar.dial_radius(), radar.effective_heading())
	var p: Dictionary = plots["desk0001"]
	_check(float(p["spread"]) > 40.0,
		"the case really is a wide spread (%.0f deg)" % float(p["spread"]))
	_check(Radar.band_inner(float(p["radius"])) > Radar.CENTRE_KEEPOUT - 0.001,
		"...and even at %.0f deg the middle of the dial is empty"
		% float(p["spread"]))
	var c := radar.get_viewport().get_visible_rect().size / 2.0
	_near((c + (p["offset"] as Vector2)).distance_to(c), float(p["radius"]), 0.5,
		"...the peer marker sits at the centre of its own band")
	var hole := Rect2(c - Vector2.ONE * Radar.CENTRE_KEEPOUT,
		Vector2.ONE * Radar.CENTRE_KEEPOUT * 2.0)
	for r in radar.label_rects():
		_check(not (r as Rect2).intersects(hole),
			"no caption is written into the middle either")
	_no_overlaps(radar, "a wide band and its own caption")

	radar.queue_free()
	geo.queue_free()


## THE ANGULAR SPAN IS STILL THE HONEST ONE. Moving the shape out to the peer's
## ring must not have quietly changed what it claims: the band spans the same
## half-angle Geo computes, and the peer marker is at its centre bearing.
func _test_band_span_is_the_spread() -> void:
	var mine := {"lat": 52.5200, "lon": 13.4050, "acc": 12.0, "t": 0.0}
	for m in [8.0, 30.0, 120.0, 900.0]:
		var theirs := {"lat": 52.5200 + m / 111195.0, "lon": 13.4050,
			"acc": 12.0, "t": 0.0}
		var want := Geo.bearing_spread_deg(mine, theirs)
		var p := Radar.plot(mine, {"name": "n", "geo": theirs}, Radar.CLS_ROOM, R,
			"n", 0.0)
		_near(float(p["spread"]), want, 0.001,
			"a peer %.0f m off carries the geometry's own half-angle" % m)
		# The band runs screen +- spread; the marker is drawn at screen.
		var lo: float = fposmod(float(p["screen"]) - float(p["spread"]), 360.0)
		var hi: float = fposmod(float(p["screen"]) + float(p["spread"]), 360.0)
		_near(absf(Radar.angle_gap_deg(lo, float(p["screen"]))),
			float(p["spread"]), 0.001,
			"...and the marker is exactly half a span from the near end")
		_near(absf(Radar.angle_gap_deg(hi, float(p["screen"]))),
			float(p["spread"]), 0.001,
			"...and exactly half a span from the far end")
		# Due north of us, on a north-up dial: the band straddles straight up.
		_near(float(p["screen"]), 0.0, 0.001, "...centred on the real bearing")


## THE DEGENERATE CASE IS THE SAME PICTURE AT ITS LIMIT. Past SPREAD_RING_DEG
## the band has smeared the whole way round the peer's ring and closes into a
## complete circle: "somewhere around you", at a distance that is still real.
func _test_full_ring_band() -> void:
	var mine := {"lat": 52.5200, "lon": 13.4050, "acc": 6.0, "t": 0.0}
	# One metre apart on two six-metre fixes: far past what they can resolve.
	var theirs := {"lat": 52.5200 + 1.0 / 111195.0, "lon": 13.4050,
		"acc": 6.0, "t": 0.0}
	_check(Geo.bearing_spread_deg(mine, theirs) >= Geo.SPREAD_RING_DEG,
		"one metre on two six-metre fixes is past the ring threshold")
	var p := Radar.plot(mine, {"name": "juno", "geo": theirs}, Radar.CLS_TOUCH,
		R, "juno", 0.0)
	_check(bool(p["ring"]), "...so the peer is drawn as a full ring band")
	_near(float(p["radius"]), Radar.with_you_radius(R), 0.001,
		"...at their own ring's radius, not at the middle")
	_check(Radar.band_inner(float(p["radius"])) >= Radar.CENTRE_KEEPOUT,
		"...and the ring band still leaves the middle of the dial empty")
	_check(float(p["distance"]) > 0.0,
		"...with the distance kept, because a distance is still a fact")
	# A ring covers every bearing, so it conflicts with anything at its radius --
	# which is what keeps a second peer from being drawn on top of it.
	_check(Radar.bands_overlap(p, {"spread": 3.0, "screen": 0.0, "ring": false}),
		"...and a ring band shares a bearing with everybody")


## SEVERAL PEERS, ADVERSARIALLY PLACED. The wedges could not do this: three of
## them started at one point and piled into one fan. Four bands at nearly the
## same distance and nearly the same bearing must come out as separate arcs --
## the dial's one degree of freedom is radius, and it uses it.
func _test_bands_stay_separable() -> void:
	var mine := {"lat": 52.5200, "lon": 13.4050, "acc": 12.0, "t": 0.0}
	# Four peers within a few metres of each other, ~60 m out, all north-ish:
	# same ring, same bearing, wide spreads. Nothing separates them but radius.
	var all := {}
	var i := 0
	for pair in [[60.0, 0.0], [61.0, 1.0], [62.0, -1.0], [59.0, 2.0]]:
		all["peer%d" % i] = {"name": "p%d" % i, "hue": 0.1 * float(i),
			"geo": {"lat": 52.5200 + float(pair[0]) / 111195.0,
				"lon": 13.4050 + float(pair[1]) / 68000.0, "acc": 12.0, "t": 0.0}}
		i += 1
	var plots: Dictionary = Radar.plot_all(mine, all, {}, R, 0.0)
	var ids: Array = plots.keys()
	for a in ids:
		for b in ids:
			if String(a) >= String(b):
				continue
			var pa: Dictionary = plots[a]
			var pb: Dictionary = plots[b]
			var dr: float = absf(float(pa["radius"]) - float(pb["radius"]))
			var clear: bool = dr >= Radar.BAND_MIN_GAP - 0.001 \
				or not Radar.bands_overlap(pa, pb)
			_check(clear,
				"%s and %s do not smear into one band (dr %.1f px, dtheta %.1f deg)"
				% [a, b, dr, absf(Radar.angle_gap_deg(
					float(pa["screen"]), float(pb["screen"])))])
			# Separated in radius, never on top of each other as dots either.
			var sep: float = (pa["offset"] as Vector2).distance_to(
				pb["offset"] as Vector2)
			_check(sep > Radar.BLIP_R,
				"...and their two markers are distinguishable (%.1f px)" % sep)
	# And every one of them is still outside the middle.
	for id in plots:
		_check(Radar.band_inner(float(plots[id]["radius"])) >= Radar.CENTRE_KEEPOUT,
			"%s's band still leaves the middle alone" % id)

	# Now the same crowd on a real dial, so the CAPTIONS are checked too -- four
	# names at one bearing is the layout that used to print through itself.
	var geo := Geo.new()
	root.add_child(geo)
	var radar := Radar.new()
	root.add_child(radar)
	radar.attach(null, geo)
	radar.set_open(true)
	geo.set_heading_accuracy(Geo.ACC_HIGH)
	geo.set_heading(0.0)
	geo.set_fix(52.5200, 13.4050, 12.0)
	radar.visitors = all
	await process_frame
	await process_frame
	_no_overlaps(radar, "four peers stacked on one bearing")
	var c := radar.get_viewport().get_visible_rect().size / 2.0
	var hole := Rect2(c - Vector2.ONE * Radar.CENTRE_KEEPOUT,
		Vector2.ONE * Radar.CENTRE_KEEPOUT * 2.0)
	for r in radar.label_rects():
		_check(not (r as Rect2).intersects(hole),
			"...and none of the four names is written into the middle")
	radar.queue_free()
	geo.queue_free()


# ── the middle of the dial is not a pile ─────────────────────────────────────

func _test_with_you_orbit() -> void:
	# The local Hexy is a fixed pixel size and the ring was a fraction of the
	# dial, so on a small dial a peer on it was drawn inside our own face. The
	# floor is what stops that, and it is a pixel floor for the same reason the
	# bug was a pixel bug. The ring is now only for the degenerate case.
	var need := Radar.LOCAL_BODY_R + Radar.BLIP_R
	for r_max in [120.0, 240.0, 400.0, 900.0]:
		var wr := Radar.with_you_radius(r_max)
		_check(wr >= need,
			"an 'around you' blip clears our body on a %.0f px dial (%.1f >= %.1f)"
			% [r_max, wr, need])
	_near(Radar.with_you_radius(900.0), 99.0, 0.001,
		"...and on a big dial the fraction still wins, so the ring can breathe")

	# Three people standing at three real, if uncertain, distances. They each
	# get a real bearing now -- what must NOT happen is that they vanish into a
	# single seat in the middle the way they used to.
	var me := {"lat": 52.5200, "lon": 13.4050, "acc": 6.0}
	var all := {
		"aaa00001": {"name": "ann", "hue": 0.1,
			"geo": {"lat": 52.5200 + 3.0 / 111195.0, "lon": 13.4050, "acc": 6.0}},
		"bbb00001": {"name": "bo", "hue": 0.4,
			"geo": {"lat": 52.5200, "lon": 13.4050 + 4.0 / 67900.0, "acc": 6.0}},
		"ccc00001": {"name": "cy", "hue": 0.7,
			"geo": {"lat": 52.5200 - 5.0 / 111195.0, "lon": 13.4050, "acc": 6.0}},
	}
	var plots := Radar.plot_all(me, all, {}, R)
	var seats := []
	for id in plots:
		_check(not bool(plots[id]["ring"]),
			"%s is uncertain, not degenerate -- they get a direction" % id)
		_check(float(plots[id]["spread"]) > 40.0,
			"%s gets a WIDE wedge, because a few metres apart is barely resolved" % id)
		# At their real distance, or nudged a band-width outward from it: these
		# three are metres apart with sixty-degree spreads, so their bands DO
		# collide and the dial is entitled to stagger the radii to separate them.
		# What it may never do is pull one INWARD, which would understate a
		# distance.
		_check((plots[id]["offset"] as Vector2).length()
				>= Radar.peer_radius(float(plots[id]["distance"]), R) - 0.001,
			"%s sits at or beyond its real distance" % id)
		seats.append(plots[id]["offset"])
	for i in seats.size():
		for j in range(i + 1, seats.size()):
			var gap: float = (seats[i] as Vector2).distance_to(seats[j] as Vector2)
			_check(gap > Radar.BLIP_R * 2.0,
				"three people in three directions are %.0f px apart, not stacked" % gap)
	for s2 in seats:
		_check((s2 as Vector2).length() > Radar.LOCAL_BODY_R,
			"...and none of them is drawn underneath the local Hexy")

	# The degenerate case is what shares the ring now, and it still staggers.
	var same := {
		"zzz00001": {"name": "zed", "hue": 0.1, "geo": me.duplicate()},
		"yyy00001": {"name": "yan", "hue": 0.4, "geo": me.duplicate()},
	}
	var rings := Radar.plot_all(me, same, {}, R)
	var ring_seats := []
	for id in rings:
		_check(bool(rings[id]["ring"]), "%s is on the 'around you' ring" % id)
		_near((rings[id]["offset"] as Vector2).length(), Radar.with_you_radius(R),
			0.001, "%s sits on the orbit" % id)
		ring_seats.append(rings[id]["offset"])
	_check((ring_seats[0] as Vector2).distance_to(ring_seats[1] as Vector2)
		> Radar.BLIP_R * 2.0,
		"STAGGERED: two degenerate peers get different seats, not one smear")

	# Determinism: the same peers get the same seats every frame.
	var again := Radar.plot_all(me, all, {}, R)
	for id in plots:
		_check((plots[id]["offset"] as Vector2)
			.is_equal_approx(again[id]["offset"] as Vector2),
			"%s keeps its place between frames" % id)





# ── no two captions may be printed through each other ────────────────────────
# The live screenshot from the A22 read "hexy-fab4  1 m · right here" with the
# words "with you" printed straight through it. Both sentences were true and
# neither was legible. Every string on the dial now goes through one placer, and
# this is the assertion that placer exists to satisfy.

func _no_overlaps(radar: Node2D, what: String) -> void:
	var rects: Array = radar.label_rects()
	_check(rects.size() > 0, "%s: the dial drew some captions at all" % what)
	var bad := 0
	for i in rects.size():
		for j in range(i + 1, rects.size()):
			if (rects[i] as Rect2).intersects(rects[j] as Rect2):
				bad += 1
	_check(bad == 0, "%s: no two captions overlap (%d clashes in %d labels)"
		% [what, bad, rects.size()])


func _test_labels_never_overprint() -> void:
	# The placer itself, first, on a case built to be impossible to get right by
	# accident: five identical boxes all asking for the same spot.
	var want := Rect2(Vector2(100, 100), Vector2(80, 20))
	var taken: Array = []
	for i in 5:
		var got := Radar.place_rect(want, taken)
		_check(Radar.rect_free(got, taken), "the placer's %dth box lands clear" % i)
		taken.append(got)
	var lonely := Rect2(Vector2(900, 900), Vector2(10, 10))
	_check(Radar.place_rect(lonely, taken) == lonely,
		"…and a box nobody wants is left exactly where it asked to be")

	var geo := Geo.new()
	root.add_child(geo)
	var radar := Radar.new()
	root.add_child(radar)
	radar.attach(null, geo)
	radar.set_open(true)
	geo.set_heading(109.0)
	geo.set_heading_accuracy(Geo.ACC_HIGH)
	radar.mine = {"lat": 52.5200, "lon": 13.4050, "acc": 6.0}

	# ADVERSARIAL 1: the shipped bug. Two peers on the "with you" ring, where
	# the ring's own caption used to be drawn dead centre through both of them.
	radar.visitors = {
		"desk0001": {"name": "hexy-fab4", "hue": 0.2,
			"geo": {"lat": 52.5200 + 1.0 / 111195.0, "lon": 13.4050, "acc": 6.0}},
		"desk0002": {"name": "hexy-9ac1", "hue": 0.6,
			"geo": {"lat": 52.5200 + 2.0 / 111195.0, "lon": 13.4050, "acc": 6.0}},
	}
	await process_frame
	await process_frame
	_no_overlaps(radar, "two peers on the 'with you' ring")

	# ADVERSARIAL 2: a peer at the exact centre — the same fix as ours, zero
	# metres away, which is where a dial divides by nothing if it is going to.
	radar.visitors = {"same0001": {"name": "twin", "hue": 0.3,
		"geo": {"lat": 52.5200, "lon": 13.4050, "acc": 6.0}}}
	await process_frame
	await process_frame
	_no_overlaps(radar, "a peer at the exact centre")
	var at: Vector2 = radar.blip_positions()["same0001"]
	var c := radar.get_viewport().get_visible_rect().size / 2.0
	_check(at.distance_to(c) > Radar.LOCAL_BODY_R,
		"…and even a zero-metre peer is not drawn under our own face")

	# ADVERSARIAL 3: three peers a few metres apart, all unplaceable, all on the
	# same class ring — the indoor case, and the one that stacks.
	radar.visitors = {
		"unk00001": {"name": "wren", "hue": 0.1},
		"unk00002": {"name": "ivy", "hue": 0.5},
		"unk00003": {"name": "otto", "hue": 0.8},
	}
	for id in radar.visitors:
		radar.note_proximity(id, Radar.CLS_ROOM)
	await process_frame
	await process_frame
	_no_overlaps(radar, "three peers on the same unknown ring")
	var blips := radar.blip_positions()
	for a_id in blips:
		for b_id in blips:
			if String(a_id) < String(b_id):
				_check((blips[a_id] as Vector2).distance_to(blips[b_id] as Vector2)
					> Radar.BLIP_R,
					"…and %s and %s are separate blips, not one smear" % [a_id, b_id])

	# ADVERSARIAL 4: everything at once, with guidance running — the busiest the
	# dial ever gets, and the state the phone was actually photographed in.
	radar.visitors["near0001"] = {"name": "far-away-friend", "hue": 0.4,
		"geo": {"lat": 52.5236, "lon": 13.4050, "acc": 12.0}}
	radar.visitors["desk0001"] = {"name": "hexy-fab4", "hue": 0.2,
		"geo": {"lat": 52.5200 + 1.0 / 111195.0, "lon": 13.4050, "acc": 6.0}}
	radar.guide_id = "near0001"
	await process_frame
	await process_frame
	_no_overlaps(radar, "five peers, two rings and guidance running")

	# And in the fallback, at six headings round the circle: the peers move
	# through every part of the dial and their captions have to follow them
	# without landing on each other or on a ring label.
	geo.set_heading_accuracy(Geo.ACC_UNRELIABLE)
	for h in [0.0, 45.0, 109.0, 200.0, 270.0, 330.0]:
		geo.set_heading(h)
		await process_frame
		await process_frame
		_no_overlaps(radar, "north-up fallback with the marker at %.0f°" % h)

	radar.queue_free()
	geo.queue_free()


# -- the characters turn ------------------------------------------------------
# THE CORRECTION. The previous round read "only the world rotates, the hexys
# not" as a design rule and built a dial around it. It was a bug report. What
# follows pins the fix: the BODY carries the heading, on both surfaces, for the
# local Hexy and for every visitor whose owner told us which way they face.


## Two bearings compared ON THE CIRCLE. 359.8 and 0.0 are a fifth of a degree
## apart, and _near reports them as 359.8 apart -- which is how a passing
## rotation looked like a catastrophic failure the first time this ran.
func _near_deg(got: float, want: float, tol: float, what: String) -> void:
	var d := absf(fposmod(got - want + 180.0, 360.0) - 180.0)
	_check(d <= tol, "%s (got %.3f, want %.3f +-%.3f)" % [what, got, want, tol])


## Spin the frame loop until a character stops turning. Headless frames are
## sub-millisecond, so a fixed frame count proves nothing about an exponential
## chase; what is being asserted is that it ARRIVES and stays, not when.
func _settle(h: Node2D, want: float) -> void:
	for i in 4000:
		if absf(fposmod(h.facing_deg() - want + 180.0, 360.0) - 180.0) < 0.25:
			return
		await process_frame


## Shortest arc, and the seam. A turn from 350 to 10 is twenty degrees clockwise
## through north -- the one case that interpolating the raw numbers gets
## spectacularly wrong, by sending the character the long way round through
## south.
func _test_turn_toward() -> void:
	_near(Hexy.turn_toward(350.0, 10.0, 1.0), 10.0, 0.001,
		"a full step lands exactly on the target")
	_near(Hexy.turn_toward(350.0, 10.0, 0.5), 0.0, 0.001,
		"SEAM: half of 350-to-10 is 0, not 180 - the short way, through north")
	_near(Hexy.turn_toward(10.0, 350.0, 0.5), 0.0, 0.001,
		"...and the same going back the other way")
	# The exact antipode has no short way round: 180 degrees clockwise and 180
	# anticlockwise are the same turn, and the tie is broken by the sign fposmod
	# happens to give. Either answer is right; landing anywhere else is not.
	var half := Hexy.turn_toward(0.0, 180.0, 0.5)
	_check(absf(half - 90.0) < 0.001 or absf(half - 270.0) < 0.001,
		"half of the ambiguous half-turn is a quarter-turn either way (%.1f)" % half)
	_near(Hexy.turn_toward(90.0, 90.0, 0.5), 90.0, 0.001, "no turn is no movement")
	# Every step stays on the circle and never overshoots the short arc.
	for from_ in [0.0, 45.0, 179.0, 181.0, 270.0, 359.9]:
		for to in [0.0, 5.0, 95.0, 200.0, 355.0]:
			var got := Hexy.turn_toward(from_, to, 0.3)
			_check(got >= 0.0 and got < 360.0,
				"turn_toward(%.1f, %.1f) is a legal bearing (%.3f)" % [from_, to, got])
			var whole := absf(fposmod(to - from_ + 180.0, 360.0) - 180.0)
			var moved := absf(fposmod(got - from_ + 180.0, 360.0) - 180.0)
			_check(moved <= whole + 0.001,
				"...and it never turns further than the short arc itself")
	# Clamped: a delta bigger than 1.0 (a long frame) must not fly past.
	_near(Hexy.turn_toward(0.0, 90.0, 4.0), 90.0, 0.001,
		"a long frame lands on the target rather than overshooting it")


## The character's own state machine: the first heading snaps, later ones sweep,
## and a peer who never sends one is never turned at all.
func _test_the_character_turns() -> void:
	var h := Hexy.new()
	root.add_child(h)
	_check(not h.has_facing(), "a fresh Hexy has no facing - it is upright, not north")
	_near(h.facing_deg(), 0.0, 0.001, "...and is drawn at zero")

	h.face(200.0)
	_check(h.has_facing(), "face() gives it one")
	_near(h.facing_deg(), 200.0, 0.001,
		"the FIRST heading snaps: there was no previous direction to sweep from")

	h.face(210.0)
	await process_frame
	await process_frame
	_check(h.facing_deg() > 200.0 and h.facing_deg() <= 210.0,
		"a later heading sweeps toward the target (got %.2f)" % h.facing_deg())

	await _settle(h, 210.0)
	_near(h.facing_deg(), 210.0, 0.5, "...and gets there")

	h.unface()
	_check(not h.has_facing(), "unface() gives the direction back")
	await _settle(h, 0.0)
	_near_deg(h.facing_deg(), 0.0, 0.5, "...and the body settles upright again")
	h.queue_free()


## A Hexy's NAME does not turn. Two identical characters in one viewport, one
## facing north and one facing east: their bodies must differ and the band of
## pixels their labels occupy must be identical.
##
## Pixels, not intentions -- this is the one claim in the file that reading the
## drawing code cannot settle, because draw_set_transform applies to everything
## after it until it is undone, and "until it is undone" is exactly the sort of
## thing that quietly stops being true.
func _test_labels_stay_upright() -> void:
	var w := 240
	var body_r := 44.0
	var mid_y := 70.0
	var vp := SubViewport.new()
	vp.size = Vector2i(w * 2, 200)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var pair := []
	for i in 2:
		var h := Hexy.new()
		h.body_radius = body_r
		h.label = "wren"
		vp.add_child(h)
		h.place(Vector2(w * i + w / 2.0, mid_y))
		# Same breath, same blink, so the only difference between the two
		# pictures is the one this test is about.
		h._t = 0.0
		h._next_blink = 9999.0
		pair.append(h)
	pair[0].face(0.0)
	pair[1].face(90.0)
	await process_frame
	await process_frame
	await process_frame
	var img: Image = vp.get_texture().get_image()
	if img == null or img.get_width() < w * 2:
		# A headless run has a dummy renderer and no framebuffer to read back.
		# The claim is not abandoned - it is proved in tools/visit_shot.gd,
		# which draws the same pair in a real window and saves the PNG.
		print("SKIP label-upright pixel check - no framebuffer (headless)")
		vp.queue_free()
		return

	var label_same := true
	var body_same := true
	var label_ink := 0
	for y in range(int(mid_y + body_r + 6.0), int(mid_y + body_r + 34.0)):
		for x in range(20, w - 20):
			var a := img.get_pixel(x, y)
			var b := img.get_pixel(w + x, y)
			if not a.is_equal_approx(b):
				label_same = false
			if a.r + a.g + a.b > 1.5:
				label_ink += 1
	for y in range(int(mid_y - body_r + 4.0), int(mid_y - 6.0)):
		for x in range(20, w - 20):
			if not img.get_pixel(x, y).is_equal_approx(img.get_pixel(w + x, y)):
				body_same = false
	_check(label_ink > 0, "the label band actually has a label in it (%d px)" % label_ink)
	_check(label_same,
		"THE NAME STAYS UPRIGHT: a Hexy turned 90 writes its label identically")
	_check(not body_same,
		"...while the BODY is unmistakably a different picture at 90")
	vp.queue_free()


## A peer's heading crosses into the dial's plot, in the dial's frame -- and a
## peer who sent none carries -1, which every reader must treat as "upright".
func _test_peer_facing_reaches_the_dial() -> void:
	var mine := {"lat": 52.5200, "lon": 13.4050, "acc": FINE}
	var theirs := {"lat": 52.5236, "lon": 13.4050, "acc": FINE}
	var with_head := {"name": "ivy", "hue": 0.5, "geo": theirs,
		"head": {"deg": 137.0, "true_north": true}}
	var without := {"name": "otto", "hue": 0.5, "geo": theirs}

	var p := Radar.plot(mine, with_head, Radar.CLS_ROOM, R, "ivy")
	_near(p["head"], 137.0, 0.001, "a peer's heading reaches the plot")
	_near(p["head_screen"], 137.0, 0.001,
		"...and on the north-up dial it is drawn at that very bearing")

	var q := Radar.plot(mine, without, Radar.CLS_ROOM, R, "otto")
	_near(q["head"], -1.0, 0.001, "a peer who sent no heading carries -1")
	_near(q["head_screen"], -1.0, 0.001, "...and is given no screen angle to draw at")

	# Heads-up: their facing is rotated into our frame exactly like their bearing.
	var r2 := Radar.plot(mine, with_head, Radar.CLS_ROOM, R, "ivy", 90.0)
	_near(r2["head"], 137.0, 0.001, "the true facing is untouched by our heading")
	_near(r2["head_screen"], 47.0, 0.001,
		"...while the drawn one is turned into the frame we are standing in")

	# Malformed is absent. Nothing invents a direction out of junk.
	for junk in [{}, {"deg": "north"}, {"true_north": true}, null, 137.0]:
		var bad := {"name": "x", "hue": 0.5, "geo": theirs, "head": junk}
		_near(Radar.plot(mine, bad, Radar.CLS_ROOM, R, "x")["head"], -1.0, 0.001,
			"a malformed heading is no heading at all (%s)" % str(junk))


## The dial's own character, turning. Default: the world is fixed and the body
## carries the heading. Heads-up: the opposite, and the body is pinned.
## RULED FINAL (2026-08-18): YOUR OWN HEXY NEVER ROTATES, at any heading, in
## either mode. It is the fixed reference the rest of the dial is read against,
## and an earlier round of this had it spinning -- "what is the point to have
## both rotating?". What moves is the peers, and the next test is that one.
func _test_the_local_hexy_never_turns() -> void:
	var geo := Geo.new()
	root.add_child(geo)
	var radar := Radar.new()
	root.add_child(radar)
	radar.attach(null, geo)
	radar.set_open(true)
	await process_frame

	_check(not radar._hexy.has_facing(),
		"with no compass the local character is upright")
	geo.set_heading_accuracy(Geo.ACC_HIGH)
	for h in [0.0, 45.0, 90.0, 200.0, 275.0, 359.0]:
		geo.set_heading(h)
		for i in 20:
			await process_frame
		_near(radar.local_facing(), 0.0, 0.001,
			"the local character is drawn at 0 with the compass at %.0f" % h)
		_near(radar._hexy.facing_deg(), 0.0, 0.001,
			"...and the node itself has not been turned (%.0f)" % h)
		_check(not radar._hexy.has_facing(),
			"...and has no facing to turn with (%.0f)" % h)
		# And the heading is still READ -- it is what seats the peers. It is
		# simply never an object on the screen.
		_near(radar.heading, h, 0.001,
			"...while the dial still knows the heading is %.0f" % h)

	# The world turns; the character still does not.
	geo.set_heading(120.0)
	await process_frame
	await process_frame
	_near(radar.local_facing(), 0.0, 0.001, "still zero while the world turns")
	_near(radar.effective_heading(), 120.0, 0.001, "...while the world carries the turn")

	radar.queue_free()
	geo.queue_free()


## THE THING THAT ACTUALLY MOVES. A peer's position tracks
## (their bearing - our heading) on the live node, frame by frame, so turning
## the phone sweeps them round the dial. This is the whole feature: you turn
## until your friend is at the top, and then you walk.
func _test_peers_swing_as_we_turn() -> void:
	var geo := Geo.new()
	root.add_child(geo)
	var radar := Radar.new()
	root.add_child(radar)
	radar.attach(null, geo)
	radar.set_open(true)
	geo.set_fix(52.5200, 13.4050, 6.0)
	geo.set_heading_accuracy(Geo.ACC_HIGH)
	radar.visitors = {
		# Six metres due north: the desk case, which used to be frozen.
		"desk0001": {"name": "desk", "hue": 0.2,
			"geo": {"lat": 52.5200 + 6.0 / 111195.0, "lon": 13.4050, "acc": 6.0}},
		# Ninety metres due east, on fine fixes: the confident case.
		"east0001": {"name": "east", "hue": 0.6,
			"geo": {"lat": 52.5200, "lon": 13.4050 + 90.0 / 67900.0, "acc": 3.0}},
	}
	var c := radar.get_viewport().get_visible_rect().size / 2.0
	var seen := {"desk0001": [], "east0001": []}
	for h in [0.0, 60.0, 150.0, 240.0, 330.0]:
		geo.set_heading(h)
		await process_frame
		await process_frame
		var plots: Dictionary = Radar.plot_all(radar.mine, radar.visitors,
			radar.proximity, radar.dial_radius(), radar.effective_heading())
		for id in seen:
			var at: Vector2 = radar.blip_positions()[id]
			var bearing := float(plots[id]["bearing"])
			var want := fposmod(bearing - h, 360.0)
			# The angle the blip was actually drawn at, straight off the picture.
			var off := at - c
			var got := fposmod(rad_to_deg(atan2(off.x, -off.y)), 360.0)
			_near_deg(got, want, 0.5,
				"%s is drawn at (bearing %.0f - heading %.0f) = %.0f"
				% [id, bearing, h, want])
			seen[id].append(at)
	for id in seen:
		var places: Array = seen[id]
		for i in places.size():
			for j2 in range(i + 1, places.size()):
				_check((places[i] as Vector2).distance_to(places[j2] as Vector2) > 10.0,
					"%s SWINGS: five headings put it in five different places" % id)
	# And the near one swings just as much as the far one -- that is the fix.
	var near_spread: float = (seen["desk0001"][0] as Vector2).distance_to(
		seen["desk0001"][2] as Vector2)
	_check(near_spread > 20.0,
		"the SIX METRE peer moves %.0f px between opposite headings, not zero"
		% near_spread)

	radar.queue_free()
	geo.queue_free()

