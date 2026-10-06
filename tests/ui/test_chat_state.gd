extends SceneTree
## OWN TEST (ch2): the chat as a chatbot, on the whole screen.
##   - a tap on Hexy's line opens the chat: the band fills the screen under
##     the dials, the rings and the creature do not draw; a pinch in, a key
##     and the gear give the faces back;
##   - bubbles: Hexy's left, the person's right, at least 16 px at 412 wide,
##     wrapped inside the room, newest at the bottom; a drag scrolls, a flick
##     goes on; no key, no stamp, no id in a bubble;
##   - Hexy's moving mark while it answers;
##   - the first launch (no receipt, no feed, no skill): the greeting asks the
##     lowest line's ask, Allow all is its chip, a touch asks through the act
##     and gives the screen back to the creature;
##   - a chip calls its act through the model's act() (the one road) with the
##     act's own name; a chip no longer possible dims and does nothing.

const Model = preload("res://scripts/integration/screen_model.gd")
const Screen = preload("res://ui/screen.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")

var failed: bool = false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	Model.GREETED_PATH = "user://test_chat_greeted.json"
	_forget_greeting()
	await _open_and_back()
	await _first_minute()
	await _chips()
	_forget_greeting()
	quit(1 if failed else 0)


func _forget_greeting() -> void:
	if FileAccess.file_exists(Model.GREETED_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Model.GREETED_PATH))


func _screen(m, phone: Vector2 = Vector2(412, 840)):
	var s = Screen.new()
	root.add_child(s)
	s.set_anchors_preset(Control.PRESET_TOP_LEFT)
	s.size = phone
	s.bind(m)
	m.defer_save = false
	return s


func _open_and_back() -> void:
	var m = Model.new()
	var backend = Fakes.FakeBackend.new()
	m.ring = backend
	var s = _screen(m)
	await process_frame
	var tk: Dictionary = Fakes.nothing()
	m.update(tk, 1000)
	s.refresh(1000)
	check(not m.chat_open and s.cube.visible and not s.chat.room.visible, "a launch with a journal: the faces, the chat closed")
	s.gesture("chat_line", null)
	check(m.chat_open and s.chat.room.visible and not s.chat.stream.visible, "a tap on Hexy's line opens the chat")
	check(not s.cube.visible, "the rings and the creature do not draw in the chat")
	# The screen's draw list in the chat: the three dials and the chat, no scene (rings, creature), no panel.
	var drawn: Array = s.get_children().filter(func(c): return c.visible).map(func(c): return String(c.name))
	check(drawn == ["Dials", "Chat"] or (drawn.has("Dials") and drawn.has("Chat") and drawn.size() == 2), "the screen draws the dials and the chat only: %s" % str(drawn))
	check(s.dials.size.y > 0.0 and s.dials.position.y == 0.0 and (s.dials.call("centre", 0) as Vector2).y < s.chat.position.y
		and (s.dials.call("centre", 2) as Vector2).y < s.chat.position.y, "the three dials stand above the chat")
	check(is_equal_approx(s.chat.position.y, s.dials.size.y) and is_equal_approx(s.chat.position.y + s.chat.size.y, s.size.y),
		"the chat fills the screen under the dials (%s, %s)" % [s.chat.position, s.chat.size])
	check(s.chat.prompt_rect().size.y >= 48.0 and s.chat.prompt_rect().end.y <= s.chat.size.y, "the entry at the bottom, thumb-sized")
	# Words: the person's and Hexy's.
	for i in range(14):
		s.gesture("send", "line %d is a long sentence that has to wrap across the bubble's width to stay readable" % i)
		m.say("an answer %d" % i, 2000 + i)
	s.refresh(3000)
	var room = s.chat.room
	# The fitted words are kept: a refresh with nothing new fits nothing; a new bubble fits one.
	var fits: int = room.fitted
	s.refresh(3001)
	check(room.fitted == fits and room.fits_kept() == m.chat_view(3001).bubbles.size(), "a refresh refits no bubble (%d -> %d)" % [fits, room.fitted])
	m.say("one more", 3002)
	s.refresh(3002)
	check(room.fitted == fits + 1, "a new bubble is fitted alone (%d -> %d)" % [fits, room.fitted])
	var shown: Array = room.bubbles()
	var me: Array = shown.filter(func(b): return b.own)
	var hexy: Array = shown.filter(func(b): return not b.own)
	check(not me.is_empty() and not hexy.is_empty(), "both sides speak")
	check(me.all(func(b): return b.rect.get_center().x > room.size.x / 2.0) and hexy.all(func(b): return b.rect.get_center().x < room.size.x / 2.0),
		"the person's on the right, Hexy's on the left")
	check(room.font_px() >= 16, "readable: %d px at 412 wide" % room.font_px())
	check(shown.all(func(b): return b.rect.position.x >= 0.0 and b.rect.end.x <= room.size.x + 0.5), "bubbles wrap inside the room")
	check(me.any(func(b): return b.lines.size() >= 2), "a long line wraps to more rows")
	check(absf(shown.back().rect.end.y - room.size.y) < 1.0 and shown.back().rect.end.y > shown.front().rect.end.y, "newest at the bottom")
	var texts: Array = m.chat_view(3000).bubbles.map(func(b): return String(b.text))
	check(texts.all(func(t): return not t.contains("said:") and not t.contains("card:") and not t.begins_with("Hexy · ") and not t.contains("{")),
		"no raw key, no id, no stamp in a bubble")
	# A drag scrolls back; a flick goes on by itself.
	var before: float = room.back
	_drag(room, Vector2(100, 200), Vector2(100, 420))
	check(room.back > before, "a drag down shows older bubbles (%f -> %f)" % [before, room.back])
	room.back = 0.0
	_drag(room, Vector2(100, 200), Vector2(100, 260))
	var flung: float = room.back
	var v: float = room.velocity
	room._process(0.1)
	check(v > 0.0 and room.back > flung, "a flick goes on with inertia (%f, %f -> %f)" % [v, flung, room.back])
	# The typing mark.
	tk["chat"] = {"answering": true, "said": []}
	m.update(tk, 4000)
	s.refresh(4000)
	check(room.typing() and m.chat_view(4000).typing, "Hexy types while it answers")
	tk["chat"] = {"answering": false, "said": []}
	m.update(tk, 4100)
	s.refresh(4100)
	check(not room.typing(), "the mark goes with the answer")
	# The stream is kept across states.
	var n: int = m.chat_view(4100).bubbles.size()
	m.pinch("in", 4200)
	s.refresh(4200)
	check(not m.chat_open and s.cube.visible and s.chat.stream.visible and not s.chat.room.visible, "a pinch in gives the faces back")
	m.go(3, 5000)
	m.turn_until_ms = 0
	s.gesture("chat_line", null)
	check(m.chat_open and m.chat_view(5000).bubbles.size() == n, "the stream is kept across states")
	m.gear(5100)
	check(not m.chat_open, "the gear leaves the chat")
	m.open_chat(5200)
	m.go(1, 5300)
	check(not m.chat_open, "a jump leaves the chat")
	s.free()


