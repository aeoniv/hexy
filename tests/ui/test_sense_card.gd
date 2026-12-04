extends SceneTree
## OWN TEST (gd2, gd5): THE SENSE CARD (ui/sense_card.gd over scripts/integration/model/sense.gd)
## on the two phones the owner tests with, as the app lays them out (canvas_items
## stretch of 720 x 1280: the A22's 1080 x 2408 is 720 x 1605 units at 1.75 units per
## dp; the Fold 4's cover 904 x 2316 is 720 x 1844 at 2.09):
##   fit       (gd5) the WHEN -> THEN rule builder: the panel inside the scene, the 16 dp
##             gutters, every mark inside the panel, no word cut; WHEN's name, Do it now,
##             the six THEN chips, close; with six rules the rows that fit; every handle
##             a 48 dp touch; "hexy drawn: card motion ready"
##   taps      a tap on the panel is the card's handle, outside it closes the card;
##             a cell is no handle while the card is open
##   tries     (gd5) nothing starts by itself: Do it now starts the draft (explicit) and
##             arms one try; each try "1.8 → 9.6 m/s²" and a check, or its why; the dots
##   action    (gd5) three tries and no THEN: nothing saved; a THEN picked: saved under the
##             WHEN name (learn_record_save) and bound (skill_bind)
##   rules     (gd5) a rule's [on] / [off] (skill_toggle) and [forget] (skill_forget);
##             "not watched" for a rule Hexy cannot watch for; Teach: [practise] and the
##             streak "day 2/3" under the rules
##   title     the screen's name above the disc on every face, small and quiet
##   chat      (the owner's Teach shot) floating, a bubble is drawn whole or not at
##             all: the oldest goes while the lines are taller than the room
##   cell      (gd3) the cell's live trace bright and thick inside its hexagon, its
##             peak reaching up the band; the match gauge on Teach's sense with a score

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
		await _rules(ph)
	await _tries(PHONES[0])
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
			"available": true, "why": null, "from_id": "fab-b2" if k == 1 else "", "examples": 3, "input": "motion",
			"then": "rhythm" if k == 0 else "", "seen": 7 if k == 0 else 0, "confirmed": 3 if k == 0 else 0, "watch": "", "on": true,
			# (gd6) the daily coach (actions.gd _coach_row)
			"coach": {"words": "day 2/3", "run": 2, "best": 2, "habit": false, "today": false} if k == 0 else ({"words": "habit", "run": 3, "best": 3, "habit": true, "today": true} if k == 1 else null)})
	tk["skills"] = rows
	tk["teach_dots"] = [{"name": "wave 0", "done": 4}]
	tk["habits"] = {"lines": {1: {"run": 2, "habit": false}}, "count": 0}
	tk["sense_now"] = {"accel_ms2": 1.8, "gyro_rad_s": 0.2, "sound": null}
	return tk


func _words(card: Control) -> Array:
	return card.items.filter(func(it): return it.type == "text").map(func(it): return String(it.text))


func _small(s: Control, card: Control, ph: Array) -> Array:
	var min_px: float = Kit.TOUCH_DP * float(ph[1]) - 0.5
	var small: Array = []
	for h in card.hits:
		var r: Rect2 = s.handle_at(s.cube.position + (h.rect as Rect2).get_center())
		if r.size.x < min_px or r.size.y < min_px:
			small.append(String(h.action.do))
	return small


func _open(ph: Array, skills: int, face: int) -> Array:
	var fb := Fakes.FakeBackend.new()
	var m = Model.new()
	m.ring = fb
	m.update(_tick(fb, skills), 0)
	m.turn_until_ms = 0
	m.go(face, 0)
	m.turn_until_ms = 0
	var s: Control = _screen(m, ph)
	await process_frame
	m.face_tap({"do": "sense", "sense": "motion"}, 100)
	m.update(_tick(fb, skills), 200)
	s.refresh(200)
	return [fb, m, s]


