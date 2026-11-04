extends SceneTree
## (gd6, build 759: the A22 caught light 776 -> 61 / 50 / 1 lx three times while
## near_cm sat at 5.0) THE SILENT NEAR SENSOR, fed fake rows at 16 Hz:
##   two covers by light with no proximity event -> silent, said once;
##   one quiet cover is not enough; a cover with an event in it is not quiet;
##   a dark room (under MIN_LUX) is never a cover; an event clears silent;
##   and the actions' near reader reads nothing while silent (no stale cm).
const NearSilent = preload("res://scripts/logic/senses/near_silent.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")

class FakeMnn extends RefCounted:
	var lx: float = 776.0
	var events: int = 1
	func proximity() -> Dictionary:
		return {"cm": 5.0, "max_cm": 5.0, "near": false, "events": events, "at_ns": 1000}
	func lux() -> Variant:
		return lx


var failures: int = 0
var t: int = 0


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failures += 1


## `ms` of rows at `lux`, the proximity's event mark `stamp`; the words fed back.
func rows(n: Object, ms: int, lux: Variant, stamp: Variant) -> Array:
	var said: Array = []
	var end: int = t + ms
	while t < end:
		t += 62
		var s: String = n.feed(t, lux, stamp)
		if s != "":
			said.append(s)
	return said


## One cover: the room, the hand (light under 0.2 of it), the room again.
func cover(n: Object, room: float, under: float, stamp_in: Variant, stamp_after: Variant = null) -> Array:
	var said: Array = rows(n, 2000, room, stamp_in)
	said += rows(n, 800, under, stamp_in)
	said += rows(n, 1000, room, stamp_after if stamp_after != null else stamp_in)
	return said


func _initialize() -> void:
	# the A22: one event at registration (count 1), then nothing, three covers
	var a := NearSilent.new()
	var said: Array = cover(a, 776.0, 61.0, 1)
	check(not a.silent and a.quiet_covers == 1, "one quiet cover is not enough (%d)" % a.quiet_covers)
	said += cover(a, 776.0, 50.0, 1)
	check(a.silent and said == ["silent"], "two quiet covers: near is silent, said once %s" % str(said))
	said = cover(a, 776.0, 1.0, 1)
	check(a.silent and said.is_empty(), "a third quiet cover says nothing more %s" % str(said))
	# a working sensor: each cover moves it (count 1 -> 2 -> 3 ...)
	var b := NearSilent.new()
	var n_ev: int = 1
	for i in range(3):
		rows(b, 2000, 500.0, n_ev)
		n_ev += 1
		rows(b, 800, 20.0, n_ev)
		n_ev += 1
		rows(b, 1000, 500.0, n_ev)
	check(not b.silent and b.quiet_covers == 0, "a sensor that moves with each cover is never silent (%d)" % b.quiet_covers)
	# a sensor that never gave any event at all (no stamp): silent too
	var c := NearSilent.new()
	cover(c, 300.0, 10.0, null)
	cover(c, 300.0, 10.0, null)
	check(c.silent, "a sensor with no event ever is silent after two covers")
	# a dark room: 4 lx down to 0.1 is no cover
	var d := NearSilent.new()
	cover(d, 4.0, 0.1, 1)
	cover(d, 4.0, 0.1, 1)
	check(not d.silent and d.quiet_covers == 0, "under %.0f lx a drop is no cover" % NearSilent.MIN_LUX)
	# a shallow dip (half the light) is no cover
	var e := NearSilent.new()
	cover(e, 500.0, 250.0, 1)
	cover(e, 500.0, 250.0, 1)
	check(not e.silent, "a dip to half the light is no cover")
	# an event clears silent
	said = rows(a, 200, 776.0, 2)
	check(not a.silent and said == ["heard"], "one proximity event clears silent %s" % str(said))
	# the actions' near reader on a fake A22: 5 cm, one event ever, the light covered twice
	var q := NearSilent.new()
	var fake := FakeMnn.new()
	var now: int = 0
	check(q.read(now, fake) is Dictionary, "a working read passes through (5 cm)")
	var lux_seq: Array = []
	for k in range(2):
		lux_seq += [776.0, 776.0, 776.0, 61.0, 61.0, 776.0, 776.0]
	var words: Array = []
	for lx: float in lux_seq:
		now += 250
		fake.lx = lx
		q.read(now, fake)
		if q.said != "":
			words.append(q.said)
	check(q.silent and words == ["silent"] and q.read(now + 250, fake) == null, "silent, the reader reads nothing (never the stale 5 cm) %s" % str(words))
	check(ActionsScript.NEAR_SILENT_SAID.contains("cover is read from light"), "the card's line says cover is read from light")
	fake.events = 2
	check(q.read(now + 500, fake) is Dictionary and not q.silent and q.said == "heard", "an event and near reads again")
	quit(1 if failures else 0)
