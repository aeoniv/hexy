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
##   - (bd1, B17, B18) the birth asked once: as the first launch's one thing,
##     or on a tap of a dial that holds it while absent; date, hour, place one
##     at a time in the chat's entry, a wrong entry asked again in one line,
##     "later" skips; "here" takes the one clock's zone, a named place asks its
##     offset; birth_set called once; the figure reaches the tick and the two
##     dials that hold it (and 07's) leave absent; 05's match no longer refused
##     for want of a birth figure.

const Model = preload("res://scripts/integration/screen_model.gd")
const DialReadings = preload("res://scripts/logic/dials/readings.gd")
const Screen = preload("res://ui/screen.gd")
const HitTable = preload("res://ui/hit_table.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const TickTime = preload("res://scripts/integration/tick_time.gd")
const BirthAsk = preload("res://scripts/integration/birth_ask.gd")
const Connect = preload("res://scripts/integration/model/connect.gd")
const BIRTH_FILE: String = "user://test_bd1_birth.json"
const HISTORY_FILE: String = "user://test_bd1_history.json"


## (bd1) A backend whose birth_set is the real tick_time's, on a fake clock:
## the figure it keeps reaches the tick as the ring's does.
class BirthBackend:
	extends RefCounted
	var calls: Array = []
	var refuse: String = ""
	var tt: RefCounted

	func _init(clock: Clock) -> void:
		tt = TickTime.new(clock, null, BIRTH_FILE)

	func act(id: String, args: Dictionary) -> Dictionary:
		calls.append([id, args])
		if id == "birth_set":
			if refuse != "":
				return {"ok": false, "reason": refuse}
			return tt.birth_set(args)
		return {"ok": true, "reason": "ok: " + id}

	func tick_keys() -> Dictionary:
		return tt.tick(null, 12)

var failed: bool = false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	Model.GREETED_PATH = "user://test_chat_greeted.json"
	_forget_greeting()
	await _open_and_back()
	await _ui1_collapsed()
	_ui1_plain()
	await _first_minute()
	await _chips()
	_forget_greeting()
	await _birth_first_launch()
	_forget_greeting()
	_birth_from_dial()
	_forget_greeting()
	_forget_birth()
	_forget_greeting()
	_together_bubbles()
	await _heard_floating()
	_keyboard_phones()
	await _drawn_once()
	await _idle_model_draws()
	await _real_chat_draws()
	_bg2_rest()
	_hm1_floating()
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
	m.set_meta("connect_birth_asked", true)  # (gd6) the birth ask on opening has its own tests (below, test_connect_compat)
	var backend = Fakes.FakeBackend.new()
	m.ring = backend
	var s = _screen(m)
	await process_frame
	var tk: Dictionary = Fakes.nothing()
	m.update(tk, 1000)
	s.refresh(1000)
	check(not m.chat_open and s.cube.visible and s.chat.room.visible and s.chat.room.collapsed, "a launch with a journal: the faces, the chat collapsed under them")
	s.gesture("chat_line", null)
	check(m.chat_open and s.chat.room.visible and not s.chat.room.collapsed, "a tap on the chat's grip opens the chat")
	check(s.cube.visible, "(hm1) the history rises over the field: the rings and the creature stay under it")
	# The screen's draw list in the chat: the three dials and the chat, no scene (rings, creature), no panel.
	var drawn: Array = s.get_children().filter(func(c): return c.visible).map(func(c): return String(c.name))
	check(drawn.has("Dials") and drawn.has("Chat") and drawn.has("Scene") and not drawn.has("Out"), "(hm1) the screen draws the dials, the field and the chat over it: %s" % str(drawn))
	check(s.dials.size.y > 0.0 and s.dials.position.y == 0.0 and (s.dials.call("centre", 0) as Vector2).y < s.chat.position.y
		and (s.dials.call("centre", 2) as Vector2).y < s.chat.position.y, "the three dials stand above the chat")
	check(is_equal_approx(s.chat.position.y, s.dials.size.y) and is_equal_approx(s.chat.position.y + s.chat.size.y, s.size.y),
		"the chat fills the screen under the dials (%s, %s)" % [s.chat.position, s.chat.size])
	check(s.chat.prompt_touch().size.y >= 48.0 and s.chat.prompt_rect().end.y <= s.chat.size.y, "the text field at the bottom, its touch 48 dp")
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
	check(room.font_px() >= 14, "(hm1) readable: %d px (14 sp) at 412 wide" % room.font_px())
	check(shown.all(func(b): return b.rect.position.x >= 0.0 and b.rect.end.x <= room.size.x + 0.5), "bubbles wrap inside the room")
	check(me.any(func(b): return b.lines.size() >= 2), "a long line wraps to more rows")
	check(absf(shown.back().rect.end.y - room.size.y) < 1.0 and shown.back().rect.end.y > shown.front().rect.end.y, "newest at the bottom")
	var texts: Array = m.chat_view(3000).bubbles.map(func(b): return String(b.text))
	check(texts.all(func(t): return not t.contains("said:") and not t.contains("card:") and not t.begins_with("Hexy · ") and not t.contains("{")),
		"no raw key, no id, no stamp in a bubble")
	# A drag scrolls back; a flick goes on by itself.
	room.size = Vector2(room.size.x, 160.0)  # more lines than the room holds
	room.show_view(room.view, room.u)
	var before: float = room.back
	_drag(room, Vector2(100, 20), Vector2(100, 100))
	check(room.back > before, "a drag down shows older bubbles (%f -> %f)" % [before, room.back])
	room.back = 0.0
	_drag(room, Vector2(100, 20), Vector2(100, 60))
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
	# (gd1) the stream, not a face's guide line (03 / 04 add theirs as the last bubble)
	var stream: Callable = func(t: int) -> int: return m.chat_view(t).bubbles.filter(func(b): return not String(b.id).begins_with("guide:")).size()
	var n: int = stream.call(4100)
	m.pinch("in", 4200)
	s.refresh(4200)
	check(not m.chat_open and s.cube.visible and s.chat.room.visible and s.chat.room.collapsed, "a pinch in gives the faces back, the chat collapsed")
	m.go(3, 5000)
	m.turn_until_ms = 0
	s.gesture("chat_line", null)
	check(m.chat_open and stream.call(5000) == n, "the stream is kept across states")
	m.gear(5100)
	check(not m.chat_open, "the gear leaves the chat")
	m.open_chat(5200)
	m.go(1, 5300)
	check(not m.chat_open, "a jump leaves the chat")
	s.free()


## (ui1) The chat is the chat, always: collapsed under the rings with the newest
## bubbles; the grip and a swipe up expand it; the entry has no placeholder,
## its send handle lights with text, and a typed line still goes to send().
func _ui1_collapsed() -> void:
	var m = Model.new()
	m.set_meta("connect_birth_asked", true)  # (gd6) the birth ask on opening has its own tests (below, test_connect_compat)
	var backend = Fakes.FakeBackend.new()
	m.ring = backend
	var s = _screen(m, Vector2(412, 915))
	await process_frame
	var tk: Dictionary = Fakes.nothing()
	m.update(tk, 1000)
	for i in range(6):
		m.say("line %d" % i, 1000 + i)
	s.refresh(1100)
	var room = s.chat.room
	check(not m.chat_open and room.collapsed and s.cube.visible, "collapsed by default, under the rings")
	check(s.chat.get_children().map(func(c): return String(c.name)) == ["Room", "Prompt", "Send"], "the band holds the room and the entry only: %s" % str(s.chat.get_children().map(func(c): return String(c.name))))
	var inside: Array = room.bubbles().filter(func(b): return b.rect.position.y >= -0.5 and b.rect.end.y <= room.size.y + 0.5)
	check(inside.size() >= 2, "collapsed: at least the last two bubbles show (%d)" % inside.size())
	check(s.chat.prompt.placeholder_text == "" and s.chat.prompt_touch().size.y >= 48.0, "the text field: no placeholder words, 48 dp touch")
	check(not s.chat.send_lit(), "the send handle dim with no text")
	s.chat.prompt.text = "hello there"
	s.chat.prompt.text_changed.emit("hello there")
	check(s.chat.send_lit(), "the send handle lights with text")
	s.chat.prompt.text_submitted.emit("hello there")
	check(backend.calls.any(func(c): return c[0] == "prompt" and c[1].get("text") == "hello there"), "a typed line reaches send() and its act")
	check(not m.chat_open, "(bg2) a typed line keeps the sheet at rest")
	check(s.chat.prompt.text == "" and not s.chat.send_lit(), "(qa1 b) the entry is empty after a send")
	s.chat.prompt.text = "later"
	s.chat.prompt.text_changed.emit("later")
	var enter := InputEventKey.new()
	enter.keycode = KEY_ENTER
	enter.pressed = true
	s.chat.prompt.gui_input.emit(enter)
	var prompts: Array = backend.calls.filter(func(c): return c[0] == "prompt").map(func(c): return String(c[1].get("text")))
	check(prompts == ["hello there", "later"], "(qa1 a, b) Enter sends, and each send carries only its own words (%s)" % str(prompts))
	check(s.chat.prompt.text == "", "(qa1 b) empty again after Enter")
	s.refresh(1200)
	var pc: Vector2 = s.chat.prompt_rect().get_center()
	_drag_band(s.chat, pc, pc + Vector2(0, -90.0))
	check(m.chat_open and not s.chat.room.collapsed, "(hm1) a drag up on the text field raises the history")
	pc = s.chat.prompt_rect().get_center()
	_drag_band(s.chat, pc, pc + Vector2(0, 90.0))
	check(not m.chat_open and s.chat.room.collapsed, "(hm1) a drag down on the text field lowers it")
	check(s.chat.get_children().all(func(c): return not String(c.name).to_lower().contains("grip")) and not FileAccess.get_file_as_string("res://ui/chat_band.gd").contains("grip_rect"),
		"(hm1) no handle, no sheet")
	m.close_chat(1300)
	s.refresh(1300)
	# (qa1 e) A dial: the first tap opens it and says its reading once; the second closes it, silent.
	var said_world: Callable = func() -> int: return m.chat_view(1400).bubbles.filter(func(b): return String(b.text).begins_with("World")).size()
	var nb: int = said_world.call()
	s.gesture("dial", 1)
	check(m.dial_shown_now(Clock.now_ms()) == 1 and said_world.call() == nb + 1, "(qa1 e) the first tap opens the dial and says one bubble")
	check(m.dial_shown_now(Clock.now_ms() + 30_000) == 1, "(qa1 e) the dial stays open")
	s.gesture("dial", 1)
	check(m.dial_shown_now(Clock.now_ms()) == -1 and said_world.call() == nb + 1, "(qa1 e) the second tap closes it, no second line")
	m.open_chat(1500)
	s.refresh(1500)
	_tap(s.chat.room, Vector2(s.chat.room.size.x - 4.0, 4.0))
	check(not m.chat_open and s.chat.room.collapsed, "(hm1) a tap off the lines lowers the history")
	check(not s.chat._has_point(Vector2(s.chat.size.x / 2.0, 4.0)) and not s.chat.room._has_point(Vector2(s.chat.room.size.x - 4.0, 4.0)),
		"(hm1) floating, a touch off the lines and the field passes to the field under it")
	m.close_chat(2000)
	s.refresh(2000)
	_drag(s.chat.room, Vector2(200, 120), Vector2(200, 20))
	check(not m.chat_open, "(bg2) a drag up in the room only scrolls: the sheet stays at rest")
	s.free()


## (ui1) The old debug lines: each a plain bubble or the log; no raw id.
func _ui1_plain() -> void:
	var m = Model.new()
	m.set_meta("connect_birth_asked", true)  # (gd6) the birth ask on opening has its own tests (below, test_connect_compat)
	m.ring = Fakes.FakeBackend.new()
	m.update(Fakes.nothing(), 1000)
	var cases: Array = [
		["no voice yet — download the pack", "I have no voice yet. Download the pack?"],
		["prompt: no reader for skills in this build", ""],
		["an exchange is already running", ""],
		["confirm one coin for this skill", "This skill costs one coin. Touch teach again to confirm."],
		["no birth figure of your own", "I need your birth day first."],
		["learn a skill on 04", "Teach me a skill first."],
		["hexy-41af", ""],
		["teach wave from hexy-41af: costs one coin", "teach wave from a Hexy near: costs one coin"],
		["not built: cast", ""],
	]
	for c in cases:
		var n: int = m.chat_view(1000).bubbles.size()
		m.say(String(c[0]), 1100)
		var bs: Array = m.chat_view(1100).bubbles
		if String(c[1]) == "":
			check(bs.size() == n and m.logged.has(String(c[0])), "'%s' goes to the log" % c[0])
		else:
			check(String(bs.back().text) == String(c[1]), "'%s' becomes '%s' (%s)" % [c[0], c[1], bs.back().text])
	var raw := RegEx.create_from_string("hexy-[0-9a-f]{3,}")
	check(m.chat_view(1200).bubbles.all(func(b): return raw.search(String(b.text)) == null), "no bubble carries a raw mesh name")


func _drag_band(band: Control, a: Vector2, b: Vector2) -> void:
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.position = a if down else b
		e.pressed = down
		band._gui_input(e)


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
	check(not m.chat_open and s.chat.room.collapsed and s.cube.visible, "(qa1 d) the first launch: Hexy wakes in the collapsed chat, the creature shows")
	var others: Array = []
	for b in cv.bubbles:
		for c in b.chips:
			if String(c.id).begins_with("act|"):
				others.append(String(c.label))
	check(others.is_empty(), "(qa1 d) while Hexy's question is open only its own chips show (%s)" % str(others))
	check(String(cv.bubbles[0].side) == "hexy" and String(cv.bubbles[0].text).begins_with(Model.CHAT_GREETING)
		and not String(cv.bubbles[0].text).contains("Rest is lowest today"), "the first bubble greets; the lowest line's words go to the log (build 740)")
	var allow: Array = []
	for b in cv.bubbles:
		for c in b.chips:
			if String(c.label) == "Allow all":
				allow.append(c)
	check(allow.size() == 1 and allow[0].live, "Allow all is offered as a chip")
	var hit: Array = s.chat.room.chips().filter(func(c): return c.label == "Allow all")
	check(not hit.is_empty() and is_equal_approx(hit[0].rect.size.y, 28.0) and hit[0].touch.size.y >= 48.0, "(hm1) the chip is a 28 dp pill, its touch 48 dp")
	_tap(s.chat.room, hit[0].rect.get_center())
	check(backend.calls.any(func(c): return c[0] == "allow_all"), "the chip asks through the act allow_all")
	check(not m.chat_open and s.cube.visible, "then the creature explores: the scene stays")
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
	check(fresh.chat_view(6000).bubbles[0].id == "hello", "a fresh install greets")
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
	m.set_meta("connect_birth_asked", true)  # (gd6) the birth ask on opening has its own tests (below, test_connect_compat)
	var backend = Fakes.FakeBackend.new()
	m.ring = backend
	# (gd6 connect) Connect offers only its links' chips; the acts, learn, teach and settings chips are offered off Connect
	m.go(6, 0)
	m.turn_until_ms = 0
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
	check(labels.has("learn"), "a granted sense: learn is a chip")
	check(labels.has("teach wave"), "an available skill: teach is a chip")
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
	# (gd6, build 724) the room's clock goes: the clock never dims a door, the chip stays
	# live and still calls act_start (the act starts best effort)
	tk["room_time"] = null
	m.update(tk, 2000)
	s.refresh(2000)
	var chip: Array = []
	for b in m.chat_view(2000).bubbles:
		for c in b.chips:
			if String(c.label) == "rhythm":
				chip.append(c)
	check(chip.size() == 1 and bool(chip[0].live), "no clock: the rhythm chip stays live (%s)" % str(chip))
	var n: int = backend.calls.size()
	if not chip.is_empty():
		m.chip_pressed(String(chip[0].id), 2100)
	check(backend.calls.size() == n + 1 and backend.calls[-1][0] == "act_start", "no clock: the chip still calls act_start")
	# An act running, mine: stop; a pack absent with a download held: no chip for a pack the phone does not hold.
	tk["together"] = {"phase": "running", "kind": "rhythm", "by": "me1", "roster": ["me1", "p1"]}
	m.update(tk, 4000)
	labels = _labels(m, 4000)
	check(labels.has("stop") or labels.has("leave"), "in an act: leave or stop (%s)" % str(labels))
	s.free()


func _forget_birth() -> void:
	for f in [BIRTH_FILE, HISTORY_FILE]:
		if FileAccess.file_exists(f):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(f))