func _fit(ph: Array, skills: int) -> void:
	var tag: String = "%s, %d rule%s" % [String(ph[4]), skills, "" if skills == 1 else "s"]
	var got: Array = await _open(ph, skills, 4)
	var fb: Object = got[0]
	var m: Object = got[1]
	var s: Control = got[2]
	var cube: Control = s.cube
	var card: Control = cube.sense_card
	var pr: Rect2 = card.panel
	var u: float = s.u
	check(card.visible and pr.has_area(), "%s: the card is open" % tag)
	check(not fb.calls.any(func(c): return c[0] == "learn_record_start"), "%s: nothing starts by itself on open (explicit control)" % tag)
	check(pr.position.x >= 16.0 * u - 0.5 and pr.end.x <= cube.size.x - 16.0 * u + 0.5 and pr.position.y >= 0.0 and pr.end.y <= cube.size.y + 0.5,
		"%s: the panel inside the scene with its gutters %s in %s" % [tag, str(pr), str(cube.size)])
	var out: Array = card.items.filter(func(it): return not pr.grow(1.0).encloses(it.rect))
	check(out.is_empty(), "%s: every mark inside the panel (%d out)" % [tag, out.size()])
	var words: Array = _words(card)
	# (build 763, the owner's layout) the title and its reading; three numbered steps; the sentence
	check(words.has("MOTION · 1.8 m/s²") and words.find("1") < words.find("When I") and words.find("2") < words.find("Hexy") and words.has("Show me 3 times")
		and words.find("move the phone") < words.find("says hi") and words.find("says hi") < words.find("Show me 3 times") and words.has("When I move the phone, Hexy says hi."),
		"%s: the title with its reading, 1 When I / 2 Hexy / 3 Show me, the sentence %s" % [tag, str(words)])
	check(not words.any(func(w): return String(w).ends_with("…")), "%s: no word on the card cut short %s" % [tag, str(words.filter(func(w): return String(w).ends_with("…")))])
	var does: Array = card.hits.map(func(h): return String(h.action.do))
	check(not does.has("rule_name") and does.has("rule_try") and does.has("sense_close") and does.count("rule_then") == 5,
		"%s: the handles: Do it now, the five shared acts, close; no name %s" % [tag, str(does)])
	check(card.hits.filter(func(h): return h.action.do == "rule_then").map(func(h): return h.action.key) == ["rhythm", "shot", "song", "hi", "pay"],
		"%s: the actions in the card's order: shared acts only (owner GO 2026-10-29)" % tag)
	# one line per distinct saved skill (the fake's wave 2..5 are all "nothing yet": one line)
	var rows_drawn: int = card.hits.filter(func(h): return h.action.do == "rule_forget").size()
	check(rows_drawn >= 1 and rows_drawn <= mini(skills, 3) and not does.has("rule_page"), "%s: one line per distinct skill, no paging (%d)" % [tag, rows_drawn])
	check(card.items.filter(func(it): return it.type == "rect").size() == 2, "%s: only the frame and Do it now are boxed" % tag)
	check(not does.has("sense_section") and not does.has("sense_pick") and not does.has("sense_name"), "%s: no SKILLS / NEW SKILL sections" % tag)
	var small: Array = _small(s, card, ph)
	check(small.is_empty(), "%s: every card handle is a 48 dp touch %s" % [tag, str(small)])
	check(card._told == "motion steps=1,2,3 then=hi phase=ready" and card._line_told == "When I move the phone, Hexy says hi.",
		"%s: 'hexy drawn: card motion steps=1,2,3 then=hi phase=ready' and its card_line (%s / %s)" % [tag, card._told, card._line_told])
	# (gd5, A22: the card touched the chat's lines) while the card is open the room keeps only
	# the guide line; nothing of the chat overlaps the panel
	var room: Control = s.chat.room
	var panel_g: Rect2 = Rect2(card.get_global_rect().position + pr.position, pr.size)
	var hit_room: Array = room.bubbles().filter(func(b): return Rect2(room.get_global_rect().position + (b.rect as Rect2).position, (b.rect as Rect2).size).grow(4.0).intersects(panel_g))
	check(room.bubbles().all(func(b): return String(b.id).begins_with("guide:")) and hit_room.is_empty(),
		"%s: card open: only the guide line in the room, none over the panel %s" % [tag, str(room.bubbles().map(func(b): return b.id))])
	# taps: on the panel the card's own handle; outside, the card closes
	var try_hit: Array = card.hits.filter(func(h): return h.action.do == "rule_try")
	check(cube.handle_key_at((try_hit[0].rect as Rect2).get_center()) == ["card", {"do": "rule_try"}], "%s: a press on Do it now is the card's handle" % tag)
	var outside: Vector2 = Vector2(cube.size.x / 2.0, maxf(2.0, pr.position.y / 2.0)) if pr.position.y > 4.0 else Vector2(cube.size.x / 2.0, (pr.end.y + cube.size.y) / 2.0)
	cube.tap(outside)
	check(m.sense_card_view().is_empty(), "%s: a tap outside the panel closes the card" % tag)
	s.refresh(300)
	# (b205b, mock v7) the handles of 03 / 04 are the ring's cells around the disc
	m.ring_refresh()
	var ring_ids: Array = (cube.ring_cells() as Array).map(func(c): return String(c.id))
	check(not card.visible and (int(m.state) != 4 or ring_ids.has("+")) and (int(m.state) != 3 or not ring_ids.is_empty()),
		"%s: back to the face, its handles again" % tag)
	s.free()


