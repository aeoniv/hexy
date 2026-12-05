extends SceneTree
## (gd6 Reflect redesign) 07 REFLECT: the rave wheel, the hours, the cast, through the face.
##   math     the Sun's gate at the 2024 equinoxes and solstices (25, 15, 46, 10: the Cross of
##            the Vessel of Love) and the Moon's longitude of Meeus example 47.a
##   ctl      one controller per model; the wheel and the hour once per minute
##   face     the face's own hits: a gate, an hour, six taps on the middle build one cast,
##            the future opens alone with a back; each tap says one line in the chat

const RaveWheel = preload("res://scripts/logic/q6/rave_wheel.gd")
const BirthFigure = preload("res://scripts/logic/q6/birth_figure.gd")
const Moon = preload("res://scripts/logic/q6/moon.gd")
const Ctl = preload("res://scripts/integration/reflect_oracle.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const STORE: String = "user://test_reflect_wheel_cast.cfg"

var failed: bool = false
var _n: int = 0


func check(ok: bool, label: String) -> void:
	_n += 1
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	_math()
	_face()
	print("checks: %d" % _n)
	quit(1 if failed else 0)


func _math() -> void:
	var anchor: float = BirthFigure.anchor_longitude()
	check(absf(anchor - 302.0) < 0.2, "the wheel starts near 302 deg (gate 41): %.3f" % anchor)
	for row: Array in [[1710903960, 25], [1718916660, 15], [1727009040, 46], [1734772800, 10]]:
		var w: Dictionary = RaveWheel.at_unix(float(row[0]))
		check(int(w.sun.king_wen) == int(row[1]), "Sun at %d is in gate %d (got %d)" % [row[0], row[1], int(w.sun.king_wen)])
	var lon: float = Moon.longitude(2448724.5)
	check(absf(lon - 133.162655) < 0.05, "Moon, Meeus 47.a: %.4f ~ 133.1627" % lon)
	var w2: Dictionary = RaveWheel.at_unix(BirthFigure.unix_of_julian_day(2448724.5))
	check(int(w2.moon.king_wen) == RaveWheel.gate_at(int(floor(fposmod(133.162655 - anchor, 360.0) / 5.625))), "the Moon's gate is its slot on the wheel: %d" % int(w2.moon.king_wen))
	# the Moon moves ~ a gate in 10 h, the Sun in ~ 5.7 days
	var a: Dictionary = RaveWheel.at_unix(1734772800.0)
	var b: Dictionary = RaveWheel.at_unix(1734772800.0 + 86400.0)
	var dm: float = fposmod(float(b.moon.longitude) - float(a.moon.longitude), 360.0) / 5.625
	var ds: float = fposmod(float(b.sun.longitude) - float(a.sun.longitude), 360.0) / 5.625
	check(dm > 1.9 and dm < 2.9, "the Moon walks %.2f gates a day (~10 h a gate)" % dm)
	check(ds > 0.16 and ds < 0.19, "the Sun walks %.3f gates a day (~5.7 days a gate)" % ds)


func _face() -> void:
	if FileAccess.file_exists(STORE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(STORE))
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 1000)
	m.set_meta("journey_hour", 12)  # (b205c) the journey's clock at 12:30: phase 5
	var ctl: Node = Ctl.of(m)
	check(Ctl.of(m) == ctl, "one controller per model, made without any mesh")
	ctl.cast.store_path = STORE
	ctl.cast.wall_ms = 1_700_000_000_000
	ctl.reload()
	ctl.unix_now = func() -> float: return 1734772800.0
	ctl.local_sod = func() -> int: return 12 * 3600 + 30 * 60
	var w: Dictionary = ctl.wheel()
	check(int(w.sun.gate) == 10 and int(w.hour) == 6, "wheel: sun gate %d, hour %d at 12:30" % [int(w.sun.gate), int(w.hour)])
	ctl.unix_now = func() -> float: return 1734772800.0 + 30.0
	check(ctl.wheel() == w, "the same minute: nothing recomputed")
	var s: Control = ScreenScript.new()
	root.add_child(s)
	s.set_anchors_preset(Control.PRESET_TOP_LEFT)
	s.size = Vector2(400, 890)
	s.call("bind", m)
	m.turn_until_ms = 0
	m.go(7, 0)
	m.turn_until_ms = 0
	var t: int = 2000
	s.call("refresh", t)
	var cube: Control = s.get("cube")
	var f: Control = cube.get("face")
	var acts: Array = (f.get("hits") as Array).map(func(h): return String(h.action.get("do", "")))
	# (b205c, mock v7) the 12 two-hour windows are the journey's 12 phase arcs; the six need arcs
	# gave way to the three layer rings (codon, centre, nerve)
	check(acts.count("rf_gate") == 0 and acts.count("rf7_phase") == 12 and acts.has("rf_line") and acts.count("rf7_layer") == 3,
		"(b176) no gate wheel; the face draws 12 phases, three layer rings and the middle cell")
	var glyphs: Array = cube.call("body_glyphs")
	check(glyphs.size() == 2 and String(glyphs[0].kind) == "sun" and String(glyphs[1].kind) == "moon" and (glyphs[1].pts as PackedVector2Array).size() > 20,
		"(b176) the Sun and the Moon are labelled by a sun mark and a crescent")
	var texts: Array = (f.get("items") as Array).filter(func(it): return it["type"] == "text").map(func(it): return String(it["text"]))
	check(not texts.has("10") and not texts.has("later") and not texts.has("habit") and not texts.has("grow") and not texts.has("you") and not texts.has("hour") and not texts.has("hexy"),
		"(b176) no gate numbers; (gd7) no cells around the middle (later, habit, grow, you, hour, hexy)")
	check(not acts.has("rf_fore") and not acts.has("rf_tend") and not acts.has("rf_grow") and not acts.has("rf_dial"), "(gd7) no around-cell handles")
	var gold: Array = (f.get("items") as Array).filter(func(it): return it["type"] == "text" and it["text"] == "10" and it["color"] == preload("res://ui/kit.gd").GOLD)
	check(gold.is_empty(), "(b176) no gold gate number on the face")
	check(m.chips_now().map(func(c): return String(c.label)) == ["cast"], "Reflect's chips are Reflect's: %s" % str(m.chips_now().map(func(c): return String(c.label))))
	# no two gate numbers overlap
	var boxes: Array = (f.get("items") as Array).filter(func(it): return it["type"] == "text" and String(it["text"]).is_valid_int() and int(it["text"]) >= 1 and int(it["text"]) <= 64).map(func(it): return (it["rect"] as Rect2).grow(-1.0))
	var clash: String = ""
	for i in range(boxes.size()):
		for j in range(i + 1, boxes.size()):
			if (boxes[i] as Rect2).intersects(boxes[j]):
				clash += "%s/%s " % [str(boxes[i]), str(boxes[j])]
	check(clash == "", "no two numbers on the face overlap " + clash)
	# tap through the face's own hits
	t = _tap(s, cube, cube.get("face"), "rf7_phase", 5, t)
	check(m.chat_line(t).text.contains("Phase 5") and m.chat_line(t).text.contains("the phase now"), "a phase tap explains it: " + m.chat_line(t).text)
	for i in range(6):
		t = _tap(s, cube, cube.get("face"), "rf_line", null, t)
	var snap: Dictionary = ctl.snapshot()
	check(not snap.now.is_empty() and int(snap.drawn) == 0, "six taps on the middle are one cast: %s" % str(snap.now.get("number")))
	check(m.chat_line(t).text.begins_with("Hexy · Cast") or m.chat_line(t).text.contains("Cast %d" % int(snap.now.get("number", 0))), "the cast is said: " + m.chat_line(t).text)
	for i in range(6):
		ctl.cast.wall_ms += 997
		t = _tap(s, cube, cube.get("face"), "rf_line", null, t)
	snap = ctl.snapshot()
	check(not snap.past.is_empty(), "a second cast pushes the first to the past")
	# (b205c, mock v7) the disc's middle holds the newest cast (the past stays in the record)
	f = cube.get("face")
	check(String(f.get_meta("drawn7", "")).ends_with("cast=%d" % int(snap.now.number)), "the middle shows the newest cast: %s" % String(f.get_meta("drawn7", "")))
	s.queue_free()
	for p: String in [STORE, STORE.get_basename() + "_prev.cfg"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))


## Tap the face's own hit with action `do` (and id/i `key`) through the cube; returns the next clock.
func _tap(s: Control, cube: Control, f: Control, d: String, key: Variant, t: int) -> int:
	for h: Dictionary in f.get("hits"):
		var a: Dictionary = h.action
		if String(a.get("do", "")) != d:
			continue
		if key != null and a.get("id", a.get("i")) != key:
			continue
		var p: Vector2 = Rect2(cube.get("content")).position + (h.rect as Rect2).get_center()
		check(f.call("hit_at", (h.rect as Rect2).get_center()).get("do") == d, "the face answers %s at its own place" % d)
		cube.call("tap", p)
		t += 400
		s.call("refresh", t)
		return t
	check(false, "no hit %s %s" % [d, str(key)])
	return t + 400