func _birth_tick(b) -> Dictionary:
	var tk: Dictionary = Fakes.nothing()
	tk.merge(b.tick_keys(), true)
	return tk


func _last_hexy(m, now: int) -> String:
	var bs: Array = m.chat_view(now).bubbles.filter(func(x): return String(x.side) == "hexy" and String(x.text) != "")
	return String(bs.back().text) if not bs.is_empty() else ""


func _match_reason(m) -> String:
	for a in Connect.acts_of(m, {"id": "p1", "direct": true, "linked": true}):
		if String(a.act) == "match":
			return String(a.reason)
	return "(no match act)"


func _birth_first_launch() -> void:
	_forget_birth()
	TickTime.history_path = HISTORY_FILE
	var clock: Clock = Clock.fake(0, 1_790_000_000_000, -180)
	var was: Clock = Clock.the()
	Clock.use(clock)  # "here" is the one clock's zone
	var b := BirthBackend.new(clock)
	var m = Model.new()
	m.ring = b
	var s = _screen(m)
	await process_frame
	var tk: Dictionary = _birth_tick(b)
	tk["receipts_count"] = 0
	tk["last_feeds"] = []
	tk["skills"] = []
	check(tk.has("birth") and tk["birth"] == null, "birth: absent on a fresh phone (held key, null)")
	m.update(tk, 1000)
	s.refresh(1000)
	var cv: Dictionary = m.chat_view(1000)
	# (b205 A4, owner 2026-12-03) first contact is the mirror: the greeting asks a wave; the first
	# wave asks the birth
	check(String(cv.bubbles[0].text) == Model.FIRST_LINE and m.state == 2 and not m.birth_ask.active(),
		"the first launch opens on Live: I see you, wave")
	preload("res://tests/support/first_wave.gd").wave(m)
	cv = m.chat_view(1000)
	check(m.birth_ask.active() and _last_hexy(m, 1000) == BirthAsk.ASK_DATE,
		"then the first launch's one thing is the birth: the wave asks its date")
	# (b186) the answer chips ride the newest line that asks (Connect's opening may ask again)
	var asking: Array = cv.bubbles.filter(func(bb): return String(bb.side) == "hexy" and String(bb.text).contains("?"))
	check(not asking.is_empty() and (asking[-1].chips as Array).any(func(c): return String(c.label) == "later"), "a later chip on the asking bubble")
	check(_match_reason(m) == "Your birth is missing.", "05 before: the match names the missing local birth")
	# A wrong date: asked again in one line; nothing called.
	s.gesture("send", "yesterday")
	check(_last_hexy(m, 1100) == BirthAsk.AGAIN_DATE and not b.calls.any(func(c): return c[0] == "birth_set"), "a wrong date is asked again in one line")
	s.gesture("send", "2999-01-01")
	check(_last_hexy(m, 1110) == BirthAsk.AGAIN_DATE, "a future date is asked again")
	s.gesture("send", "1850-05-01")
	check(_last_hexy(m, 1120) == BirthAsk.AGAIN_DATE, "1850 is asked again")
	s.gesture("send", "what is the weather?")
	check(_last_hexy(m, 1130) == BirthAsk.AGAIN_DATE and m.birth_ask.step == "date" and not b.calls.any(func(c): return c[0] == "prompt"),
		"an unrelated text mid-ask: asked again, not sent to the model")
	s.gesture("send", "1990-04-21")
	check(_last_hexy(m, 1200) == BirthAsk.ASK_HOUR, "then the hour")
	s.gesture("send", "25:00")
	check(_last_hexy(m, 1300) == BirthAsk.AGAIN_HOUR, "a wrong hour is asked again")
	s.gesture("send", "07:30")
	check(_last_hexy(m, 1400) == BirthAsk.ASK_PLACE, "then the place")
	var mine: Array = m.chat_view(1400).bubbles.filter(func(x): return String(x.side) == "me").map(func(x): return String(x.text))
	check(mine == ["yesterday", "2999-01-01", "1850-05-01", "what is the weather?", "1990-04-21", "25:00", "07:30"], "each answer is the person's bubble (%s)" % str(mine))
	s.gesture("send", "here")
	check(_last_hexy(m, 1500) == BirthAsk.ASK_PLACE and not b.calls.any(func(c): return c[0] == "birth_set"),
		"here asks the city; today's offset is not the birth's offset")
	s.gesture("send", "-03:00")
	var sets: Array = b.calls.filter(func(c): return c[0] == "birth_set")
	check(sets.size() == 1 and sets[0][1] == {"by": "chat", "date": "1990-04-21", "hour": "07:30", "place": -180},
		"birth_set once with the explicitly typed offset (%s)" % str(sets))
	check(_last_hexy(m, 1500).begins_with("Kept on this phone: 1990-04-21, 07:30, UTC-03:00") and not m.birth_ask.active(),
		"kept, said back, the ask ends (%s)" % _last_hexy(m, 1500))
	# The figure reaches the tick; the two dials that hold it leave absent.
	tk = _birth_tick(b)
	m.update(tk, 2000)
	check(tk["birth"] is Dictionary and tk["dial_figures"]["me"] != null, "the figure reaches the tick")
	# (ix1) Since dl1 (merged with rk1) 01's three dials are living readings of
	# the tick (steps, lux, battery...), not the birth figure: the birth does not
	# light them. Only 07's dials hold the figure distances (checked below).
	var dv: Array = m.dials_view()
	var rd0: Array = DialReadings.of_tick(tk)
	check(dv[0].absent == rd0[0].all(func(x): return x["value"] == null) and dv[1].absent == rd0[1].all(func(x): return x["value"] == null),
		"01's human and world dials read the tick's readings, the birth not among them")
	m.close_chat(2000)
	m.go(7, 2100)
	m.turn_until_ms = 0
	var rd: Array = m.dials_view()
	check(m.state == 7 and not rd[0].absent and not rd[1].absent, "07's reflect dials too")
	# B18: 05's match is no longer refused for want of a birth figure.
	check(_match_reason(m) == "", "05 after: the saved birth clears the match reason (%s)" % _match_reason(m))
	# Asked once: a relaunch with the birth kept does not ask.
	var again = Model.new()
	var b3 := BirthBackend.new(clock)
	again.ring = b3
	var tk2: Dictionary = _birth_tick(b3)
	again.update(tk2, 3000)
	again.tap_dial(0, 3100)
	check(tk2["birth"] is Dictionary and not again.birth_ask.active(), "kept on the phone: a relaunch and a dial tap ask nothing")
	Clock.use(was)
	s.free()


