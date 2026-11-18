extends SceneTree
## (cl2, build 538 two-phone check) EVERY ARROW'S DIRECTION. On the phones Teach's arrows from the
## centre to ring 1 pointed outward and its outer ones inward, Learn the reverse: the comb sent the
## centre's arrows the other way "by design" and the earlier tests only compared Learn to Teach
## (equal and opposite, so both were wrong together). Here each arrow's head (the chevron tip, the
## second point of its 3-point polyline) is compared with its shaft's start, relative to the
## comb's centre: on Teach (03) every arrow moves toward the centre, on Learn (04) every arrow
## moves away from it; on a plain model and with a grant, at the A22's and the Fold's disc.
const Model = preload("res://scripts/integration/screen_model.gd")
const TeachFace = preload("res://ui/faces/face_teach_comb.gd")  # (gd6) the retired comb, kept for Learn
const LearnFace = preload("res://ui/faces/face_learn_comb.gd")  # (gd6) the retired Learn comb, kept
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
	# (gd5) Learn draws an arrow only for a rule on: none on a plain model, three for these two rules
	var rules: Array = [{"id": "s-1", "name": "wave", "steps": 1, "senses": ["body"], "examples": 3, "input": "motion", "then": "rhythm", "on": true, "watch": ""},
		{"id": "s-2", "name": "cover", "steps": 1, "senses": ["light", "near"], "examples": 3, "input": "light", "then": "song", "on": true, "watch": ""}]
	for grants: Dictionary in [{}, {"body": true}, {"body": true, "rules": true}]:
		var m = Model.new()
		var tk: Dictionary = {"grants": grants}
		if grants.has("rules"):
			tk["skills"] = rules
		m.update(tk, 0)
		var learn_n: int = 3 if grants.has("rules") else 0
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
				var want: int = learn_n  # (gd6) Teach draws Learn's comb: arrows only for the rules on (inward)
				check(shafts.size() == want and heads.size() == want and bad == 0, "%s: all %d arrows point %s (%d wrong)" % [tag, shafts.size(), "inward" if bool(pair[2]) else "outward", bad])
				f.free()
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
