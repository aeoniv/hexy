extends SceneTree
## The match's birth offer leaves other chips and an unfinished birth alone.
## The two proof births use the real city lookup, birth clock and match rule.
const Model = preload("res://scripts/integration/screen_model.gd")
const Connect = preload("res://scripts/integration/model/connect.gd")
const TickTime = preload("res://scripts/integration/tick_time.gd")
const MatchRule = preload("res://scripts/logic/q6/match.gd")
const Scratch = preload("res://tests/support/scratch.gd")
const Screen = preload("res://ui/screen.gd")
const HitTable = preload("res://ui/hit_table.gd")
const EXPECTED_SUN: int = 3
const EXPECTED_LINES: int = 2
var failed: bool = false


## Android's first keyboard height follows focus, before the IME reports it.
class PhoneScreen extends Screen:
	func keyboard_height() -> float:
		if keyboard_override >= 0.0:
			return keyboard_override
		return size.y * 0.45 if _editing() else 0.0


class Backend extends RefCounted:
	var tt: RefCounted
	var calls: Array = []
	func _init(path: String) -> void:
		tt = TickTime.new(null, null, path)
	func act(id: String, args: Dictionary) -> Dictionary:
		calls.append([id, args])
		if id == "birth_set":
			return tt.birth_set(args, offset)
		if id == "match_tap" and tt.birth_figure() == null:
			return {"ok": false, "reason": Connect.MatchWish.REASON_NO_FIGURE}
		return {"ok": true, "reason": "match challenge requested"}
	## Historical offsets checked with Python zoneinfo (IANA), including DST.
	func offset(tz: String, y: int, mo: int, d: int, h: int, mi: int) -> int:
		if [tz, y, mo, d, h, mi] == ["America/Sao_Paulo", 1990, 1, 1, 12, 0]:
			return -7200
		if [tz, y, mo, d, h, mi] == ["Europe/Lisbon", 1985, 6, 17, 8, 30]:
			return 3600
		return -2147483648