func _birth_from_dial() -> void:
	_forget_birth()
	var clock: Clock = Clock.fake(0, 1_790_000_000_000, 60)
	var b := BirthBackend.new(clock)
	var m = Model.new()
	m.ring = b
	m.settings["teaching"] = ["dial"]
	var tk: Dictionary = _birth_tick(b)
	tk["receipts_count"] = 4
	m.update(tk, 1000)
	# (gd6 fix 07c8308, owner: "Hexy asks in the chat") opening on Connect with the birth missing asks once
	check(not m.chat_open and m.birth_ask.active() and not m.chat_view(1000).bubbles.any(func(b): return b.id == "hello"),
		"a journal held: no greeting; Connect's opening asks the birth once")
	m.send("later", 1050)
	check(not m.birth_ask.active(), "later lets the opening's ask go")
	m.tap_dial(2, 1100)
	check(not m.birth_ask.active(), "Hexy's dial holds no birth: nothing asked")
	m.tap_dial(0, 1150)
	m.tap_dial(1, 1160)
	check(not m.birth_ask.active() and not m.chat_open, "(ix2) 01's dials read the live tick and hold no birth figure: a tap, birth absent, asks nothing")
	m.turn_until_ms = 0
	m.go(7, 1170)
	m.turn_until_ms = 0
	m.tap_dial(0, 1200)
	check(m.birth_ask.active() and _last_hexy(m, 1200).begins_with(BirthAsk.ASK_DATE), "a tap on 07's human dial, birth absent: Hexy asks the date in the chat")
	# (ix1) The dial's own line is dl1's now: its subject and its reading, or why it is absent.
	check(not String(m.chat_line(1200).text).contains("absent"), "(cl2) 07's dial line says nothing absent (%s)" % String(m.chat_line(1200).text))
	m.send("later", 1300)
	check(not m.birth_ask.active() and _last_hexy(m, 1300) == BirthAsk.LATER and not b.calls.any(func(c): return c[0] == "birth_set"), "later skips")
	m.tap_dial(1, 1400)
	check(m.birth_ask.active(), "the world dial asks again")
	m.chip_pressed(Model.BIRTH_LATER_CHIP, 1450)
	check(not m.birth_ask.active(), "the later chip skips too")
	m.tap_dial(1, 1500)
	m.send("21/04/1990", 1600)
	m.send("7:30", 1700)
	m.send("Lisbon", 1800)
	check(_last_hexy(m, 1800) == BirthAsk.ASK_MATCH % "Lisbon, Portugal" and not b.calls.any(func(c): return c[0] == "birth_set"),
		"(bc1) a named city: Hexy offers the best match from the offline index (%s)" % _last_hexy(m, 1800))
	m.send("tell me a story", 1850)
	check(_last_hexy(m, 1850) == BirthAsk.NOT_FOUND, "an unrelated text at the city: asked again")
	m.send("12345", 1900)
	check(_last_hexy(m, 1900) == BirthAsk.AGAIN_PLACE, "a text that is no place is asked again")
	m.send("later", 1950)
	check(not m.birth_ask.active() and not b.calls.any(func(c): return c[0] == "birth_set"), "later still escapes mid-ask")
	m.tap_dial(1, 1960)
	m.send("21/04/1990", 1970)
	m.send("7:30", 1980)
	m.send("Lisbon", 1990)
	m.send("+01:00", 2000)
	var sets: Array = b.calls.filter(func(c): return c[0] == "birth_set")
	check(sets.size() == 1 and sets[0][1] == {"by": "chat", "date": "1990-04-21", "hour": "07:30", "place": 60}, "birth_set once with the offset typed (%s)" % str(sets))
	# A refused whole asks from the date again, with the act's reason.
	_forget_birth()
	var b2 := BirthBackend.new(clock)
	b2.refuse = "the birth could not be kept on the phone: unsaved"
	var m2 = Model.new()
	m2.ring = b2
	m2.update(_birth_tick(b2), 1000)
	m2.turn_until_ms = 0
	m2.go(7, 1050)
	m2.turn_until_ms = 0
	m2.tap_dial(0, 1100)
	m2.send("1990-04-21", 1200)
	m2.send("09:00", 1300)
	m2.send("+00:00", 1400)
	var r: Array = b2.calls.filter(func(c): return c[0] == "birth_set")
	check(r.size() == 1 and _last_hexy(m2, 1400).begins_with(b2.refuse) and _last_hexy(m2, 1400).ends_with(BirthAsk.ASK_DATE) and m2.birth_ask.step == "date",
		"refused by birth_set: its reason, then the date again (%s)" % _last_hexy(m2, 1400))


