extends Node
## THE GAME ON THE 64-HEXAGRAM BOARD (owner GO 2026-11-21): one cast.
## Glue only: the cast is q6/cast.gd (Cast.Session), the readings q6/readings.gd.
##
##   start   a tap on Hexy (stage.hexy_cast_tap), a question typed in chat ("...?", "cast"),
##           or Hexy's offer when the rhythm dips (ring.rhythm_dip): the coil opens empty
##   shake   one shake = one line: the accelerometer's peak and the fly brain's live value
##           make three coins; the chat shows the cause, the coins, the line; the coil
##           lands it (lung_body.cast_land). Six and the cast is final.
##   result  both King Wen names and numbers, the moving lines, the reading, the line meanings
## Proof lines: hexy proof: game_cast_start src=.. / game_line n=.. v=.. / game_cast hex=.. rel=..
##  

const CastScript := preload("res://scripts/logic/q6/cast.gd")

const META: String = "hexy_game"
const CAST_CHIP: String = "Cast"
const LATER: String = "Later"
## A shake ends after the reading stays calm this long (ms).
const SHAKE_END_MS: int = 120

var model_of: Callable = Callable()
var ring_of: Callable = Callable()
var stage_of: Callable = Callable()
## Seams the tests wind: the accelerometer (m/s^2, with gravity) and the clock.
var accel_of: Callable = func() -> Vector3: return Input.get_accelerometer()
var now_of: Callable = func() -> int: return Clock.now_ms()
var has_motion: Callable = func() -> bool: return OS.has_feature("android") or OS.has_feature("ios")

var session = null
var _offer_drop: String = ""
var _result_drop: String = ""
var _shake_mags: Array = []
var _calm_ms: int = -1
var _last_ms: int = -1
var _stage_bound: Object = null


static func of(m: Object) -> Node:
	if m != null and m.has_meta(META) and is_instance_valid(m.get_meta(META)):
		return m.get_meta(META)
	return null


func bind(m: Object) -> void:
	if m != null:
		m.set_meta(META, self)
		model_of = func() -> Object: return m


func _model() -> Object:
	return model_of.call() if model_of.is_valid() else null


func _ring() -> Object:
	return ring_of.call() if ring_of.is_valid() else null


func _lung() -> Object:
	var st: Object = stage_of.call() if stage_of.is_valid() else null
	return st.get("lung") if st != null else null


func _tick() -> Dictionary:
	var m: Object = _model()
	var t: Variant = m.get("tick") if m != null else null
	return t if t is Dictionary else {}


# --- chat ------------------------------------------------------------------------------

## One bubble by Hexy; returns its drop id ("" when not shown).
func say(text: String, buttons: Array = [], sub: Array = []) -> String:
	var m: Object = _model()
	if m == null or text.strip_edges() == "":
		return ""
	var serial: int = int(m.get("_drop_serial"))
	m.call("_append_drop", {"kind": "line", "text": text, "buttons": buttons, "sub": sub, "game": true}, now_of.call())
	if int(m.get("_drop_serial")) == serial:
		return ""
	return "said:%d" % int(m.get("_drop_serial"))


func _close(id: String) -> void:
	var m: Object = _model()
	if m == null or id == "":
		return
	for d in m.get("_said"):
		if d is Dictionary and String((d as Dictionary).get("id", "")) == id:
			(d as Dictionary)["done"] = true
	m.emit_signal("chat_changed")


func owns(id: String) -> bool:
	return id != "" and (id == _offer_drop or id == _result_drop)


## A chip on one of the game's bubbles.
func chip(id: String, label: String) -> Dictionary:
	if id == _offer_drop:
		_close(_offer_drop)
		_offer_drop = ""
		if label == CAST_CHIP:
			start_cast("dip")
	return {}


## A line typed in chat: true when the game took it.
func typed(text: String) -> bool:
	var t: String = text.strip_edges()
	var low: String = t.to_lower()
	if low in ["cast", "toss", "cast the coins"] or (t.ends_with("?") and t.length() >= 4):
		start_cast("question", "" if low in ["cast", "toss", "cast the coins"] else t)
		return true
	return false


# --- the cast --------------------------------------------------------------------------

func casting() -> bool:
	return session != null and not session.done()