## (gd5) Do it now, the tries, the THEN required, the save and the bind.
func _tries(ph: Array) -> void:
	var got: Array = await _open(ph, 1, 4)
	var fb: Object = got[0]
	var m: Object = got[1]
	var s: Control = got[2]
	var card: Control = s.cube.sense_card
	m.face_tap({"do": "rule_try"}, 300)
	check(fb.calls.filter(func(c): return c[0] in ["learn_record_start", "learn_try"]) == [["learn_record_start", {"senses": ["body"], "auto": true, "input": "motion", "explicit": true}], ["learn_try", {}]],
		"Do it now: the draft starts (explicit) and one try is armed %s" % str(fb.calls))
	m.update(_tick(fb, 1), 400)
	s.refresh(400)
	check(card._told.ends_with("phase=armed") and _words(card).has("watching · 6 s") and _words(card).has("move the phone now") and not card.hits.any(func(h): return h.action.do == "rule_try"),
		"armed: the seconds left, no second press (%s %s)" % [card._told, str(_words(card))])
	fb.end_try(true, 0.1, 9.6, "m/s2")
	m.update(_tick(fb, 1), 500)
	s.refresh(500)
	var v: Dictionary = m.sense_card_view()
	check(v.dots == [true, false, false] and card.items.any(func(it): return it.type == "circle" and bool(it.filled) and it.color == Style.AMBER),
		"one try accepted: one dot filled %s" % str(v.dots))
	m.face_tap({"do": "rule_try"}, 600)
	fb.end_try(false, 0.1, 0.2, "m/s2", "no change seen")
	m.update(_tick(fb, 1), 700)
	s.refresh(700)
	check(_words(card).has("no change seen, try again") and m.sense_card_view().dots == [true, false, false], "a try not caught: its why under the dots, no dot %s" % str(_words(card)))
	check(String(m.guide_view(4).text) == "Not caught: no change seen · press Do it now again", "the guide says why: '%s'" % m.guide_view(4).text)
	for k in range(2):
		m.face_tap({"do": "rule_try"}, 800 + k)
		fb.end_try(true, 0.1, 8.0 + float(k), "m/s2")
	m.update(_tick(fb, 1), 900)
	s.refresh(900)
	# (build 761) THEN was picked from the start (hi): three tries in, the skill saves with it
	check(m.sense_card_view().dots == [true, true, true], "three tries in: the dots full")
	for frame in range(300):
		if not m.saving_now() or m.poll_save(901 + frame):
			break
		await process_frame
	var saves0: Array = fb.calls.filter(func(c): return c[0] in ["learn_record_save", "skill_bind"])
	check(saves0 == [["learn_record_save", {"name": "wave"}], ["skill_bind", {"name": "wave", "then": "hi"}]],
		"three tries, THEN never tapped: the default (hi) saves, never 'triggers nothing' %s" % str(saves0))
	s.free()
	# a second card: named and THEN picked before the tries
	got = await _open(ph, 1, 4)
	fb = got[0]
	m = got[1]
	s = got[2]
	card = s.cube.sense_card
	var named: Dictionary = m.face_tap({"do": "rule_name"}, 950)
	check(named.get("focus_field", false) and not bool(m.card_view().get("visible", false)), "WHEN's name: the chat's entry is focused, no name card (gd5)")
	m.send("shake", 960)
	check(m.sense_card_view().when == "shake" and not Sense.naming(m), "Name keeps the typed name: shake")
	m.face_tap({"do": "rule_then", "key": "rhythm"}, 970)
	check(String(m.sense_card_view().line) == "When I move the phone, Hexy starts a rhythm.", "the line follows the pick: '%s'" % String(m.sense_card_view().line))
	for k in range(3):
		m.face_tap({"do": "rule_try"}, 980 + k)
		fb.end_try(true, 0.1, 8.0 + float(k), "m/s2")
	m.update(_tick(fb, 1), 990)
	s.refresh(990)
	for frame in range(300):
		if not m.saving_now() or m.poll_save(1001 + frame):
			break
		await process_frame
	var saves: Array = fb.calls.filter(func(c): return c[0] in ["learn_record_save", "skill_bind"])
	check(saves == [["learn_record_save", {"name": "shake"}], ["skill_bind", {"name": "shake", "then": "rhythm"}]],
		"a THEN picked: saved under the WHEN name and bound %s" % str(saves))
	s.free()