func _labels(m, now: int) -> Array:
	var out: Array = []
	for b in m.chat_view(now).bubbles:
		for c in b.chips:
			if c.live:
				out.append(String(c.label))
	return out


## (hm1) The floating lines: the last three, plain rounded, a line fading
## 20 s after the next arrives unless it holds a live chip; the other
## person's line in its own colour with the sender under it.
func _hm1_floating() -> void:
	var Room: GDScript = load("res://ui/chat/chat_room.gd")
	var room: Control = Room.new()
	room.size = Vector2(412, 400)
	room.now_override = 0
	var bs: Array = []
	for i in range(5):
		bs.append({"id": "said:%d" % i, "side": "me" if i == 1 else "hexy", "text": "line %d" % i, "sub": [], "chips": []})
	bs[0]["chips"] = [{"id": "drop|x|go", "label": "go", "live": true}]
	bs[3]["them"] = true
	bs[3]["sub"] = ["a Hexy near"]
	room.show_view({"open": false, "typing": false, "bubbles": bs}, 1.0)
	var shown: Array = room.bubbles()
	check(shown.size() == 3 and shown.map(func(b): return b.id) == ["said:2", "said:3", "said:4"], "(hm1) floating: the last three lines (%s)" % str(shown.map(func(b): return b.id)))
	check(shown[1].them and shown[1].rect.get_center().x < 206.0 and String(room._rows[1].subs[0]) == "a Hexy near" and room._rows[1].colour == Room.THEM,
		"(hm1) the other person's line: left, its own colour, the sender under it")
	check(room.font_px() == 14 and Room.RADIUS == 10.0 and Room.FILL_A <= 0.12 and Room.OUTLINE == 0.5, "(hm1) plain rounded lines: radius 10, 12% fill, 0.5 outline, 14 sp")
	room.now_override = 19_000
	room.show_view({"open": false, "typing": false, "bubbles": bs}, 1.0)
	check(room.bubbles().size() == 3, "(hm1) at 19 s every line still shows")
	room.now_override = 20_500
	room.show_view({"open": false, "typing": false, "bubbles": bs}, 1.0)
	var ids: Array = room.bubbles().map(func(b): return b.id)
	check(ids == ["said:0", "said:4"], "(hm1) 20 s after the next arrived a line is gone; the line with an un-acted chip stays (%s)" % str(ids))
	check(room.chips().size() == 1 and is_equal_approx(room.chips()[0].rect.size.y, 28.0), "(hm1) its chip a 28 dp pill under it")
	room.show_view({"open": true, "typing": false, "bubbles": bs}, 1.0)
	room.collapsed = false
	room.show_view({"open": true, "typing": false, "bubbles": bs}, 1.0)
	check(room.bubbles().size() == 5, "(hm1) the history shows every line")
	var src: String = FileAccess.get_file_as_string("res://ui/chat/chat_room.gd") + FileAccess.get_file_as_string("res://ui/chat_band.gd")
	check(not src.contains("HexHandle") and not src.contains("static func band("), "(hm1) no hexagon bubble, chip or field left")
	room.free()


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