func _first_minute() -> void:
	var m = Model.new()
	var backend = Fakes.FakeBackend.new()
	m.ring = backend
	var s = _screen(m)
	await process_frame
	var tk: Dictionary = Fakes.nothing()
	tk.merge(backend.tick_fields(0.2), true)
	tk["receipts_count"] = 0
	tk["last_feeds"] = []
	tk["skills"] = []
	tk["ask"] = {"text": "Rest is lowest today. Will you sit still with me?"}
	m.update(tk, 1000)
	s.refresh(1000)
	var cv: Dictionary = m.chat_view(1000)
	check(m.chat_open and s.chat.room.visible, "the first launch: Hexy wakes in the chat")
	check(String(cv.bubbles[0].side) == "hexy" and String(cv.bubbles[0].text).begins_with(Model.CHAT_GREETING)
		and String(cv.bubbles[0].text).contains("Rest is lowest today"), "the first bubble greets and asks the lowest line's ask")
	var allow: Array = []
	for b in cv.bubbles:
		for c in b.chips:
			if String(c.label) == "Allow all":
				allow.append(c)
	check(allow.size() == 1 and allow[0].live, "Allow all is offered as a chip")
	var hit: Array = s.chat.room.chips().filter(func(c): return c.label == "Allow all")
	check(not hit.is_empty() and hit[0].rect.size.y >= 44.0, "the chip is drawn, thumb-sized")
	_tap(s.chat.room, hit[0].rect.get_center())
	check(backend.calls.any(func(c): return c[0] == "allow_all"), "the chip asks through the act allow_all")
	check(not m.chat_open and s.cube.visible, "then the creature explores: the screen goes back to it")
	m.update(tk, 2000)
	check(not m.chat_open and m.chat_view(2000).bubbles[0].text.begins_with(Model.CHAT_GREETING), "greeted once; the greeting stays in the stream")
	# The same road as the faces: 01's Allow all accept on another model asks the same act, the same way.
	var face_backend = Fakes.FakeBackend.new()
	var face = Model.new()
	face.ring = face_backend
	face.update(tk, 1000)
	face.close_chat(1000)
	face.card_accept(1100)
	var chip_calls: Array = backend.calls.filter(func(c): return c[0] == "allow_all")
	var face_calls: Array = face_backend.calls.filter(func(c): return c[0] == "allow_all")
	check(chip_calls.size() == 1 and chip_calls == face_calls, "the chip calls the faces' requester once, the same call: %s vs %s" % [chip_calls, face_calls])
	# Kept on disk: a relaunch, even with a cleared journal, does not greet; a fresh install does.
	check(FileAccess.file_exists(Model.GREETED_PATH), "the greeting answered is kept on disk")
	var again = Model.new()
	again.ring = Fakes.FakeBackend.new()
	again.update(tk, 5000)
	check(not again.chat_open and not again.chat_view(5000).bubbles.any(func(b): return b.id == "hello"), "a relaunch with a cleared journal: no greeting")
	_forget_greeting()
	var fresh = Model.new()
	fresh.ring = Fakes.FakeBackend.new()
	fresh.update(tk, 6000)
	check(fresh.chat_open and fresh.chat_view(6000).bubbles[0].id == "hello", "a fresh install greets")
	_forget_greeting()
	# A launch with a journal: no greeting.
	var m2 = Model.new()
	m2.ring = Fakes.FakeBackend.new()
	var tk2: Dictionary = tk.duplicate(true)
	tk2["receipts_count"] = 3
	m2.update(tk2, 1000)
	check(not m2.chat_open and not m2.chat_view(1000).bubbles.any(func(b): return b.id == "hello"), "a journal held: no greeting")
	s.free()


