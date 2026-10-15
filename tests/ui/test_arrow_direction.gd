extends SceneTree
## (cl2, build 538 two-phone check) EVERY ARROW'S DIRECTION. On the phones Teach's arrows from the
## centre to ring 1 pointed outward and its outer ones inward, Learn the reverse: the comb sent the
## centre's arrows the other way "by design" and the earlier tests only compared Learn to Teach
## (equal and opposite, so both were wrong together). Here each arrow's head (the chevron tip, the
## second point of its 3-point polyline) is compared with its shaft's start, relative to the
## comb's centre: on Teach (03) every arrow moves toward the centre, on Learn (04) every arrow
## moves away from it; on a plain model and with a grant, at the A22's and the Fold's disc.
const Model = preload("res://scripts/integration/screen_model.gd")
const TeachFace = preload("res://ui/faces/face_teach.gd")
const LearnFace = preload("res://ui/faces/face_learn.gd")
const Style = preload("res://ui/style.gd")
const Screen = preload("res://ui/screen.gd")
var failed: bool = false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var discs: Array = []
	for sz: Vector2 in [Vector2(412, 840), Vector2(360, 740), Vector2(1080, 2408), Vector2(904, 2316)]:
		var L: Dictionary = Screen.layout_rects(sz, Rect2(), 1.0, false, false, 0.0)
		discs.append([sz, Style.disc_radius((L.scene as Rect2).size, float(L.u)), float(L.u)])
	for grants: Dictionary in [{}, {"body": true}]:
		var m = Model.new()
		m.update({"grants": grants}, 0)
		for d: Array in discs:
			for pair: Array in [[TeachFace, 3, true], [LearnFace, 4, false]]:
				var f: Control = (pair[0] as Script).new()
				root.add_child(f)
				f.size = Vector2.ONE * 2.0 * float(d[1])
				f.show_view(m.face_view(int(pair[1])), float(d[2]))
				var c: Vector2 = f.size / 2.0
				var shafts: Array = f.items.filter(func(it: Dictionary) -> bool: return String(it["type"]) == "line" and it["color"] == f.RIM)
				var heads: Array = f.items.filter(func(it: Dictionary) -> bool: return String(it["type"]) == "polyline" and it["color"] == f.RIM and (it["pts"] as PackedVector2Array).size() == 3)
				var bad: int = 0
				for i in range(mini(shafts.size(), heads.size())):
					var tip: Vector2 = (heads[i]["pts"] as PackedVector2Array)[1]
					var start: Vector2 = shafts[i]["a"]
					var toward: bool = tip.distance_to(c) < start.distance_to(c) - 0.01
					var away: bool = tip.distance_to(c) > start.distance_to(c) + 0.01
					if (bool(pair[2]) and not toward) or (not bool(pair[2]) and not away):
						bad += 1
				var tag: String = "%s %s grants %s" % [str(d[0]), "Teach" if bool(pair[2]) else "Learn", str(grants.keys())]
				check(shafts.size() == 24 and heads.size() == 24 and bad == 0, "%s: all %d arrows point %s (%d wrong)" % [tag, shafts.size(), "inward" if bool(pair[2]) else "outward", bad])
				f.free()
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