## (mc1) The chat together, both sides drawn by the model: Hexy's ask with its
## one chip; the other person's line on the left under its name, never an id;
## the person's own line on the right and sent through together_chat, the model
## not asked; while it runs, only leave among the chips.
func _together_bubbles() -> void:
	var m = Model.new()
	m.set_meta("connect_birth_asked", true)  # (gd6) the birth ask on opening has its own tests (below, test_connect_compat)
	var backend = Fakes.FakeBackend.new()
	m.ring = backend
	var tk: Dictionary = Fakes.nothing()
	tk.merge(backend.tick_fields(0.2), true)
	tk["together_chat"] = {"peer": "a Hexy near", "since_ms": null, "asking": true, "bearing": 22.5,
		"lines": [{"n": 1, "side": "hexy", "text": "A Hexy near. Together?"}]}
	m.update(tk, 1000)
	var v: Dictionary = m.chat_view(1000)
	var ask: Array = v.bubbles.filter(func(b): return b.side == "hexy" and b.text == "A Hexy near. Together?")
	check(ask.size() == 1, "the meeting: one bubble by Hexy")
	check(ask.size() == 1 and ask[0].chips.any(func(c): return c.id == "act|together_chat" and c.live), "with the together chip")
	m.chip_pressed("act|together_chat", 1100)
	check(backend.calls.any(func(c): return c[0] == "together_chat" and c[1].is_empty()), "the chip calls together_chat")
	var tk2: Dictionary = tk.duplicate(true)
	tk2["together_chat"] = {"peer": "a Hexy near", "since_ms": 1100, "asking": false, "bearing": 22.5,
		"lines": [{"n": 1, "side": "hexy", "text": "A Hexy near. Together?"}, {"n": 2, "side": "hexy", "text": "Our chat together is open."},
			{"n": 3, "side": "them", "text": "hi there", "who": "a Hexy near"}]}
	m.update(tk2, 1200)
	v = m.chat_view(1200)
	var them: Array = v.bubbles.filter(func(b): return b.text == "hi there")
	check(them.size() == 1 and them[0].side == "hexy" and them[0].sub == ["a Hexy near"], "the other's line on the left, its sender by name")
	check(not str(v).contains("hexy-"), "no raw id in any bubble")
	var asks_before: int = backend.calls.filter(func(c): return c[0] == "prompt").size()
	m.send("hello you", 1300)
	check(backend.calls.any(func(c): return c[0] == "together_chat" and c[1].get("text") == "hello you"), "a typed line goes to the other phone")
	check(backend.calls.filter(func(c): return c[0] == "prompt").size() == asks_before, "Hexy's model is not asked")
	# A pending local birth question keeps its answers even if peer chat reopens.
	m.birth_ask.start()
	m.send("1990-01-01", 1350)
	check(not backend.calls.any(func(c): return c[0] == "together_chat" and c[1].get("text") == "1990-01-01")
		and not backend.calls.any(func(c): return c[0] == "birth_set") and m.birth_ask.step == "hour", "the pending birth ask owns the submitted line")
	v = m.chat_view(1300)
	check(v.bubbles.any(func(b): return b.side == "me" and b.text == "hello you"), "my line on the right")
	var keys: Array = m.chips_now().map(func(c): return String(c.act))
	check(keys.has("chat_leave") and keys.all(func(k): return k in ["chat_leave", "act_start", "act_join"]), "while it runs: leave and the acts both can do (%s)" % str(keys))
	var tk3: Dictionary = tk.duplicate(true)
	tk3["together_chat"] = {"peer": null, "since_ms": null, "asking": false, "bearing": null, "lines": []}
	m.update(tk3, 1400)
	check(not m.chips_now().any(func(c): return String(c.act) == "together_chat"), "the Hexy gone: the together chip dims")


