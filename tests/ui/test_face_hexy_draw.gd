extends SceneTree
## The glance of the radar drawn on 01 (face_hexy.gd): blips at the rim of the disc, at 05's bearing,
## larger by fewer hops, blurred by an unsure place, dim when unheard; a touch opens 05; no needle,
## no word; nothing outside the disc; an empty glance draws nothing.
const Face = preload("res://ui/faces/face_hexy.gd")
const Kit = preload("res://ui/kit.gd")
const Radar = preload("res://ui/radar_draw.gd")
const Frame = preload("res://ui/frame_geometry.gd")
var failed := false


func _initialize() -> void:
	for sz in [[232.0, 1.0], [180.0, 0.874], [300.0, 1.0]]:
		_run(float(sz[0]), float(sz[1]))
	check(Radar.ring_of(1) == Radar.ROOM and Radar.ring_of(2) == Radar.FAR and Radar.ring_of(3) == Radar.FAR and Radar.ring_of(1, true) == Radar.TOUCH
		and Radar.mark_radius(1) == 57.0 and Radar.mark_radius(2) == 76.0, "(ds1) the retired rings' map: 1 hop ROOM (57), 2 and 3 FAR (76), TOUCH only when the link says so")
	quit(1 if failed else 0)


func _face(d: float, u: float, glance: Array) -> Control:
	var f: Control = Face.new()
	root.add_child(f)
	f.size = Vector2(d, d)
	f.call("show_view", {"glance": glance}, u)
	return f


func _run(d: float, u: float) -> void:
	var f: Control = _face(d, u, [])
	check((f.get("items") as Array).is_empty() and (f.get("hits") as Array).is_empty(), "%d: empty glance draws nothing" % int(d))
	f.free()
	f = _face(d, u, [
		{"id": "a", "angle": 90.0, "hops": 1, "blur": 0.0, "light": 1.0},
		{"id": "b", "angle": 0.0, "hops": 3, "blur": 1.0, "light": 0.22},
		{"id": "c", "angle": 270.0, "hops": 2, "blur": 0.5, "light": 0.55}])
	var items: Array = f.get("items")
	check(items.size() == 3 and (f.get("hits") as Array).size() == 3, "%d: one blip and one handle per Hexy" % int(d))
	check(float(items[0]["r"]) > float(items[2]["r"]) and float(items[2]["r"]) > float(items[1]["r"]), "%d: nearer by hops is larger" % int(d))
	var centre: Vector2 = Vector2(d, d) / 2.0
	var inside: bool = true
	for it: Dictionary in items:
		inside = inside and (it["c"] as Vector2).distance_to(centre) + float(it["r"]) * 1.8 <= d / 2.0 + 0.01
	check(inside, "%d: blips and their halos stay inside the disc" % int(d))
	var c0: Vector2 = items[0]["c"]
	check(c0.x > centre.x and absf(c0.y - centre.y) < 0.01, "%d: bearing 90 is to the right of the centre" % int(d))
	check(float(items[1]["alpha"]) < float(items[0]["alpha"]) and float(items[1]["blur"]) > float(items[0]["blur"]), "%d: dim and blurred read apart" % int(d))
	check(f.call("hit_at", c0) == {"do": "jump", "n": 5} and f.call("hit_at", centre).is_empty(), "%d: a blip opens 05, the middle is not a handle" % int(d))
	check(is_equal_approx(float(items[0]["r"]), 6.0 * u) and is_equal_approx(float(items[2]["r"]), 4.5 * u) and is_equal_approx(float(items[1]["r"]), 3.5 * u), "%d: radii 6 / 4.5 / 3.5 px by hops 1 / 2 / 3" % int(d))
	var half: float = maxf(40.0 * u, Kit.touch_px()) / 2.0
	check(f.call("hit_at", c0 + Vector2(half * 0.95, 0.0)) == {"do": "jump", "n": 5} and f.call("hit_at", c0 + Vector2(-half * 1.3, 0.0)).is_empty(), "%d: the hit area is the touch minimum (Kit.touch_px, 48 dp) across: in at 0.95 of half, out at 1.3" % int(d))
	check(items.all(func(it): return String(it["type"]) == "blip"), "%d: no word, no needle, only blips" % int(d))
	var want: Array = Radar.blips([
		{"id": "a", "angle": 90.0, "hops": 1, "blur": 0.0, "light": 1.0},
		{"id": "b", "angle": 0.0, "hops": 3, "blur": 1.0, "light": 0.22},
		{"id": "c", "angle": 270.0, "hops": 2, "blur": 0.5, "light": 0.55}], centre, d / 2.0 - 12.0 * u, u)
	var same: bool = want.size() == 3
	for i in range(mini(3, want.size())):
		same = same and (want[i]["c"] as Vector2).distance_to(items[i]["c"]) < 0.001 and is_equal_approx(float(want[i]["r"]), float(items[i]["r"]))
	check(same, "%d: (ds1) the blips are radar_draw.blips' places and radii, the one road" % int(d))
	f.free()
	# (vs1) The disc as the retired BODY dial's rim: 64 ticks, every 8th long; the seats' diamonds.
	var ticks: Array = Frame.rim_ticks(d / 2.0)
	check(ticks.size() == 64 and ticks.filter(func(t): return t["major"]).size() == 8
		and float(ticks[0]["r1"]) == d / 2.0 and float(ticks[0]["r0"]) < float(ticks[1]["r0"]), "%d: vs1 the rim's 64-tick wheel, every 8th long" % int(d))
	f = _face(d, u, [])
	check(f.call("diamond_points").is_empty(), "%d: vs1 no hour ring handed, no diamonds" % int(d))
	f.set("hour_px", 196.0 * u)
	f.call("show_view", {"glance": []}, u)
	var dps: Array = f.call("diamond_points")
	var on_ring: bool = dps.size() == 8
	for p: Vector2 in dps:
		on_ring = on_ring and absf(p.distance_to(Vector2(d, d) / 2.0) - Frame.seat_radius(196.0) * u) < 0.01
	check(on_ring, "%d: vs1 a diamond in each of the 8 seats, on the ring of 8" % int(d))
	var asks: Array = f.get("_shown").duplicate()
	f.call("show_view", {"glance": []}, u)
	check(f.get("_shown") == asks, "%d: vs1 an unchanged view is not laid out again" % int(d))
	f.free()


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