func _chips(m: Object, now: int) -> Array:
	var out: Array = []
	for b in m.chat_view(now).bubbles:
		out.append_array(b.chips.map(func(c): return c.id))
	return out


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var dir: String = Scratch.make("f4_match_births")
	if dir == "":
		quit(1)
		return
	var a = Backend.new(dir.path_join("a.json"))
	var b = Backend.new(dir.path_join("b.json"))
	# (gd6 flow, owner 2026-11-17) opening Connect with no birth: Hexy asks in the chat at once
	var o = Model.new()
	o.ring = a
	o.update({"birth": null, "peers": []}, 0)
	o.go(5, 0)
	o.update({"birth": null, "peers": []}, 1)
	check(o.birth_ask.active() and o.birth_ask.step == "date", "opening Connect without a birth: Hexy asks for it in the chat")
	o.update({"birth": null, "peers": []}, 2)
	check(o.birth_ask.step == "date", "asked once, not again on the next tick")
	# the match path below runs after that first ask was answered elsewhere
	var m = Model.new()
	m.set_meta("connect_birth_asked", true)
	m.ring = a
	var tk: Dictionary = {"birth": null, "X": 3, "cast_noise": true,
		"peers": [{"id": "peer", "name": "other", "direct": true, "linked": true}]}
	m.update(tk, 0)
	m.go(5, 0)
	m.turn_until_ms = 0
	m.face_tap({"do": "peer", "id": "peer"}, 1)
	m.face_tap({"do": "peer_act", "act": "match"}, 2)
	# (gd6 connect) the cast is Reflect's: still available, never offered on Connect's chat
	check(_chips(m, 2).has(Model.BIRTH_ASK_CHIP) and m.chips_now().any(func(c): return String(c.key) == "cast") and not _chips(m, 2).has("act|cast"),
		"ignoring ask birth leaves the cast chip available (offered off Connect)")
	m.update(tk, 60002)
	check(not _chips(m, 60002).has(Model.BIRTH_ASK_CHIP) and m.chips_now().any(func(c): return String(c.key) == "cast"), "expired birth offer leaves other chips available")
	m.offer_match_birth(60003)
	m.face_tap({"do": "peer_close"}, 60004)
	check(not _chips(m, 60004).has(Model.BIRTH_ASK_CHIP), "closing the person card clears its birth offer")
	m.face_tap({"do": "peer", "id": "peer"}, 60005)
	m.face_tap({"do": "peer_act", "act": "match"}, 60006)
	m.chip_pressed(Model.BIRTH_ASK_CHIP, 60007)
	check(a.calls.any(func(c): return c[0] == "chat_leave"), "birth ask leaves peer chat before taking private answers")
	m.birth_answer("1990-01-01", 60008)
	tk["match"] = {"peer": {"mine": false, "theirs": true, "missing": "mine"}}
	m.update(tk, 60009)
	check(m.birth_ask.step == "hour" and not m._match_birth_offer, "incoming wish preserves the entered date without another offer")
	tk.match.peer.theirs = false
	m.update(tk, 120010)
	tk.match.peer.theirs = true
	m.update(tk, 120011)
	check(m.birth_ask.step == "hour", "renewed wish after a minute still preserves the birth entry")
	m.birth_answer("12:00", 120012)
	m.birth_answer("Sao Paulo", 120013)
	check(m.birth_ask.offered().contains("Paulo"), "real city lookup offers Sao Paulo")
	m.chip_pressed(Model.BIRTH_YES_CHIP, 120014)
	check(not m.birth_ask.active() and a.tt.birth_figure() is Dictionary, "date and hour survive the renewed wish and the birth is kept")
	check(a.calls[-1] == ["match_tap", {"peer": "peer"}] and m._match_birth_peer == "", "keeping birth resumes the requested match once")
	check(m.chat_line(120014).text.contains(Connect.MATCH_ASKED), "successful resumed match uses plain words")
	var n = Model.new()
	n.set_meta("connect_birth_asked", true)
	n.ring = b
	n.update({"birth": null}, 0)
	n.offer_match_birth(1)
	n.chip_pressed(Model.BIRTH_ASK_CHIP, 2)
	n.birth_answer("1985-06-17", 3)
	n.birth_answer("08:30", 4)
	n.birth_answer("Lisbon", 5)
	check(n.birth_ask.offered().contains("Lisbon"), "real city lookup offers Lisbon")
	n.chip_pressed(Model.BIRTH_YES_CHIP, 6)
	check(b.tt.birth_figure() is Dictionary, "Fold proof birth is kept through the same ask")
	check(not b.calls.any(func(c): return c[0] == "match_tap"), "a birth ask alone never substitutes for the person's match tap")
	var result: Dictionary = MatchRule.compare(a.tt.birth_figure(), b.tt.birth_figure())
	var reverse: Dictionary = MatchRule.compare(b.tt.birth_figure(), a.tt.birth_figure())
	check(result.sun_figure_distance == reverse.sun_figure_distance and result.sun_line_distance == reverse.sun_line_distance, "both orders compute the same proof numbers")
	print("MATCH PROOF EXPECTED: sun=%d lines=%d" % [result.sun_figure_distance, result.sun_line_distance])
	check(result.sun_figure_distance == EXPECTED_SUN and result.sun_line_distance == EXPECTED_LINES,
		"real birth figures match expected sun and line distances")
	# (gd6, owner 2026-11-17 "app didn't ask user birth date") only a birth the person typed survives
	check(TickTime.new(null, null, dir.path_join("b.json")).birth_figure() is Dictionary, "a birth typed in the chat is kept across a restart")
	var stray: String = dir.path_join("stray.json")
	var f := FileAccess.open(stray, FileAccess.WRITE)
	f.store_string(JSON.stringify({"kind": "hexy.birth", "v": 1, "given": {"date": "1990-01-01", "time": "12:00", "utc_offset_minutes": 0}}))
	f.close()
	check(TickTime.new(null, null, stray).birth_figure() == null, "a birth file the chat did not write (older build, seeded) is dropped on load: Hexy asks")
	for phone in [Vector2(1080, 2408), Vector2(1812, 2176)]:
		await _phone_entry(dir, phone)
	Scratch.remove(dir)
	quit(1 if failed else 0)


