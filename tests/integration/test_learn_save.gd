extends SceneTree
const Kit = preload("res://ui/kit.gd")
## OWN TEST (s8 learn fix): 04 Learn's Save through the SAME path the phone
## uses -- the screen (ui/screen.gd) over the model over a real ring with the
## real skill engine on the toy pack, rows fed through the live senses'
## provider seam at 16 Hz (the clock of tests/integration/test_learn_teach.gd).
## A22 report: Save after a recording on a still phone did nothing visible.
##   refused   a still recording: Save (button, the field's text as it is
##             now) -> the backend refuses; its reason stays on the chat line
##             (no 4 s timeout) and on the name card while the draft is open;
##             nothing is written; Enter (text_submitted) does the same
##   saved     a moving recording: Enter -> saved; the draft closes at once,
##             the skill is in 03's and 06's lists before the next tick, the
##             line says "I learned <name>." (gd1; the backend's "saved ..." on the log road), the field empties; the next ring tick's
##             `skills` holds it
##   keyboard  with the soft keyboard open the chat band (name field, Save)
##             sits above it
##   words     04 says what the need chips mean and what is recorded
##   08        Brain: no Download while the pack is present

const Ring = preload("res://scripts/integration/ring.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const Isolate = preload("res://tests/integration/support/isolate.gd")
const TOY_PACK: String = "res://tests/golden/ffbrain-toy-pack"
const RECEIPTS: String = "user://test_ts_receipts.json"
const GREETED: String = "user://test_ts_chat_greeted.json"

var failed: bool = false
var _iso: Array = []
var _mode: String = "none"
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _t: int = 0
var ring = null
var m = null
var s: Control = null


func _initialize() -> void:
	ScreenModel.GREETED_PATH = GREETED
	_iso = Isolate.paths("ts")
	_clean()
	_rng.seed = 7
	FlyConnectomeScript.override_pack_dir = TOY_PACK
	ring = Ring.new(RECEIPTS, Clock.fake(50_000_000))
	ring.config.autosave = false
	ring.actions.live.motion_provider = _motion
	ring.actions.live.has_motion_sensors = true
	ring.has_motion_sensors = true
	_t = 50_000_000
	m = ScreenModel.new()
	m.config = ring.config
	m.ring = ring
	s = ScreenScript.new()
	root.add_child(s)
	s.set_anchors_preset(Control.PRESET_TOP_LEFT)
	s.position = Vector2.ZERO
	s.size = Vector2(720, 1605)
	_tick()
	s.call("bind", m)
	await process_frame
	m.turn_until_ms = 0
	preload("res://tests/support/first_wave.gd").wave(m)  # (b205 A4) first contact: the wave asks the birth
	m.go(4, 0)
	m.turn_until_ms = 0
	_run(1.0, "still")
	await _refused()
	await _saved()
	_keyboard()
	_brain_fold()
	s.free()
	m.ring = null
	m.config = null
	ring.close()
	FlyConnectomeScript.override_pack_dir = ""
	_clean()
	Isolate.clean(_iso)
	ScreenModel.GREETED_PATH = "user://chat_greeted.json"
	quit(1 if failed else 0)


func _motion() -> Dictionary:
	if _mode == "none":
		return {}
	var j: float = 0.08
	var accel: Vector3 = Vector3(_rng.randfn(0.0, j), -9.6 + _rng.randfn(0.0, j), _rng.randfn(0.0, j))
	var gyro: Vector3 = Vector3(_rng.randfn(0.0, j * 0.4), _rng.randfn(0.0, j * 0.4), _rng.randfn(0.0, j * 0.4))
	if _mode == "still":
		# A phone lying on a table: gravity and a sensor's noise floor.
		accel = Vector3(_rng.randfn(0.0, 0.002), -9.81 + _rng.randfn(0.0, 0.002), _rng.randfn(0.0, 0.002))
		gyro = Vector3(_rng.randfn(0.0, 0.0005), _rng.randfn(0.0, 0.0005), _rng.randfn(0.0, 0.0005))
	elif _mode == "wave":
		var sw: float = float(_t - 40_000_000) / 1000.0
		accel += Vector3(3.0 * sw, 0.0, 0.0)
		gyro.z += 1.0 * sw
	return {"accel": accel, "gyro": gyro}


## One ring tick handed to the model and drawn, as hexy_view.step does.
func _tick() -> Dictionary:
	var out: Dictionary = ring.tick(_t)
	m.update(out, _t)
	if s.get("model") != null:
		s.call("refresh", _t)
	return out


func _run(seconds: float, mode: String) -> void:
	_mode = mode
	var end: int = _t + int(seconds * 1000.0)
	var next_tick: int = _t + 1000
	while _t < end:
		_t += 63
		Clock.the().advance_ms(63)
		ring.actions.live.poll(_t)
		if _t >= next_tick:
			_tick()
			next_tick += 1000


## Frames until the Save's worker answered and the screen applied it
## (screen._process -> model.poll_save), as on the phone.
func _settle() -> void:
	var frames: int = 0
	while frames < 4 or (m.saving_now() and frames < 6000):
		await process_frame
		frames += 1
	check(not m.saving_now(), "the Save's worker answered (%d frames)" % frames)


func _chat() -> Control:
	return s.get("chat")


## (ui1) The chat's entry is the name card's field.
func _field() -> LineEdit:
	return _chat().prompt


func _field_on() -> bool:
	s.call("refresh", Time.get_ticks_msec())
	return String(_chat().field_id) != ""


## The face's drawn texts.
func _texts() -> String:
	var f: Control = s.get("cube").get("face")
	return " | ".join(PackedStringArray((f.get("items") as Array).filter(func(it): return it["type"] == "text").map(func(it): return String(it["text"]))))


func _record(seconds: float, mode: String, need: String) -> void:
	if not m.get_meta("learn_sources", []).has("body"):
		s.call("gesture", "face", {"do": "chip", "sense": "body"})
	s.call("gesture", "face", {"do": "rec"})
	check(m.tick.get("learn") != null or _tick().get("learn") != null, "04: the red dot starts a recording (%s)" % m.chat_line(Time.get_ticks_msec())["text"])
	_run(seconds, mode)
	s.call("gesture", "face", {"do": "learn_record_finish"})
	_tick()


func _refused() -> void:
	_record(5.0, "still", "rest")
	var card: Dictionary = m.card_view()
	var chat: Dictionary = m.chat_view(Time.get_ticks_msec())
	check(card["visible"] and card["kind"] == "name" and bool(chat.get("asking_birth", false))
		and bool(chat.get("learn_field_active", false)) and _field_on(),
		"a finished draft: Learn's name field owns the entry while the birth question waits")
	# The field holds a name the model never heard through text_changed (an
	# IME that did not report it): Save hands the field's text as it is.
	_field().text = "lying still"
	check(not _button("Save").is_empty(), "Save is a stream hexagon")
	_press_drop("Save")
	check(m.saving == "lying still" and String(m.chat_line(Time.get_ticks_msec())["text"]).contains("saving 'lying still'")
		and String(m.card_view()["why"]).begins_with("saving") and s.is_processing(),
		"Save says 'saving ...' at once (line + card); the encode runs on a worker while the screen keeps drawing")
	await _settle()
	var t_ui: int = Time.get_ticks_msec()
	var direct: Dictionary = ring.act("learn_record_save", {"name": "lying still"})
	var why: String = String(direct.reason)
	check(not bool(direct.ok) and why != "", "a still recording: the backend refuses the save (%s)" % why)
	check(m.learn_why == why and m.card_view()["why"] == why, "the refusal's reason is on the name card, next to Save (%s)" % m.learn_why)
	check(String(m.chat_line(t_ui + 20_000)["text"]) == "Hexy · " + why, "and stays on the chat line long enough to read (still there 20 s later)")
	_tick()
	_run(2.0, "still")
	check(m.card_view()["why"] == why and String(m.tick.learn.state) == "finished",
		"ticks later the draft is still open and the card still says why")
	check(m.tick.skills.is_empty() and ring.actions.skill_store.records.is_empty()
		and not FileAccess.file_exists(ring.actions.skill_store.path), "nothing saved, nothing written")
	# Enter on the keyboard: the same as Save.
	var before: int = m.learn_why.length()
	m.learn_why = ""
	_field().text_submitted.emit("lying still")
	await _settle()
	check(m.learn_why == why and before > 0, "Enter (text_submitted) does what Save does: the same refusal")
	# An empty name: the backend's own reason, the field takes focus.
	_field().text = ""
	_press_drop("Save")
	await _settle()
	check(m.learn_why == "a skill needs a name" and String(m.chat_line(Time.get_ticks_msec() + 10_000)["text"]).ends_with("a skill needs a name"),
		"an empty name: the backend's reason, kept")
	# Discard the still draft.
	_press_drop("Discard")
	check(m.tick.get("learn") == null and m.learn_why == "" and not _field_on(), "Discard: the draft and its reason are gone")


func _saved() -> void:
	_record(5.0, "wave", "body")
	check(m.card_view()["visible"] and m.card_view()["why"] == "", "a moving recording: the name card, no reason yet")
	_field().text = "wave"
	_field().text_changed.emit("wave")
	_field().text_submitted.emit("wave")
	await _settle()
	var now: int = Time.get_ticks_msec()
	check(String(m.chat_line(now)["text"]) == "Hexy · I learned wave." and m.logged.any(func(l): return String(l).begins_with("saved wave")), "Enter saves: the line says '%s', the backend's reason on the log road" % m.chat_line(now)["text"])
	check(m.tick.get("learn") == null and not m.card_view()["visible"] and not _field_on() and _field().text == "",
		"the draft closes at once; the field is gone and empty")
	var names3: Array = (m.face_view(3)["skills"] as Array).map(func(r): return String(r.get("name", "")))
	check(names3.has("wave"), "03 Teach lists it before the next tick %s" % str(names3))
	m.turn_until_ms = 0
	m.go(6, 0)
	m.turn_until_ms = 0
	check(int(m.face_view(6)["records"]) >= 1 and String(m.face_view(6)["record"]) == "wave", "06 Share has it to send")
	m.turn_until_ms = 0
	m.go(4, 0)
	m.turn_until_ms = 0
	var out: Dictionary = _tick()
	check((out.skills as Array).size() == 1 and String(out.skills[0].name) == "wave" and out.skills[0].need == null and out.skills[0].line == null
		and out.learn == null, "the ring's next tick: skills holds wave without need/line tags, no draft")
	check(FileAccess.file_exists(ring.actions.skill_store.path), "the skill file is written")


func _keyboard() -> void:
	s.call("gesture", "face", {"do": "rec"})
	_run(4.0, "wave")
	s.call("gesture", "face", {"do": "learn_record_finish"})
	_tick()
	var t0: int = Time.get_ticks_usec()
	var dup: Dictionary = ring.act("learn_record_save", {"name": "WAVE"})
	check(not bool(dup.ok) and String(dup.reason) == "'WAVE' is already a skill" and String(_tick().learn.state) == "finished",
		"a name already taken: refused before the brain encodes (%d us), the draft stays" % (Time.get_ticks_usec() - t0))
	s.set("keyboard_override", 600.0)
	s.call("refresh", _t)
	var chat: Control = _chat()
	var acc: Dictionary = _button("Save")
	if acc.is_empty():
		check(false, "keyboard check needs a captured draft; backend refused learn_record_start")
		s.set("keyboard_override", -1.0)
		return
	var top_of_kb: float = s.size.y - 600.0
	var acc_r: Rect2 = Rect2(chat.position + chat.room.position + acc.rect.position, acc.rect.size)
	var fld_r: Rect2 = Rect2(chat.position + _field().position, _field().size)
	check(chat.position.y + chat.size.y <= top_of_kb + 0.5 and acc_r.end.y <= top_of_kb and fld_r.end.y <= top_of_kb and not acc.is_empty(),
		"keyboard open: the band, the name field and Save sit above it (%s, kb top %.0f)" % [str(acc_r), top_of_kb])
	var cube: Control = s.get("cube")
	var rest: Dictionary = s.call("layout_rects", s.size, s.call("safe_rect"), Kit.dp, false, false, 0.0)
	check(is_equal_approx(cube.size.y, (rest.scene as Rect2).size.y) and cube.position.y + cube.size.y > chat.position.y,
		"(hm1) the scene never shrinks: the keyboard and the floating chat overlay it")
	s.set("keyboard_override", 0.0)
	s.call("refresh", _t)
	check(absf(chat.position.y + chat.size.y - s.size.y) < 0.5, "keyboard closed: the band is back at the bottom")
	s.set("keyboard_override", -1.0)
	_press_drop("Discard")
	# The words on 04.
	_tick()
	var v: Dictionary = m.face_view(4)
	var texts: String = _texts()
	check(v["needs_label"] == null and not texts.contains("skill tag:"),
		"04 has no obsolete skill tag caption (%s)" % texts.left(120))
	check(String(v["hint"]).contains("movement") and not texts.contains(String(v["hint"])), "04 keeps the recording explanation in chat (%s)" % v["hint"])
	# Recording, with the label and hint added, everything still fits the face.
	s.call("gesture", "face", {"do": "rec"})
	_run(1.0, "wave")
	var f: Control = s.get("cube").get("face")
	var fr: Rect2 = Rect2(Vector2.ZERO, f.size).grow(0.5)
	var out_of: Array = (f.get("items") as Array).filter(func(it): return not fr.encloses(it["rect"]))
	check(out_of.is_empty() and m.face_view(4).phase == "recording", "04 recording at 1080 x 2408: every element inside the face %s" % str(out_of.slice(0, 2)))
	s.call("gesture", "face", {"do": "learn_record_discard"})


func _brain_fold() -> void:
	m.turn_until_ms = 0
	m.go(8, 0)
	m.tap_fold("Brain")
	var items: Array = m.face_view(8).map.cells
	var present: bool = String(m.tick.packs.brain) == "present"
	check(present and items.any(func(it): return it.key == "pack:brain" and it.status == "on" and it.get("start") == false),
		"08 Brain: the pack is present -> no Download button (%s)" % str(m.tick.packs.brain))


func _clean() -> void:
	for f in [RECEIPTS, RECEIPTS + ".bak", RECEIPTS + ".tmp", RECEIPTS + ".feeds.jsonl", GREETED]:
		if FileAccess.file_exists(f):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(f))


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _button(label: String) -> Dictionary:
	s.call("refresh", Time.get_ticks_msec())
	for c: Dictionary in _chat().room.chips():
		if String(c.label) == label and String(c.id).begins_with("drop|"):
			return c
	return {}


func _press_drop(label: String) -> void:
	var button: Dictionary = _button(label)
	if button.is_empty():
		check(false, "stream has %s %s card=%s" % [label, str(_chat().room.chips().map(func(c): return [String(c.label), String(c.id)])), str(m.card_view()) + " ROOM " + str(_chat().room.shown().map(func(x): return [String(x.bubble.id).left(12), x.alpha, x.bubble.get("chips", []).size()])) + " " + str(_chat().room.get("collapsed")) + " BUB " + str(m.chat_view(Time.get_ticks_msec()).bubbles.map(func(b): return [String(b.id), String(b.text).left(30), b.chips.size()]))])
		return
	# (ui1) The screen hands the entry's current text to the card before its Save.
	s.call("gesture", "chip", String(button.id))
