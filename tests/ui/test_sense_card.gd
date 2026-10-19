extends SceneTree
## OWN TEST (gd2): THE SENSE CARD (ui/sense_card.gd over scripts/integration/model/sense.gd)
## on the two phones the owner tests with, as the app lays them out (canvas_items
## stretch of 720 x 1280: the A22's 1080 x 2408 is 720 x 1605 units at 1.75 units per
## dp; the Fold 4's cover 904 x 2316 is 720 x 1844 at 2.09):
##   fit       the panel inside the scene, the 16 dp gutters, every mark inside the
##             panel; with six skills the sections that are not the focus fold to
##             their title line; every handle a 48 dp touch
##   taps      a tap on the panel is the card's handle, outside it closes the card;
##             a cell is no handle while the card is open
##   proof     "hexy drawn: card motion new" (the drawn sense and focus)
##   title     the screen's name above the disc on every face, small and quiet
##   chat      (the owner's Teach shot) floating, a bubble is drawn whole or not at
##             all: the oldest goes while the lines are taller than the room
##   then      (gd3) each skill row: "seen n× · k/5 · mine" and its THEN chip (a
##             handle; "nothing" unbound, "start rhythm" bound), "not watched" for a
##             skill Hexy cannot watch for; no [share] (no share act exists)
##   words     (gd3) NEW SKILL's "do the movement once" drawn whole on its own line
##   focus     (gd3, gd2 check D7) Teach with no streak to show: SKILLS is open
##   cell      (gd3) the cell's live trace bright and thick inside its hexagon, its
##             peak reaching up the band; the match gauge only on a sense with a score