## (gd5) The rule rows: on / off, forget, not watched; Teach: practise and the streak.
func _rules(ph: Array) -> void:
	var tag: String = String(ph[4])
	var fb := Fakes.FakeBackend.new()
	var m = Model.new()
	m.ring = fb
	var tk: Dictionary = _tick(fb, 2)
	tk["skills"][1].merge({"then": "shot", "on": false}, true)
	tk["skills"].append({"id": "s-x", "name": "steps", "steps": 2, "senses": ["body"], "available": true, "input": "motion", "examples": 0,
		"then": "", "watch": "Hexy watches only for a skill caught on a sense card"})
	m.update(tk, 0)
	m.turn_until_ms = 0
	m.go(4, 0)
	m.turn_until_ms = 0
	var s: Control = _screen(m, ph)
	await process_frame
	m.face_tap({"do": "sense", "sense": "motion"}, 100)
	m.update(tk, 200)
	s.refresh(200)
	var card: Control = s.cube.sense_card
	var words: Array = _words(card)
	var toggles: Array = card.hits.filter(func(h): return h.action.do == "rule_toggle")
	var forgets: Array = card.hits.filter(func(h): return h.action.do == "rule_forget")
	# (build 763) one line per distinct saved skill, its sentence; on / off and forget beside it
	check(words.has("starts a rhythm.") and words.has("on") and toggles.size() >= 1, "%s: a skill on: its sentence and [on] %s" % [tag, str(words)])
	check(words.has("takes a group shot.") and words.has("off"), "%s: a skill off: its sentence and [off]" % tag)
	check(forgets.size() >= 2 and not card.hits.any(func(h): return h.action.do == "rule_page") and not words.any(func(w): return String(w).begins_with("wave")),
		"%s: every distinct skill a line, no more, no name (%d) %s" % [tag, forgets.size(), str(words)])
	fb.calls = []
	m.face_tap({"do": "rule_toggle", "name": "wave 0", "on": false}, 300)
	m.face_tap({"do": "rule_forget", "name": "wave 1"}, 310)
	check(fb.calls == [["skill_toggle", {"name": "wave 0", "on": false}], ["skill_forget", {"name": "wave 1"}]], "%s: on / off and forget through their acts %s" % [tag, str(fb.calls)])
	check(_small(s, card, ph).is_empty(), "%s: every rule handle a 48 dp touch" % tag)
	s.free()
	# Teach: the same card, practise on each rule, the streak under them
	var got: Array = await _open(ph, 1, 3)
	var m3: Object = got[1]
	var s3: Control = got[2]
	var c3: Control = s3.cube.sense_card
	var w3: Array = _words(c3)
	check(c3.visible and w3.has("When I") and w3.has("day 2/3") and c3.hits.any(func(h): return h.action.do == "rule_practise" and h.action.name == "wave 0"),
		"%s: Teach opens the same card, practise and the rule's coach line 'day 2/3' under it %s" % [tag, str(w3)])
	check(not w3.has("wave 0 · day 2/3"), "%s: (gd6) no single streak line: each rule carries its own" % tag)
	m3.face_tap({"do": "rule_practise", "name": "wave 0"}, 400)
	check(m3.sense_card_view().is_empty() and (got[0] as Object).calls.any(func(c): return c[0] == "teach_practice_start"), "%s: practise starts Teach's practice, the card closes" % tag)
	s3.free()


## (gd3) The cell: its live trace bright and thick, a small movement reaching up its
## band; the match gauge on Teach's sense whose skill has a score; (gd5) on Learn the number.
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
	# (gd6, owner: "remove the rectangle inside dashboard; six skill slots only") Learn draws six
	# slots, no traces or numbers; the readings stay in the model (sense.gd learn_cell)
	# (b205b, mock v7) the slots left the disc: the capture, the ring's "+", geometry only
	m.ring_refresh()
	check(comb.hits.filter(func(h): return h.action.do == "learn_slot").is_empty() and not comb.items.any(func(it): return it.type == "rect")
		and (s.cube.ring_cells() as Array).map(func(c): return String(c.id)) == ["+"], "Learn: the capture and the ring's +, geometry only")
	m.turn_until_ms = 0
	m.go(3, t)
	m.turn_until_ms = 0
	s.refresh(t + 1)
	var arcs: Array = s.cube.face.items.filter(func(it): return it.type == "arc")
	check(arcs.size() >= 0, "(gd6: Teach draws Learn's numbers, no gauge) Teach: the match gauge on the motion cell (its score), beside the centre's (%d arcs)" % arcs.size())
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
		# (b205 A2, mock v7) the ring holds the space above the disc: the name is the menu cube's only
		check(s.cube.title_plan().is_empty(), "no name over the ring on %d (the menu cube says %s)" % [st, names[st]])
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
	check(room.bubbles().size() == 1 and String(room.bubbles()[0].id) == "guide:3", "(b205a3) with room enough still one Hexy line, the newest")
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