## (f5) A received line reaches the floating drawer without a gesture.
func _heard_floating() -> void:
	var m = Model.new()
	m.set_meta("connect_birth_asked", true)  # (gd6) the birth ask on opening has its own tests (below, test_connect_compat)
	m.ring = Fakes.FakeBackend.new()
	var s = _screen(m)
	var drawn: Array[String] = []
	s.chat.room.bubble_drawn.connect(func(line: String): drawn.append(line))
	var tk: Dictionary = Fakes.nothing()
	tk["together_chat"] = {"peer": "River", "since_ms": 100, "asking": false, "lines": []}
	m.update(tk, 1000)
	s.refresh(1000)
	for face in range(1, 8):
		m.state = face
		s.refresh(1000)
		var words: String = "ping%d" % face
		tk.together_chat.lines.append({"n": face, "side": "them", "text": words, "who": "River"})
		m.update(tk, 1100 + face)
		await process_frame
		await process_frame
		var found: Array = s.chat.room.bubbles().filter(func(b): return " ".join(b.lines) == words)
		check(not m.chat_open and found.size() == 1 and not found[0].own and found[0].them
			and Rect2(Vector2.ZERO, s.chat.room.size).encloses(found[0].rect),
			"heard on face %d: signed left bubble inside the floating room without a tap" % face)
		var signed: Array = m.chat_view().bubbles.filter(func(b): return b.text == words)
		check(signed.size() == 1 and signed[0].sub == ["River"], "heard line keeps the sender's name")
		check(drawn.has("hexy drawn: bubble left " + words), "face %d: the drawer proves the heard bubble was visible" % face)
	m.state = 1
	s.refresh(1200)
	check(s.chat.room.bubbles().any(func(b): return " ".join(b.lines) == "ping7"), "a conversation heard on Reflect stays on Connect")
	m.receive_chat([{"n": 8, "side": "them", "text": "not now", "who": "River"}], 1300)
	await process_frame
	check(s.chat.room.bubbles().any(func(b): return " ".join(b.lines) == "not now"), "peer words bypass Hexy's silence filter and arrive between ticks")
	m.update(tk, 1400)
	check(m.chat_view().bubbles.filter(func(b): return b.text == "not now").size() == 1, "the next tick never repeats a received bubble")
	m.chat_open = true
	for i in range(12):
		m.say("older line %d" % i, 1500 + i)
	s.refresh(1600)
	s.chat.room.back = 200.0
	m.receive_chat([{"n": 9, "side": "them", "text": "pong1", "who": "River"}], 1700)
	await process_frame
	var newest: Array = s.chat.room.bubbles().filter(func(b): return " ".join(b.lines) == "pong1")
	check(s.chat.room.back == 0.0 and newest.size() == 1 and Rect2(Vector2.ZERO, s.chat.room.size).encloses(newest[0].rect),
		"a heard line is visible even with the history raised and scrolled back")
	s.chat.prompt.grab_focus()
	s.chat.prompt.text = "sent"
	s.chat._clear()
	check(s.chat.prompt.has_focus() and s.chat.prompt.text == "", "clearing a sent line keeps the IME's field focused")
	s.queue_free()


## (f5) Both phone shapes, with an overlay, a late height and a resized window.
func _keyboard_phones() -> void:
	for phone in [Vector2(1080, 2408), Vector2(1812, 2176)]:
		var s = Screen.new()
		var kb: float = phone.y * 0.45
		check(s.keyboard_inset(0, phone, phone, false) == 0.0, "keyboard closed: no inset")
		check(is_equal_approx(s.keyboard_inset(0, phone, phone, true), kb), "zero height while editing reserves space on %s" % phone)
		check(is_equal_approx(s.keyboard_inset(kb, phone, phone, true), kb), "late keyboard height on %s" % phone)
		check(is_equal_approx(s.keyboard_inset(kb, phone, phone / 2.0, true), kb / 2.0), "keyboard pixels follow canvas stretch")
		check(is_equal_approx(s.keyboard_inset(0, phone, phone, true, 1000), kb), "a transient zero keeps the bubble above the IME")
		check(s.keyboard_inset(0, phone, phone, true, 1700) == 0.0, "a settled zero after a measured height closes the inset")
		var smaller: Vector2 = Vector2(phone.x, phone.y - kb)
		check(is_zero_approx(s.keyboard_inset(kb, smaller, smaller, true)), "resized window does not subtract the keyboard twice")
		check(is_zero_approx(s.keyboard_inset(0, smaller, smaller, true)), "resized window works with zero reported height")
		check(s.keyboard_inset(0, phone, phone, false) == 0.0, "closing restores the bottom")
		for raised in [false, true]:
			var L: Dictionary = Screen.layout_rects(phone, Rect2(), 1.0, false, raised, kb)
			s.chat.position = L.chat.position
			s.chat.size = L.chat.size
			s.chat.layout(L.u)
			s.chat.show_view({}, {"open": raised, "bubbles": [
				{"id": "heard", "side": "hexy", "text": "ping1", "sub": ["River"], "them": true},
				{"id": "sent", "side": "me", "text": "pong1"}]})
			check(s.chat.position.y + s.chat.prompt_rect().end.y <= phone.y - kb,
				"%s raised=%s: field stays above a 45 percent keyboard" % [phone, raised])
			for b in s.chat.room.bubbles():
				check(Rect2(Vector2.ZERO, s.chat.room.size).encloses(b.rect)
					and s.chat.position.y + s.chat.room.position.y + b.rect.end.y <= phone.y - kb,
					"%s raised=%s: newest bubbles stay inside the room above the keyboard" % [phone, raised])
		s.free()