## The printed centres go through the viewport, including the raw touch
## and its emulated mouse. Calling Button.pressed misses the phone failure.
func _pointer(viewport: SubViewport, at: Vector2, down: bool) -> void:
	var touch := InputEventScreenTouch.new()
	touch.position = at
	touch.pressed = down
	viewport.push_input(touch, true)
	var mouse := InputEventMouseButton.new()
	mouse.position = at
	mouse.global_position = at
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	mouse.pressed = down
	viewport.push_input(mouse, true)


func _centre(s: Control, handle: String) -> Vector2:
	var lines: PackedStringArray = HitTable.lines_of(HitTable.collect(s, s._face_name()), s.size)
	check(s._hit_hash == hash("\n".join(lines)), "the last printed table matches the current layout")
	for line in lines:
		var words: PackedStringArray = line.split(" ")
		if words[3] == handle:
			return Vector2(float(words[4]), float(words[5])) * s.size
	check(false, "missing printed handle " + handle)
	return Vector2.ZERO


func _tap(viewport: SubViewport, s: Control, handle: String) -> void:
	var at: Vector2 = _centre(s, handle)
	_pointer(viewport, at, true)
	_pointer(viewport, at, false)


func _phone_entry(dir: String, phone: Vector2) -> void:
	var backend = Backend.new(dir.path_join("phone_%d.json" % int(phone.x)))
	var m = Model.new()
	m.ring = backend
	var observed_ms: int = Clock.now_ms()
	m.update({"birth": null, "voice_available": true, "mesh": {"state": "on"},
		"peers": [{"id": "peer", "name": "other", "direct": true, "linked": true, "hops": 1, "band": "here", "bearing": 90.0,
			"last_seen_ms": observed_ms}]}, observed_ms)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(phone)
	root.add_child(viewport)
	var s := PhoneScreen.new()
	viewport.add_child(s)
	s.set_anchors_preset(Control.PRESET_TOP_LEFT)
	s.size = phone
	if phone.x == 1080:
		s.dp_override = 2.8125
		s.safe_override = Rect2(0, 64, phone.x, phone.y - 64)
	s.bind(m)
	var drawn: Array[String] = []
	s.chat.room.bubble_drawn.connect(func(line: String): drawn.append(line))
	await process_frame
	_tap(viewport, s, "blip_peer")
	_tap(viewport, s, "chip_match")  # (gd6) the act row is gone: Hexy's line carries the chips
	# (gd6 flow) Connect already asked in the chat on opening; Hexy's line opens the chat
	if not m.chat_open:
		m.open_chat(Clock.now_ms())
		await process_frame
	check(m.birth_ask.step == "date" and m.chat_open, "on Connect Hexy asks the birth in the chat (no chip)")
	var at: Vector2 = _centre(s, "chat_field")
	_pointer(viewport, at, true)
	await process_frame
	check(s.chat.prompt.has_focus() and s.chat.prompt.get_global_rect().has_point(at), "focus keeps the field under the held finger")
	_pointer(viewport, at, false)
	await process_frame
	await process_frame
	check(m.chat_open and s.chat.prompt.has_focus(), "release keeps history raised and the keyboard field focused")
	check(Connect.selected(m) == "peer", "the peer card stays open beneath the birth ask")
	# Every keyboard layout publishes its new send centre. Keep the peer card
	# open below the raised and collapsed history, as on m591.
	for raised in [true, false]:
		for kb in [0.0, phone.y * 0.45, phone.y * 0.377]:
			m.chat_open = raised
			s.keyboard_override = kb
			s.refresh()
			if phone.x == 1080:
				var centre: Vector2 = _centre(s, "chat_send") / phone
				check(is_equal_approx(centre.x, 0.908) and is_equal_approx(centre.y, 0.967 - kb / phone.y),
					"A22 reproduces the printed 0.967, 0.517 and 0.590 send centres")
			for pair in [["1990-01-01", "hour"], ["12:00", "place"], ["São Paulo", "confirm"]]:
				if pair[0] == "1990-01-01":
					m.birth_ask.start()
					m.tick["together_chat"] = {"since_ms": Clock.now_ms()}
				var before: int = m.logged.size()
				_tap(viewport, s, "chat_field")
				for i in String(pair[0]).length():
					var key := InputEventKey.new()
					key.unicode = String(pair[0]).unicode_at(i)
					key.pressed = true
					viewport.push_input(key, true)
				await process_frame
				check(s.chat.prompt.text == pair[0] and s.chat.send_lit(), "typed keys stay in the focused field and light send")
				drawn.clear()
				_tap(viewport, s, "chat_send")
				await process_frame
				check(m.birth_ask.step == pair[1] and m.chat_view().bubbles.any(func(row): return row.side == "me" and row.text == pair[0]),
					"%s raised=%s keyboard=%d: printed send answers %s" % [phone, raised, kb, pair[0]])
				check(m.logged.size() == before and s.chat.prompt.text == "", "field and send taps never reach the cube's raise handle")
				check(drawn.has("hexy drawn: bubble right " + pair[0]), "the submitted answer draws on the screen")
			m.chip_pressed(Model.BIRTH_YES_CHIP, Clock.now_ms())
			s.refresh()
			check(m.chat_view().bubbles.any(func(row): return row.text.begins_with("Kept on this phone: 1990-01-01, 12:00,") and row.text.ends_with("UTC-02:00.")),
				"São Paulo is kept with its historical UTC-02:00 offset")
			check(Connect.selected(m) == "peer", "send leaves the underlying peer card open")
	check(not backend.calls.any(func(c): return c[0] == "together_chat" or c[0] == "prompt"), "all birth answers stay local when peer chat reopens")
	s.chat.prompt.text = "unfinished words"
	s.chat.prompt.text_changed.emit(s.chat.prompt.text)
	s.chat.prompt.caret_column = 4
	s.chat.prompt.select(2, 5)
	s.gesture("raise", null)
	s.gesture("gear", null)
	s.gesture("gear", null)
	check(s.chat.prompt.text == "unfinished words" and s.chat.prompt.caret_column == 4,
		"other handles keep the unsent text and caret")
	check(m.logged.any(func(line): return line.begins_with("no card"))
		and not m.chat_view().bubbles.any(func(row): return row.text.begins_with("no card")), "a missing card is logged and never shown as a bubble")
	# A card borrowing the shared field stores each draft separately. The
	# birth ask takes the plain field back even while that card remains.
	var card: Dictionary = {"bubbles": [{"id": "test_name", "field": true, "value": "", "chips": [{"label": "save"}]}]}
	s.chat._take_field(card)
	s.chat.prompt.text = "unfinished name"
	s.chat._take_field({"bubbles": []})
	check(s.chat.prompt.text == "unfinished words" and s.chat.prompt.get_selection_from_column() == 2
		and s.chat.prompt.get_selection_to_column() == 5, "closing a word card restores the chat draft and selection")
	s.chat._take_field(card)
	check(s.chat.prompt.text == "unfinished name", "reopening a word card restores its unfinished answer")
	card["asking_birth"] = true
	s.chat._take_field(card)
	check(s.chat.field_id == "" and s.chat.prompt.text == "unfinished words", "a pending birth ask owns the shared field")
	s.free()
	viewport.free()


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	failed = failed or not ok
