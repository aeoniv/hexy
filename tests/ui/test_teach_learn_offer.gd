extends SceneTree
## (lt1) Teach takes in the skill a linked Hexy offers (no held skill needed);
## Learn says which Hexys are near for a held skill, from the real peers list.
const Model = preload("res://scripts/integration/screen_model.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const TeachFace = preload("res://ui/faces/face_teach_comb.gd")  # (gd6) the retired comb
const LearnFace = preload("res://ui/faces/face_learn_comb.gd")  # (gd6) the retired Learn comb, kept
var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	failed = failed or not ok


func _initialize() -> void:
	var fb := Fakes.FakeBackend.new()
	fb.mesh_on = true
	var f: Dictionary = fb.tick_fields(0.7)
	# Teach with nothing held: a linked Hexy offers "stretch".
	var g: Dictionary = f.duplicate(true)
	g["skills"] = []
	g["records"] = []
	g["peers"][0]["skills"] = ["stretch"]
	var m = Model.new()
	m.ring = fb
	m.update(g, 0)
	m.go(3, 0)
	m.turn_until_ms = 0
	var v: Dictionary = m.face_view(3)
	var l = TeachFace.new()
	root.add_child(l)
	l.size = Vector2.ONE * 232.0
	l.show_view(v, 1.0)
	var cen: Array = l.hits.filter(func(h): return h.action.get("do") == "teach_centre")
	check(not cen.is_empty(), "03 with only an offer, the centre takes it in (no teach_empty)")
	check(l.hits.filter(func(h): return h.action.get("do") == "teach_empty").is_empty(), "03 the centre does not send away")
	if not cen.is_empty():
		m.face_tap(cen[0].action, 10)
	check(fb.calls.any(func(c): return c[0] == "skill_request" and c[1].get("name") == "stretch" and c[1].get("peer") == "fab-b2"), "03 centre asks the linked Hexy for stretch")
	# Learn: a held body skill, one Hexy near.
	var m2 = Model.new()
	m2.ring = fb
	m2.update(f, 0)
	m2.go(4, 0)
	m2.turn_until_ms = 0
	var v4: Dictionary = m2.face_view(4)
	check(v4.near == ["hexy-b2"] and v4.held.size() == 1 and v4.held[0].door == "movement", "04 view: near Hexys and the held skill's door")
	var t = LearnFace.new()
	root.add_child(t)
	t.size = Vector2.ONE * 232.0
	t.show_view(v4, 1.0)
	# (gd5) 04 holds only the senses: no door, so no door handle (the mesh offers a skill at its save)
	var offer: Array = t.hits.filter(func(h): return h.action.get("do") == "learn_offer")
	check(offer.is_empty(), "04 (gd5) no door on Learn: no offer handle on the comb")
	m2.face_tap({"do": "learn_offer", "i": 3}, 20)
	check(String(m2._last_said).find("wave: offered to") >= 0, "04 tap says the skill and who it is offered to: " + String(m2._last_said))
	# No Hexy near: honest.
	var h: Dictionary = f.duplicate(true)
	h["peers"][0]["linked"] = false
	var m3 = Model.new()
	m3.ring = fb
	m3.update(h, 0)
	check(Model.Learn.near_names(m3).is_empty(), "04 an unlinked Hexy is not near")
	quit(1 if failed else 0)