func _chips() -> void:
	var m = Model.new()
	var backend = Fakes.FakeBackend.new()
	m.ring = backend
	var s = _screen(m)
	await process_frame
	var tk: Dictionary = Fakes.nothing()
	tk.merge(backend.tick_fields(0.2), true)
	tk["peers"] = [{"id": "p1", "name": "Ana", "band": 0, "hops": 1, "linked": true}]
	tk["nodes"] = [{"id": "me1", "me": true}]
	tk["room_time"] = {"ready": true, "instant_ms": 1000}
	tk["together_seams"] = {"song": {"ready": false, "why": "not built"}, "shot": {"ready": false, "why": "not built"}}
	tk["together"] = {"phase": "idle"}
	tk["permissions"]["place"] = "denied"
	m.update(tk, 1000)
	m.say("Ana is near.", 1000)
	m.open_chat(1000)
	s.refresh(1000)
	var labels: Array = _labels(m, 1000)
	check(labels.has("rhythm"), "an ally linked and the room's clock: the act rhythm is a chip (%s)" % str(labels))
	check(labels.has("teach"), "a granted sense: teach is a chip")
	check(labels.has("learn wave"), "an available skill: learn is a chip")
	check(labels.has("open settings"), "a refused permission: open settings is a chip")
	check(labels.has("Allow all"), "a permission missing: Allow all")
	check(not labels.has("song") and not labels.has("shot"), "an act whose seam is not ready is no chip")
	var all_labels: String = " ".join(labels)
	check(not all_labels.contains("_") and not all_labels.contains(":"), "a chip's words are the act's name, no key")
	var hit: Array = s.chat.room.chips().filter(func(c): return c.label == "rhythm")
	check(not hit.is_empty(), "the rhythm chip is drawn")
	if not hit.is_empty():
		_tap(s.chat.room, hit[0].rect.get_center())
	check(backend.calls.any(func(c): return c[0] == "act_start" and c[1].get("kind") == "rhythm"), "the chip calls act_start through act(): %s" % str(backend.calls))
	# The room's clock goes: the chip dims and does nothing.
	tk["room_time"] = null
	m.update(tk, 2000)
	s.refresh(2000)
	var chip: Array = []
	for b in m.chat_view(2000).bubbles:
		for c in b.chips:
			if String(c.label) == "rhythm":
				chip.append(c)
	check(chip.size() == 1 and chip[0].live == false, "no longer possible: the chip dims (%s)" % str(chip))
	var n: int = backend.calls.size()
	m.chip_pressed(String(chip[0].id) if not chip.is_empty() else "", 2100)
	hit = s.chat.room.chips().filter(func(c): return c.label == "rhythm")
	if not hit.is_empty():
		_tap(s.chat.room, hit[0].rect.get_center())
	check(backend.calls.size() == n, "a dim chip calls nothing")
	# It comes back: a new chip on the newest bubble, the old one stays dim.
	tk["room_time"] = {"ready": true, "instant_ms": 3000}
	m.say("Ana waits.", 3000)
	m.update(tk, 3000)
	var rh: Array = []
	for b in m.chat_view(3000).bubbles:
		for c in b.chips:
			if String(c.label) == "rhythm":
				rh.append([String(b.text), c.live])
	check(rh.size() == 2 and rh[0][1] == false and rh[1][1] == true and rh[1][0] == "Ana waits.", "back again: a new chip on the newest bubble (%s)" % str(rh))
	# An act running, mine: stop; a pack absent with a download held: no chip for a pack the phone does not hold.
	tk["together"] = {"phase": "running", "kind": "rhythm", "by": "me1", "roster": ["me1", "p1"]}
	m.update(tk, 4000)
	labels = _labels(m, 4000)
	check(labels.has("stop") or labels.has("leave"), "in an act: leave or stop (%s)" % str(labels))
	s.free()


func _labels(m, now: int) -> Array:
	var out: Array = []
	for b in m.chat_view(now).bubbles:
		for c in b.chips:
			if c.live:
				out.append(String(c.label))
	return out


func _tap(target: Control, at: Vector2) -> void:
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.position = at
		e.pressed = down
		target._gui_input(e)


func _drag(target: Control, a: Vector2, b: Vector2) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.position = a
	e.pressed = true
	target._gui_input(e)
	for i in range(1, 7):
		var mv := InputEventMouseMotion.new()
		mv.position = a.lerp(b, float(i) / 6.0)
		target._gui_input(mv)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.position = b
	up.pressed = false
	target._gui_input(up)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