const Model = preload("res://scripts/integration/screen_model.gd")
const Screen = preload("res://ui/screen.gd")
const Kit = preload("res://ui/kit.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const ChatRoom = preload("res://ui/chat/chat_room.gd")
const Sense = preload("res://scripts/integration/model/sense.gd")
const Style = preload("res://ui/style.gd")

## [size in units, units per dp, cutout on top, gesture bar below, name]
const PHONES: Array = [
	[Vector2(720, 1605), 1.75, 40.0, 32.0, "a22"],
	[Vector2(720, 1844), 2.09, 40.0, 32.0, "fold cover"],
]

var failed: bool = false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for ph in PHONES:
		for skills in [1, 6]:
			await _fit(ph, skills)
		await _then(ph)
	await _words(PHONES[0])
	await _cell(PHONES[0])
	await _titles(PHONES[0])
	_chat_whole()
	quit(1 if failed else 0)


func _screen(m: Object, ph: Array) -> Control:
	var s: Control = Screen.new()
	root.add_child(s)
	s.set_anchors_preset(Control.PRESET_TOP_LEFT)
	s.position = Vector2.ZERO
	s.dp_override = float(ph[1])
	var sz: Vector2 = ph[0]
	s.safe_override = Rect2(0.0, float(ph[2]), sz.x, sz.y - float(ph[2]) - float(ph[3]))
	s.size = sz
	s.bind(m)
	return s


func _tick(fb: Object, skills: int) -> Dictionary:
	var tk: Dictionary = Fakes.nothing()
	tk.merge(fb.call("tick_fields", 0.7), true)
	var rows: Array = []
	for k in range(skills):
		rows.append({"id": "s-%d" % k, "name": "wave %d" % k, "need": null, "line": null, "steps": 1, "senses": ["body"], "at_ms": 0,
			"available": true, "why": null, "from_id": "fab-b2" if k == 1 else "", "examples": 3, "input": "motion"})
	tk["skills"] = rows
	tk["teach_dots"] = [{"name": "wave 0", "done": 4}]
	tk["habits"] = {"lines": {1: {"run": 2, "habit": false}}, "count": 0}
	tk["sense_now"] = {"accel_ms2": 1.8, "gyro_rad_s": 0.2, "sound": null}
	return tk


func _fit(ph: Array, skills: int) -> void:
	var tag: String = "%s, %d skill%s" % [String(ph[4]), skills, "" if skills == 1 else "s"]
	var fb := Fakes.FakeBackend.new()
	var m = Model.new()
	m.ring = fb
	m.update(_tick(fb, skills), 0)
	m.turn_until_ms = 0
	m.go(4, 0)
	m.turn_until_ms = 0
	var s: Control = _screen(m, ph)
	await process_frame
	m.face_tap({"do": "sense", "sense": "motion"}, 100)
	for k in range(3):
		fb.catch_example(1200)
	m.update(_tick(fb, skills), 200)
	s.refresh(200)
	var cube: Control = s.cube
	var card: Control = cube.sense_card
	var pr: Rect2 = card.panel
	var u: float = s.u
	check(card.visible and pr.has_area(), "%s: the card is open" % tag)
	check(pr.position.x >= 16.0 * u - 0.5 and pr.end.x <= cube.size.x - 16.0 * u + 0.5 and pr.position.y >= 0.0 and pr.end.y <= cube.size.y + 0.5,
		"%s: the panel inside the scene with its gutters %s in %s" % [tag, str(pr), str(cube.size)])
	var out: Array = card.items.filter(func(it): return not pr.grow(1.0).encloses(it.rect))
	check(out.is_empty(), "%s: every mark inside the panel (%d out)" % [tag, out.size()])
	var titles: Array = card.items.filter(func(it): return it.type == "text" and String(it.text).begins_with("SKILLS"))
	check(titles.size() == 1, "%s: the SKILLS title is drawn" % tag)
	var focus_open: bool = card.hits.any(func(h): return h.action.do == "sense_name") and card.hits.any(func(h): return h.action.do == "sense_discard")
	check(focus_open, "%s: the focus (NEW SKILL) is open: name it, discard" % tag)
	var rows_drawn: int = card.hits.filter(func(h): return h.action.do == "sense_pick").size()
	if skills == 6:
		check(rows_drawn == 0 or rows_drawn == 6, "%s: SKILLS whole or folded to its title (%d rows)" % [tag, rows_drawn])
	else:
		check(rows_drawn == 1 and card.hits.any(func(h): return h.action.do == "sense_do") and card.hits.any(func(h): return h.action.do == "sense_then")
			and not card.hits.any(func(h): return h.action.do == "sense_share"), "%s: the one skill, its do and its then chip, no share" % tag)
	var min_px: float = Kit.TOUCH_DP * float(ph[1]) - 0.5
	var small: Array = []
	for h in card.hits:
		var c: Vector2 = cube.position + (h.rect as Rect2).get_center()
		var r: Rect2 = s.handle_at(c)
		if r.size.x < min_px or r.size.y < min_px:
			small.append(String(h.action.do))
	check(small.is_empty(), "%s: every card handle is a 48 dp touch %s" % [tag, str(small)])
	check(card._told == "motion new", "%s: 'hexy drawn: card motion new'" % tag)
	# taps: on the panel the card's own handle; outside, the card closes
	var name_hit: Array = card.hits.filter(func(h): return h.action.do == "sense_name")
	check(cube.handle_key_at((name_hit[0].rect as Rect2).get_center()) == ["card", {"do": "sense_name"}], "%s: a press on name it is the card's handle" % tag)
	var outside: Vector2 = Vector2(cube.size.x / 2.0, maxf(2.0, pr.position.y / 2.0)) if pr.position.y > 4.0 else Vector2(cube.size.x / 2.0, (pr.end.y + cube.size.y) / 2.0)
	cube.tap(outside)
	check(m.sense_card_view().is_empty(), "%s: a tap outside the panel closes the card" % tag)
	s.refresh(300)
	check(not card.visible and cube.face.hits.any(func(h): return h.action.do == "sense"), "%s: back to the honeycomb, its cells handles again" % tag)
	s.free()


## (gd3) The SKILLS rows on Teach with no streak (D7): the then chips, seen n×, k/5.
func _then(ph: Array) -> void:
	var tag: String = String(ph[4])
	var fb := Fakes.FakeBackend.new()
	var m = Model.new()
	m.ring = fb
	var tk: Dictionary = _tick(fb, 3)
	tk["skills"][0].merge({"then": "rhythm", "seen": 7, "confirmed": 3, "score": 0.82, "watch": ""}, true)
	tk["skills"][1].merge({"then": "", "seen": 0, "confirmed": 0, "score": null, "watch": ""}, true)
	tk["skills"][2].merge({"examples": 0, "steps": 2, "watch": "Hexy watches only for a skill caught on a sense card"}, true)
	tk.erase("habits")
	m.update(tk, 0)
	m.turn_until_ms = 0
	m.go(3, 0)
	m.turn_until_ms = 0
	var s: Control = _screen(m, ph)
	await process_frame
	m.face_tap({"do": "sense", "sense": "motion"}, 100)
	m.update(tk, 200)
	s.refresh(200)
	var card: Control = s.cube.sense_card
	var words: Array = card.items.filter(func(it): return it.type == "text").map(func(it): return String(it.text))
	check(card.hits.filter(func(h): return h.action.do == "sense_pick").size() == 3, "%s: Teach with no streak: SKILLS is the open section (D7)" % tag)
	check(words.has("start rhythm") and words.has("nothing") and words.has("not watched") and words.has("→"), "%s: the then chips: start rhythm, nothing, not watched %s" % [tag, str(words)])
	check(words.has("seen 7× · 3/5 · mine") and words.has("seen 0× · 0/5 · from fab-b2"), "%s: seen n× from recognitions, the yes k/5, mine / from %s" % [tag, str(words)])
	var thens: Array = card.hits.filter(func(h): return h.action.do == "sense_then")
	check(thens.size() == 2 and thens.map(func(h): return int(h.action.i)) == [0, 1], "%s: a then chip on each watched skill" % tag)
	var min_px: float = Kit.TOUCH_DP * float(ph[1]) - 0.5
	var small: Array = []
	for h in card.hits:
		var r: Rect2 = s.handle_at(s.cube.position + (h.rect as Rect2).get_center())
		if r.size.x < min_px or r.size.y < min_px:
			small.append(String(h.action.do))
	check(small.is_empty() and s.cube.handle_key_at((thens[0].rect as Rect2).get_center()) == ["card", {"do": "sense_then", "i": 0}],
		"%s: the then chip is a 48 dp handle of the card, every handle too %s" % [tag, str(small)])
	var pr: Rect2 = card.panel
	check(card.items.all(func(it): return pr.grow(1.0).encloses(it.rect)), "%s: every mark inside the panel" % tag)
	# a tap binds the next trigger through skill_bind
	fb.calls = []
	m.face_tap({"do": "sense_then", "i": 0}, 300)
	m.face_tap({"do": "sense_then", "i": 1}, 310)
	check(fb.calls.filter(func(cl): return cl[0] == "skill_bind").map(func(cl): return cl[1]) == [{"name": "wave 0", "then": "shot"}, {"name": "wave 1", "then": "rhythm"}],
		"%s: a tap binds the next trigger: rhythm → shot, nothing → rhythm %s" % [tag, str(fb.calls)])
	s.free()


## (gd3) NEW SKILL's words: whole, on their own line (they were cut beside the dots).
func _words(ph: Array) -> void:
	var fb := Fakes.FakeBackend.new()
	var m = Model.new()
	m.ring = fb
	m.update(_tick(fb, 1), 0)
	m.turn_until_ms = 0
	m.go(4, 0)
	m.turn_until_ms = 0
	var s: Control = _screen(m, ph)
	await process_frame
	m.face_tap({"do": "sense", "sense": "motion"}, 100)
	m.update(_tick(fb, 1), 200)
	s.refresh(200)
	var card: Control = s.cube.sense_card
	var words: Array = card.items.filter(func(it): return it.type == "text").map(func(it): return String(it.text))
	check(words.has("do the movement once"), "NEW SKILL's words drawn whole on their own line %s" % str(words))
	check(not words.any(func(w): return String(w).ends_with("…")), "no word on the card cut short %s" % str(words.filter(func(w): return String(w).ends_with("…"))))
	s.free()


## (gd3) The cell: its live trace bright and thick, a small movement reaching up its
## band; the match gauge on a sense whose skill has a score.
func _cell(ph: Array) -> void:
	var fb := Fakes.FakeBackend.new()
	var m = Model.new()
	m.ring = fb
	var t: int = 0
	for i in range(20):
		var tk: Dictionary = _tick(fb, 1)
		tk["skills"][0]["score"] = 0.8
		tk["human_signals"][2]["value"] = 0.05 + 0.05 * sin(float(i))
		m.update(tk, t)
		t += 250
	m.turn_until_ms = 0
	m.go(4, t)
	m.turn_until_ms = 0
	var s: Control = _screen(m, ph)
	await process_frame
	s.refresh(t)
	var comb: Control = s.cube.face
	var traces: Array = comb.items.filter(func(it): return it.type == "polyline" and it.get("color") == Style.BRIGHT)
	var tall: bool = false
	for it in traces:
		var ys: Array = Array(it.pts).map(func(p): return float(p.y))
		tall = tall or (float(ys.max()) - float(ys.min())) > 6.0 * s.u
	check(not traces.is_empty() and traces.all(func(it): return float(it.width) >= Style.STRUT * s.u - 0.01), "the cell trace is bright and thick (%d traces)" % traces.size())
	check(tall, "a small movement still reaches up the trace's band (scaled to its peak over the floor)")
	var arcs: Array = comb.items.filter(func(it): return it.type == "arc")
	check(arcs.size() >= 4, "the match gauge is back on the motion cell (its score), beside the centre's (%d arcs)" % arcs.size())
	s.free()


func _titles(ph: Array) -> void:
	var m = Model.new()
	m.update(Fakes.nothing(), 0)
	var s: Control = _screen(m, ph)
	await process_frame
	var names: Dictionary = {2: "Live", 3: "Teach", 4: "Learn", 5: "Connect", 6: "Share", 7: "Reflect"}
	for st in names:
		m.turn_until_ms = 0
		m.go(st, 0)
		m.turn_until_ms = 0
		s.refresh(1000)
		var tp: Dictionary = s.cube.title_plan()
		var above: bool = not tp.is_empty() and Vector2(tp.at).y < s.cube.centre.y - s.cube.inner and Vector2(tp.at).y > 0.0
		check(not tp.is_empty() and tp.text == names[st] and int(tp.size) == Style.type_px(Style.SMALL, s.u) and above,
			"the screen's name above the disc on %d: %s" % [st, str(tp)])
	m.turn_until_ms = 0
	m.go(8, 0)
	s.refresh(1000)
	check(s.cube.title_plan().is_empty(), "no name in 08")
	s.free()


func _chat_whole() -> void:
	var room: Control = ChatRoom.new()
	root.add_child(room)
	room.now_override = 1000
	room.size = Vector2(360, 150)
	var long: String = "a Hexy near: you are Field, they are Field, and this line is long enough to wrap over three rows of the room"
	var bubbles: Array = [{"id": "said:1", "side": "hexy", "text": long, "sub": [], "chips": [{"id": "c1", "label": "leave", "live": true}]},
		{"id": "said:2", "side": "hexy", "text": "I am feeling something, I do not know what exactly, but I can tell", "sub": [], "chips": []},
		{"id": "guide:3", "side": "hexy", "text": "hexy-65d8 offers Recorded skill · tap take to learn it from them", "sub": [], "chips": [{"id": "guide|take", "label": "take", "live": true}]}]
	room.show_view({"open": false, "bubbles": bubbles}, 1.0)
	var drawn: Array = room.bubbles()
	var whole: bool = drawn.all(func(b): return (b.rect as Rect2).position.y >= -0.5)
	check(whole and not drawn.is_empty() and String(drawn[-1].id) == "guide:3", "floating: every bubble drawn whole, the newest kept (%s)" % str(drawn.map(func(b): return [b.id, (b.rect as Rect2).position.y])))
	check(room.chips().all(func(c): return (c.rect as Rect2).position.y >= -0.5), "floating: no chip cut at the top")
	room.size = Vector2(360, 2000)
	room.show_view({"open": false, "bubbles": bubbles}, 1.0)
	check(room.bubbles().size() == 3, "with room enough every line stays")
	# A card waiting for its answer outlasts chips of the moment; the card that asks a word outlasts one that does not.
	room.size = Vector2(360, 130)
	room.show_view({"open": false, "bubbles": [
		{"id": "card:1:permission", "side": "hexy", "text": "Let Hexy sense: motion, compass, coarse place", "sub": ["the microphone is used only during a sound skill"], "chips": [{"id": "drop|p|Allow all", "label": "Allow all", "live": true}], "fold": true},
		{"id": "offer", "side": "hexy", "text": "", "sub": [], "chips": [{"id": "act|a", "label": "download words", "live": true}, {"id": "act|b", "label": "download brain", "live": true}, {"id": "act|c", "label": "learn", "live": true}, {"id": "act|d", "label": "teach wave", "live": true}]}]}, 1.0)
	check(room.bubbles().map(func(b): return b.id) == ["card:1:permission"] and room.chips().any(func(c): return c.label == "Allow all"), "a card outlasts the newest chips of the moment %s" % str(room.bubbles().map(func(b): return b.id)))
	room.show_view({"open": false, "bubbles": [
		{"id": "card:4:name", "side": "hexy", "text": "Not saved: step 1 formed no code: nothing moved enough for the brain to tell it from rest", "sub": [], "chips": [{"id": "drop|n|Save", "label": "Save", "live": true}], "fold": true, "field": true, "value": ""},
		{"id": "card:1:permission", "side": "hexy", "text": "Let Hexy sense: motion, compass, coarse place", "sub": ["the microphone is used only during a sound skill"], "chips": [{"id": "drop|p|Allow all", "label": "Allow all", "live": true}], "fold": true}]}, 1.0)
	check(room.bubbles().map(func(b): return b.id) == ["card:4:name"], "the card asking a word (the entry is its field) outlasts Allow all %s" % str(room.bubbles().map(func(b): return b.id)))
	room.free()


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