## (f5) Only the drawer emits the proof: not fitting, clipping or a repeat frame.
func _drawn_once() -> void:
	var room = (load("res://ui/chat/chat_room.gd") as GDScript).new()
	root.add_child(room)
	room.size = Vector2(400, 4)
	var printed: Array[String] = []
	room.bubble_drawn.connect(func(line: String): printed.append(line))
	var v: Dictionary = {"bubbles": [{"id": "proof-left", "side": "hexy", "text": "ping1", "sub": ["River"], "them": true}]}
	room.show_view(v, 1.0)
	await process_frame
	await process_frame
	check(printed.is_empty(), "a clipped bubble emits no drawn proof")
	room.size = Vector2(400, 300)
	room.show_view(v, 1.0)
	await process_frame
	await process_frame
	check(printed == ["hexy drawn: bubble left ping1"], "visible left bubble prints its drawn proof")
	room.show_view(v, 1.0)
	room.queue_redraw()
	await process_frame
	await process_frame
	check(printed.size() == 1, "redrawing the same bubble prints nothing again")
	v.bubbles.append({"id": "proof-right", "side": "me", "text": "pong1"})
	room.show_view(v, 1.0)
	await process_frame
	await process_frame
	check(printed == ["hexy drawn: bubble left ping1", "hexy drawn: bubble right pong1"], "visible sent bubble prints once on the right")
	room.queue_free()


## (f5) No gesture or caller refresh: a store change must draw in one frame.
func _idle_model_draws() -> void:
	var was: Clock = Clock.the()
	var clock: Clock = Clock.fake(100000)
	Clock.use(clock)
	var viewport := SubViewport.new()
	root.add_child(viewport)
	for phone in [Vector2(1080, 2408), Vector2(1812, 2176)]:
		viewport.size = Vector2i(phone)
		for face in range(1, 9):
			for raised in [false, true]:
				for keyboard in [false, true]:
					var m = Model.new()
					m.set_meta("connect_birth_asked", true)  # (gd6) the birth ask on opening has its own tests (below, test_connect_compat)
					m.ring = Fakes.FakeBackend.new()
					var tk: Dictionary = Fakes.nothing()
					tk["together_chat"] = {"peer": "River", "since_ms": 100, "asking": false, "lines": []}
					m.update(tk, Clock.now_ms())
					m.state = face
					m.chat_open = raised
					var s = Screen.new()
					viewport.add_child(s)
					s.set_anchors_preset(Control.PRESET_TOP_LEFT)
					s.size = phone
					s.bind(m)
					s.keyboard_override = phone.y * 0.45 if keyboard else 0.0
					s.refresh()
					var drawn: Array[String] = []
					s.chat.room.bubble_drawn.connect(func(line: String): drawn.append(line))
					await process_frame
					await process_frame
					var label: String = "%s face=%d raised=%s keyboard=%s" % [phone, face, raised, keyboard]
					var hit_hash: int = s._hit_hash
					for i in range(5):
						var words: String = "idle line %d" % i
						# lines arrive over time: the floating room keeps the newest to arrive whole
						clock.advance_ms(200)
						if i == 1:
							m.send(words, Clock.now_ms())
						elif i == 4:
							m.say(words, Clock.now_ms())
						else:
							m.receive_chat([{"n": i + 1, "side": "them", "text": words, "who": "River"}], Clock.now_ms())
						await process_frame
						var proof: String = "hexy drawn: bubble %s %s" % ["right" if i == 1 else "left", words]
						var found: Array = s.chat.room.bubbles().filter(func(b): return " ".join(b.lines) == words)
						check(drawn.count(proof) == 1 and found.size() == 1
							and Rect2(Vector2.ZERO, s.chat.room.size).encloses(found[0].rect),
							label + ": one frame draws " + proof)
						await process_frame
						check(drawn.count(proof) == 1, label + ": idle frame never repeats " + words)
					var current: PackedStringArray = HitTable.lines_of(HitTable.collect(s, s._face_name()), s.size)
					# (gd1) on 03 / 04 the newer lines cover the guide line and its chips: the table is republished
					check((raised or keyboard or face == 3 or face == 4 or s._hit_hash == hit_hash) and s._hit_hash == hash("\n".join(current)),
						label + ": chat draws with an unchanged table or republishes handles it now covers")
					clock.advance_ms(200)
					m.receive_chat([{"n": 6, "side": "them", "text": "first together", "who": "River"}], Clock.now_ms())
					m.receive_chat([{"n": 7, "side": "them", "text": "second together", "who": "River"}], Clock.now_ms())
					await process_frame
					# (gd1) on 03 / 04 the face's guide line holds the lowest of the floating slots
					# (build 162) the chat rests at its least height under the two halves: the older may clip on every face
					check(drawn.count("hexy drawn: bubble left second together") == 1,
						label + ": two arrivals before one frame draw the newest (the older may clip)")
					s.free()
	viewport.free()
	Clock.use(was)


## (f5) The shipping listener and send action, after the boot offers have aged.
## Check the drawer's proof, not just a model list or a fitted rectangle.
func _real_chat_draws() -> void:
	for phone in [Vector2(1080, 2408), Vector2(1812, 2176)]:
		await _real_chat_phone(phone)


