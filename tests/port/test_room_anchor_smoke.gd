extends SceneTree
## TWO TAPS, AND A ROOM LANDS ON A ROOM — `scripts/lens/room_anchor.gd`, pinned
## headless with synthetic poses and no lens anywhere.
##
## WHAT IS ASSERTED. That the solve recovers a yaw and a translation it was
## given; that it does NOT invent a scale, because `docs/room-file.md` ruled
## scale away and this file's whole four-degrees-of-freedom argument rests on
## it; that a mirrored room is impossible, which is the failure mode that looks
## almost right; and that two taps at the same place are REFUSED IN WORDS rather
## than aligned to floating-point noise.
##
## Prints === ALL PASS === or fails.

const Anchor = preload("res://scripts/logic/lens/room_anchor.gd")

var _fails := 0
## EVERY CHECK IS COUNTED. Raise this floor when checks are added.
const MIN_CHECKS := 58
var _checks := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)


func _initialize() -> void:
	print("--- room anchor: four degrees of freedom, and two taps ---")
	_the_ritual()
	_the_solve()
	_the_round_trip()
	_the_degenerate()
	_the_store()
	_the_up_axis()
	print("checks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	else:
		printerr("=== %d FAILED ===" % _fails)
	quit(1 if _fails > 0 else 0)


func _the_ritual() -> void:
	print("\n-- the two taps are named, and in an order --")
	_check(Anchor.TAPS.size() == 2,
		"two correspondences, which is exactly enough at four degrees of freedom")
	_check(Anchor.TAPS[0] == Anchor.TAP_CENTRE
			and Anchor.TAPS[1] == Anchor.TAP_WALL,
		"centre first, then the wall - a step is named by what a person was "
		+ "told to do, never by an index")
	for who: String in Anchor.TAPS:
		_check(String(Anchor.WORDS.get(who, "")) != "",
			"`%s` has words a person can act on: `%s`"
			% [who, Anchor.WORDS.get(who, "")])
	_check(String(Anchor.WORDS[Anchor.TAP_CENTRE]).find("tap") != -1,
		"...and both of them end in the instruction that produces the reading")
	_check(Anchor.scale() == 1.0,
		"SCALE IS 1, AND IT IS NOT SOLVED FOR - both frames are metric by rule")


func _the_solve() -> void:
	print("\n-- the solve, against a yaw and a shift it was handed --")
	# A ROOM, AND THE SAME ROOM MOVED. Build a known transform, push two room
	# points through it, and ask the solve to find the transform back.
	var truth_yaw := 37.0
	var truth_at := Vector3(2.5, -1.25, -4.0)
	var truth := Transform3D(Basis(Vector3.UP, deg_to_rad(truth_yaw)), truth_at)
	var ra := Vector3(0.0, 0.0, 0.0)
	var rb := Vector3(3.0, 0.0, 1.0)
	var got := Anchor.solve(ra, truth * ra, rb, truth * rb)
	_check(bool(got.ok), "two honest taps align: %s" % got.why)
	_check(abs(float(got.yaw_deg) - truth_yaw) < 0.01,
		"the yaw comes back: %.3f° against a truth of %.1f°"
		% [got.yaw_deg, truth_yaw])
	var xf: Transform3D = got.xform
	_check(xf.origin.is_equal_approx(truth_at),
		"...and so does the translation: %v" % xf.origin)
	_check((xf * rb).distance_to(truth * rb) < 0.001,
		"...so the second point lands where it was measured, not near it")

	# THE PIVOT IS THE FIRST TAP. A room point offset from the origin must still
	# come out right, which is what says the translation was not fitted to
	# whatever happened to be at zero.
	var off_a := Vector3(-7.0, 1.6, 11.0)
	var off_b := Vector3(-4.0, 1.6, 12.0)
	got = Anchor.solve(off_a, truth * off_a, off_b, truth * off_b)
	_check(bool(got.ok) and abs(float(got.yaw_deg) - truth_yaw) < 0.01,
		"a pair nowhere near the origin gives the same yaw: %.3f°"
		% got.yaw_deg)
	_check((Transform3D(got.xform) * Vector3(1.0, 2.0, 3.0)).distance_to(
			truth * Vector3(1.0, 2.0, 3.0)) < 0.001,
		"...and a THIRD point neither tap saw lands correctly, which is the "
		+ "only thing an alignment is for")

	# HEIGHT IS CARRIED, NOT SOLVED. The taps differ in y; the transform's y is
	# the first tap's, because a room file has a floor and the ritual pins it.
	var high_b := Vector3(3.0, 1.9, 1.0)
	got = Anchor.solve(ra, truth * ra, high_b, truth * high_b)
	_check(bool(got.ok) and abs(float(got.yaw_deg) - truth_yaw) < 0.01,
		"a second tap at head height gives the SAME yaw - only the ground "
		+ "direction carries it")

	# NO MIRRORS. The failure that looks almost right until you walk into a wall
	# that is not there: a yaw of the wrong sign.
	for deg: float in [-150.0, -90.0, -12.0, 0.0, 12.0, 90.0, 179.0]:
		var t := Transform3D(Basis(Vector3.UP, deg_to_rad(deg)),
			Vector3(0.5, 0.0, 0.5))
		var g := Anchor.solve(ra, t * ra, rb, t * rb)
		_check(bool(g.ok) and abs(float(g.yaw_deg) - deg) < 0.01,
			"yaw %+.0f° recovers as %+.3f° - the SIGN, on both sides of zero"
			% [deg, g.yaw_deg])

	# AND NO SCALE IS INVENTED. Two taps twice as far apart in the world as in
	# the room is not a bigger room; it is a bad tap, and the solve must not
	# silently absorb it as a scale factor.
	got = Anchor.solve(Vector3.ZERO, Vector3.ZERO, Vector3(2.0, 0.0, 0.0),
		Vector3(4.0, 0.0, 0.0))
	_check(bool(got.ok), "a mismatched baseline still solves - yaw is all it is")
	var b: Basis = Transform3D(got.xform).basis
	_check(abs(b.get_scale().length() - Vector3.ONE.length()) < 0.001,
		"...WITHOUT a scale: the basis is a pure rotation, %v" % b.get_scale())
	_check((Transform3D(got.xform) * Vector3(2.0, 0.0, 0.0)).distance_to(
			Vector3(4.0, 0.0, 0.0)) > 1.9,
		"...so the second point lands at two metres and NOT at four - the "
		+ "error stays visible instead of being fitted away")

	_check(Anchor.trust_line(float(got.lever_m), float(got.yaw_deg)).find("lever")
			!= -1,
		"the lever is printed beside the angle: `%s`"
		% Anchor.trust_line(float(got.lever_m), float(got.yaw_deg)))
	_check(Anchor.trust_line(0.0, 0.0) == "not aligned",
		"...and with no lever there is nothing to trust")


func _the_round_trip() -> void:
	print("\n-- there and back --")
	var truth := Transform3D(Basis(Vector3.UP, deg_to_rad(-64.0)),
		Vector3(1.0, 0.4, -2.0))
	var ra := Vector3(0.0, 0.0, 0.0)
	var rb := Vector3(1.5, 0.0, -2.5)
	var got := Anchor.solve(ra, truth * ra, rb, truth * rb)
	var p := Vector3(4.0, 1.0, -3.0)
	var there := Anchor.to_session(got.xform, p)
	_check(there.distance_to(truth * p) < 0.001,
		"to_session is the transform, applied the one way round")
	_check(Anchor.to_room(got.xform, there).distance_to(p) < 0.001,
		"...and to_room brings it back, which is how a live tap becomes a place "
		+ "in the file")


func _the_degenerate() -> void:
	print("\n-- the same point twice, refused in words --")
	var got := Anchor.solve(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO,
		Vector3.ZERO)
	_check(not got.ok, "TWO TAPS AT THE SAME PLACE DO NOT ALIGN A ROOM")
	_check(String(got.why).find("tap again") != -1,
		"...and the words send the person back for another: `%s`" % got.why)
	_check(float(got.yaw_deg) == 0.0,
		"...with no angle invented out of floating point noise")
	_check(Transform3D(got.xform) == Transform3D(),
		"...and an identity transform NOBODY IS TOLD IS AN ALIGNMENT, because "
		+ "`ok` is false beside it")

	# Just under the floor, in the room only.
	var near := Anchor.MIN_SEP_M - 0.01
	got = Anchor.solve(Vector3.ZERO, Vector3.ZERO, Vector3(near, 0.0, 0.0),
		Vector3(3.0, 0.0, 0.0))
	_check(not got.ok, "a lever under %.2f m is refused on the ROOM side too"
		% Anchor.MIN_SEP_M)
	got = Anchor.solve(Vector3.ZERO, Vector3.ZERO, Vector3(3.0, 0.0, 0.0),
		Vector3(near, 0.0, 0.0))
	_check(not got.ok, "...and on the WORLD side, which is the thumb's side")

	# Vertical separation is not separation. Two taps one above the other share
	# a ground position and carry no yaw at all.
	got = Anchor.solve(Vector3.ZERO, Vector3.ZERO, Vector3(0.0, 2.0, 0.0),
		Vector3(0.0, 2.0, 0.0))
	_check(not got.ok,
		"TWO METRES APART VERTICALLY IS NOT A BASELINE - only the ground "
		+ "direction carries yaw")

	# And exactly at the floor it goes through.
	got = Anchor.solve(Vector3.ZERO, Vector3.ZERO,
		Vector3(Anchor.MIN_SEP_M + 0.001, 0.0, 0.0),
		Vector3(Anchor.MIN_SEP_M + 0.001, 0.0, 0.0))
	_check(bool(got.ok), "and a hair over the floor is allowed through")


func _the_store() -> void:
	print("\n-- the book, keyed by the room file's own origin tag --")
	var path := "user://room_anchor_smoke.json"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var store := Anchor.Store.new(path)
	_check(store.tags().is_empty(),
		"a phone nobody has aligned a room on has no book, and that is not a "
		+ "fault")
	_check(store.line() == "anchors none", "...and the panel says so plainly")
	_check(not store.has("metricframe"), "...and recalls nothing")
	_check(store.recall("metricframe").is_empty(),
		"...answering an EMPTY dictionary rather than an identity transform")

	var truth := Transform3D(Basis(Vector3.UP, deg_to_rad(22.5)),
		Vector3(0.75, 0.0, -1.5))
	var got := Anchor.solve(Vector3.ZERO, truth * Vector3.ZERO,
		Vector3(2.0, 0.0, 0.0), truth * Vector3(2.0, 0.0, 0.0))
	_check(store.remember("metricframe", got), "one alignment, remembered")
	_check(not store.remember("", got), "...and a nameless one is not")
	_check(not store.remember("x", {"ok": false}),
		"...and neither is a refusal, which would be a coordinate from nothing")

	var back := Anchor.Store.new(path)
	_check(back.has("metricframe"),
		"a second phone-lifetime finds it on disk")
	var rec := back.recall("metricframe")
	_check(not rec.is_empty() and abs(float(rec.yaw_deg) - 22.5) < 0.001,
		"...with the yaw it was taught: %.3f°" % rec.yaw_deg)
	var xf: Transform3D = rec.xform
	_check(xf.origin.is_equal_approx(truth.origin),
		"...and the translation: %v" % xf.origin)
	_check((xf * Vector3(1.0, 0.0, 1.0)).distance_to(
			truth * Vector3(1.0, 0.0, 1.0)) < 0.001,
		"...so a point rebuilt from four saved numbers lands where the "
		+ "sixteen-float matrix would have put it")
	_check(int(rec.when) > 0, "...beside the day it was taught")
	_check(back.line().find("metricframe") != -1,
		"the panel names the rooms in the book: `%s`" % back.line())

	_check(back.forget("metricframe"), "an alignment can be forgotten")
	_check(not back.has("metricframe"), "...and then it is gone")
	_check(not back.forget("metricframe"),
		"...and forgetting it twice is not an error")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


## GRAVITY IS THE FORMAT'S JOB, NOT THIS FILE'S — the axis ruling, pinned where
## the premise lives.
##
## This solver spends its four degrees of freedom on one YAW and one
## TRANSLATION. That is only enough because BOTH frames are Y-up along gravity:
## ARCore measures gravity, and `docs/room-file.md` RULES that a room file is
## Y-up and gravity-aligned. A room file that is tipped cannot be untipped here
## and never could be — there is no rotation this function can return that is
## not a turn about UP — so a producer that hands over an arbitrary frame hands
## over a room that will stand crooked in a kitchen, however well the taps were
## aimed. That is exactly what the field saw with the first COLMAP-framed file,
## and the fix belongs to `tools/room_decimate.py`, one seam upstream.
func _the_up_axis() -> void:
	print("
-- the up axis, which the FORMAT owns and this file assumes --")
	var got := Anchor.solve(Vector3(0.0, 0.0, 0.0), Vector3(1.0, -1.4, 2.0),
		Vector3(0.0, 0.0, 2.0), Vector3(1.0, -1.4, 4.0))
	var b: Basis = Transform3D(got.xform).basis
	_check(bool(got.ok), "two honest taps align a room")
	_check(b.y.is_equal_approx(Vector3.UP),
		"THE SOLVE CANNOT TILT ANYTHING - its Y column is UP exactly, so up in the "
		+ "file is up in the room or nothing here can make it so: %v" % b.y)
	_check(abs(b.x.y) < 0.0001 and abs(b.z.y) < 0.0001,
		"...and no other column leans on Y either - this is a turn about gravity "
		+ "and nothing else")
	_check(abs(b.determinant() - 1.0) < 0.0001,
		"...a proper rotation, never a mirror: det %.4f" % b.determinant())
	_check(is_equal_approx(Anchor.scale(), 1.0),
		"...and the scale is 1 by the same ruling, not by a fit")
	# A TIPPED ROOM STAYS TIPPED, and that is the sentence the format exists to
	# prevent somebody discovering in a kitchen.
	var tipped := Basis(Vector3.RIGHT, deg_to_rad(90.0)) * Vector3(0.0, 1.0, 0.0)
	var carried: Vector3 = Transform3D(got.xform).basis * tipped
	_check(not carried.is_equal_approx(Vector3.UP),
		"a room whose up is not Y comes out of here still pointing the wrong way: "
		+ "%v - which is why the axis is ruled in the FILE, one seam upstream" 		% carried)
	_check(Anchor.trust_line(0.0, 0.0) == "not aligned",
		"...and a room nobody has aligned says so rather than printing an angle")