func start_cast(source: String, question: String = "") -> void:
	session = CastScript.Session.new(source, question)
	_shake_mags = []
	_calm_ms = -1
	var lung: Object = _lung()
	if lung != null and lung.has_method("cast_begin"):
		lung.call("cast_begin")
	print("hexy proof: game_cast_start src=%s" % source)
	var ask: String = "Shake the phone once for each line: 6 shakes."
	if question != "":
		ask = "Hold your question. " + ask
	say(ask, [], ["the coins: how hard you shake + Hexy's brain now"])


func cancel_cast() -> void:
	if casting():
		session = null
		say("Cast put aside.")


## One shake (the tests call it; the phone reaches it through _process).
func shake(strength: float, salt: int) -> Dictionary:
	if not casting():
		return {}
	var c: Dictionary = session.shake(strength, _brain_now(), salt)
	if c.is_empty():
		return c
	print("hexy proof: game_line n=%d v=%d strength=%.1f brain=%.2f" % [int(c.line), int(c.value), float(c.strength), float(c.brain)])
	var lung: Object = _lung()
	if lung != null and lung.has_method("cast_land"):
		lung.call("cast_land", int(c.line) - 1, int(c.value))
	say(CastScript.cause_text(c))
	if session.done():
		_finish()
	return c


func _brain_now() -> float:
	var lung: Object = _lung()
	if lung != null and lung.get("brain_glow") != null:
		return clampf(float(lung.get("brain_glow")), 0.0, 1.0)
	var r: Object = _ring()
	var fly: Object = r.get("brain").get("fly") if r != null and r.get("brain") != null and r.get("brain").get("fly") != null else null
	if fly != null and fly.has_method("activity"):
		var a: PackedFloat32Array = fly.call("activity")
		var s: float = 0.0
		for v in a:
			s += absf(v)
		return clampf(s / maxf(1.0, float(a.size())), 0.0, 1.0)
	return 0.0


func _finish() -> void:
	var r: Dictionary = session.result()
	print("hexy proof: game_cast hex=%d rel=%d moving=%d src=%s" % [int(r.number), int(r.relating_number), (r.moving_lines as Array).size(), String(session.source)])
	var lines: Array[String] = CastScript.result_lines(r)
	_result_drop = say(lines[0], [], lines.slice(1))
	var m: Object = _model()
	var ro: Object = m.get_meta("reflect_ctl") if m != null and m.has_meta("reflect_ctl") else null
	if ro != null and is_instance_valid(ro) and ro.has_method("take_cast"):
		ro.call("take_cast", session.throws.duplicate())


# --- senses, every frame -----------------------------------------------------------------

func _process(_delta: float) -> void:
	_bind_stage()
	var now: int = now_of.call()
	_last_ms = now
	var a: Vector3 = accel_of.call()
	var live: bool = a != Vector3.ZERO
	if casting() and live:
		_shake_step(a.length(), now)


func _shake_step(mag: float, now: int) -> void:
	if mag - CastScript.GRAVITY >= CastScript.SHAKE_MIN:
		_shake_mags.append(mag)
		_calm_ms = -1
	elif not _shake_mags.is_empty():
		if mag - CastScript.GRAVITY < CastScript.SHAKE_REST:
			if _calm_ms < 0:
				_calm_ms = now
			elif now - _calm_ms >= SHAKE_END_MS:
				var salt: int = _shake_mags.size()
				for v in _shake_mags:
					salt = salt * 31 + int(float(v) * 1000.0)
				shake(CastScript.shake_strength(_shake_mags), salt)
				_shake_mags = []
				_calm_ms = -1


# --- the tap on Hexy and the rhythm's dip --------------------------------------------------

func _bind_stage() -> void:
	var st: Object = stage_of.call() if stage_of.is_valid() else null
	if st == _stage_bound or st == null:
		return
	_stage_bound = st
	if st.has_signal("hexy_cast_tap"):
		st.connect("hexy_cast_tap", _on_hexy_tap)
	var r: Object = _ring()
	if r != null and r.has_signal("rhythm_dip") and not r.is_connected("rhythm_dip", _on_dip):
		r.connect("rhythm_dip", _on_dip)


func _on_hexy_tap(res: Dictionary) -> void:
	var mode: String = String(res.get("mode", ""))
	if mode == "casting" and int(res.get("line", -1)) == 0 and not casting():
		start_cast("tap")
	elif mode == "torus" and casting():
		cancel_cast()


func _on_dip(_nudge: Dictionary) -> void:
	if casting() or _offer_drop != "":
		return
	_offer_drop = say("A dip in your rhythm is ahead. Cast for a next step?", [CAST_CHIP, LATER])