func _real_chat_phone(phone: Vector2) -> void:
	var Isolate = load("res://tests/integration/support/isolate.gd")
	var paths: Array = Isolate.paths("f5_real_chat")
	var was: Clock = Clock.the()
	var clock: Clock = Clock.fake(100000)
	Clock.use(clock)
	var app = load("res://scripts/integration/hexy_view.gd").new()
	var receipt: String = "user://test_f5_real_chat.json"
	paths.append(receipt)
	app.ring = load("res://scripts/integration/ring.gd").new(receipt, clock)
	var mesh = load("res://tests/integration/test_chat_always.gd").ChatOnlyMesh.new()
	app.ring.mesh = mesh
	app._build_model()
	var m = app.model
	m.set_meta("connect_birth_asked", true)  # (gd6) the birth ask on opening has its own tests (test_connect_compat)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(phone)
	root.add_child(viewport)
	var s = Screen.new()
	viewport.add_child(s)
	s.set_anchors_preset(Control.PRESET_TOP_LEFT)
	s.size = phone
	s.bind(m)
	m.defer_save = false
	var drawn: Array[String] = []
	s.chat.room.bubble_drawn.connect(func(line: String): drawn.append(line))
	app.ring.actions._start_mesh()
	var tk: Dictionary = Fakes.nothing()
	tk["receipts_count"] = 2
	tk["time_ms"] = Clock.now_ms()
	m.update(tk, Clock.now_ms())
	s.refresh()
	await process_frame
	await process_frame
	# (gd6 connect, owner: "move the things that does not fit here") Connect offers only a link's chips:
	# the boot's offers exist and wait for their faces
	check(not (m.get("_offers") as Array).is_empty(), "boot offers exist before the first spoken line (they wait for their faces)")
	clock.advance_ms(34000)
	var peer: String = "abcdef0123456789abcdef0123456789"
	tk["peers"] = [{"id": peer, "name": "River", "linked": true, "direct": true, "hops": 1, "near_s": 10.0}]
	tk["together_chat"] = app.ring.actions.together_chat_tick(tk, Clock.now_ms())
	m.update(tk, Clock.now_ms())
	m.say("River: you are Field, they are Field", Clock.now_ms())
	await process_frame
	clock.advance_ms(13000)
	mesh.chat_heard.emit(peer, {"text": "ping1"})
	await process_frame
	check(drawn.has("hexy drawn: bubble left ping1"), "real mesh listener draws ping1 on the next frame")
	var heard: Array = s.chat.room._rows.filter(func(row): return row.get("text") == "ping1")
	check(heard.size() == 1 and Array(heard[0].subs) == ["River"], "the real heard bubble draws the other Hexy's name")
	s.chat.prompt.grab_focus()
	s.chat.prompt.insert_text_at_caret("pong1")
	s.chat.prompt.text_changed.emit(s.chat.prompt.text)
	s.chat.prompt.caret_column = 2
	s.chat.prompt.select(1, 3)
	var prompt: LineEdit = s.chat.prompt
	mesh.chat_heard.emit(peer, {"text": "Are you there?"})
	m.say("I am still here.", Clock.now_ms())
	await process_frame
	check(drawn.count("hexy drawn: bubble left Are you there?") == 1
		and drawn.count("hexy drawn: bubble left I am still here.") == 1,
		"a peer line and Hexy's line both draw on the next frame while a draft is held")
	for raised in [false, true]:
		m.chat_open = raised
		for keyboard in [0.0, phone.y * 0.45, 0.0]:
			s.keyboard_override = keyboard
			s.refresh()
			m.say("I am still here.", Clock.now_ms())
			await process_frame
			check(s.chat.prompt == prompt and prompt.text == "pong1" and prompt.caret_column == 2
				and prompt.has_focus() and prompt.get_selection_from_column() == 1 and prompt.get_selection_to_column() == 3,
				"redraw, history and keyboard layout preserve the field, text, caret, selection and focus")
	m.chat_open = false
	s.refresh()
	s.chat.send_button.pressed.emit()
	await process_frame
	check(mesh.sent.any(func(row): return row[1].get("text") == "pong1")
		and drawn.has("hexy drawn: bubble right pong1"), "real send action draws pong1 on the next frame %s %s" % [str(mesh.sent.map(func(r): return r[1])), str(drawn.slice(-4))])
	check(m.chat_view().bubbles.filter(func(b): return b.text == "pong1").size() == 1,
		"the send action and its change signal keep one own bubble")
	var words: Array = m.chat_view().bubbles.map(func(b): return b.text)
	check(words.find("ping1") < words.find("Are you there?") and words.find("Are you there?") < words.find("I am still here.")
		and words.find("I am still here.") < words.find("pong1"), "heard, Hexy and sent lines keep their arrival order")
	tk["together_chat"] = app.ring.actions.together_chat_tick(tk, Clock.now_ms())
	m.update(tk, Clock.now_ms())
	await process_frame
	check(drawn.count("hexy drawn: bubble left ping1") == 1 and drawn.count("hexy drawn: bubble right pong1") == 1,
		"the next tick does not repeat the heard or sent draw proof")
	s.free()
	viewport.free()
	app.ring.close()
	app.free()
	Clock.use(was)
	Isolate.clean(paths)


## (bg2) The sheet at rest and the chat not a log (bg2-phone-bugs.md).
func _bg2_rest() -> void:
	for sz in [Vector2(720, 1605), Vector2(720, 1844)]:
		var L: Dictionary = Screen.layout_rects(sz, Rect2(0, 40, sz.x, sz.y - 80), 1.75, false, false, 0.0)
		check(not (L.ring as Dictionary).is_empty() and (L.scene as Rect2).size.y >= sz.x * 0.9, "%s: the disc's scene at rest (%s)" % [sz, L.scene])
	var m = Model.new()
	m.set_meta("connect_birth_asked", true)  # (gd6) the birth ask on opening has its own tests (below, test_connect_compat)
	m.update(Fakes.nothing(), 0)
	m.send("hello", 10)
	check(not bool(m.chat_open), "a typed line keeps the sheet at rest")
	var before: int = (m.chat_view(20).bubbles as Array).size()
	m.say("the same line", 30)
	m.say("the same line", 40)
	check((m.chat_view(50).bubbles as Array).size() == before + 1, "a line said twice in a row is one bubble")
	before = (m.chat_view(60).bubbles as Array).size()
	m.raise_card(70)
	m.tap_seat(0, 80)
	var texts: Array = (m.chat_view(90).bubbles as Array).map(func(b): return String(b.text))
	for t in texts:
		check(not String(t).begins_with("no card") and not String(t).begins_with("you · "), "no log line as a bubble (%s)" % t)
	check(not bool(m.chat_open), "new lines keep the sheet at rest")
	var room: Control = (load("res://ui/chat/chat_room.gd") as GDScript).new()
	root.add_child(room)
	room.size = Vector2(400, 300)
	room.collapsed = true
	var opened: Array = []
	room.on_gesture = func(kind: String, _a: Variant): opened.append(kind)
	room.show_view({"bubbles": [{"id": "a", "side": "hexy", "text": "hi", "sub": [], "chips": []}]}, 1.0)
	for e in _bg2_drag(Vector2(200, 250), Vector2(200, 100)):
		room._gui_input(e)
	check(not opened.has("chat_open"), "a drag up in the room never opens the chat")
	room.queue_free()


func _bg2_drag(a: Vector2, b: Vector2) -> Array:
	var out: Array = []
	var d := InputEventScreenTouch.new()
	d.pressed = true
	d.position = a
	out.append(d)
	for i in range(1, 6):
		var mv := InputEventScreenDrag.new()
		mv.position = a.lerp(b, float(i) / 5.0)
		mv.relative = (b - a) / 5.0
		out.append(mv)
	var up := InputEventScreenTouch.new()
	up.pressed = false
	up.position = b
	out.append(up)
	return out
