extends Node
## THE GAME ON THE 64-HEXAGRAM BOARD (owner GO 2026-11-21): one cast, quests, explore.
## Glue only: the cast is q6/cast.gd (Cast.Session), the quest q6/quest.gd, the walk
## q6/explore.gd, the readings q6/readings.gd, the record journal/moves.gd.
##
##   start   a tap on Hexy (stage.hexy_cast_tap), a question typed in chat ("...?", "cast"),
##           or Hexy's offer when the rhythm dips (ring.rhythm_dip): the coil opens empty
##   shake   one shake = one line: the accelerometer's peak and the fly brain's live value
##           make three coins; the chat shows the cause, the coins, the line; the coil
##           lands it (lung_body.cast_land). Six and the cast is final.
##   result  both King Wen names and numbers, the moving lines, the reading, the line meanings
##   quest   one next step for the weakest lens; [Done] [Skip]; done is checked by a sense
##   explore the upper trigram's Later Heaven bearing, moving lines x 100 m; the ring's goal
##           (tick.goal -> the radar's heading ring) points there; steps on course = arrived
## Proof lines: hexy proof: game_cast_start src=.. / game_line n=.. v=.. / game_cast hex=.. rel=..
##   / game_quest lens=.. / game_quest_end result=.. sensed=.. / game_explore deg=.. m=.. / game_arrived

const CastScript := preload("res://scripts/logic/q6/cast.gd")
const QuestScript := preload("res://scripts/logic/q6/quest.gd")
const ExploreScript := preload("res://scripts/logic/q6/explore.gd")
const MovesScript := preload("res://scripts/logic/journal/moves.gd")
const GoalBearing := preload("res://scripts/integration/goal_bearing.gd")
const FormsScript := preload("res://scripts/logic/q6/forms.gd")
const HavataSign := preload("res://scripts/logic/body/havata_sign.gd")
const KingWen := preload("res://scripts/logic/q6/king_wen.gd")
const MeridianScript := preload("res://scripts/logic/q6/meridian.gd")

const META: String = "hexy_game"
const DONE: String = "Done"
const SKIP: String = "Skip"
const CAST_CHIP: String = "Cast"
const LATER: String = "Later"
const EXPLORE_CHIP: String = "Explore"
## A shake ends after the reading stays calm this long (ms).
const SHAKE_END_MS: int = 120
## One guidance line per this share of the way.
const GUIDE_EVERY: float = 0.2

var model_of: Callable = Callable()
var ring_of: Callable = Callable()
var stage_of: Callable = Callable()
## Seams the tests wind: the accelerometer (m/s^2, with gravity) and the clock.
var accel_of: Callable = func() -> Vector3: return Input.get_accelerometer()
var now_of: Callable = func() -> int: return Clock.now_ms()
var has_motion: Callable = func() -> bool: return OS.has_feature("android") or OS.has_feature("ios")
var moves = MovesScript.new()
## (step 3) the saved forms, beside the journal (a test points both at its scratch folder)
var forms = FormsScript.FormStore.new()
## (step 3) the held skeleton now: 33 x (x, y, z, vis) or empty (the pose camera off / stale)
var pose_of: Callable = Callable()
## (step 3) the learned poses with a Havata sign: {name lowercased: sign}
var learned_of: Callable = Callable()
## A test's stand-in for the camera's sign (-1 none).
var sign_of: Callable = Callable()
## (step 4) the local seconds of the day, a test's stand-in (else the system's local time)
var clock_of: Callable = Callable()
var _held_sign: int = -1
var _held_s: float = 0.0
## The last cast: its figure and the next one (a form walks toward the next).
var last_cast: Dictionary = {}

var session = null
var quest: Dictionary = {}
var quest_drop: String = ""
var explore: Dictionary = {}
var _offer_drop: String = ""
var _result_drop: String = ""
var _shake_mags: Array = []
var _calm_ms: int = -1
var _sense: Dictionary = {}
var _quest_ms: int = -1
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


## Point the journal and the forms at one folder (a test's scratch folder).
func set_journal_dir(dir: String) -> void:
	moves = MovesScript.new(dir.path_join("moves.jsonl"))
	forms = FormsScript.FormStore.new(dir.path_join("forms.json"))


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
	return id != "" and (id == quest_drop or id == _offer_drop or id == _result_drop)


## A chip on one of the game's bubbles.
func chip(id: String, label: String) -> Dictionary:
	if id == quest_drop and not quest.is_empty():
		if label == DONE:
			return _quest_done(true)
		if label == SKIP:
			return _quest_end("skip", false)
	elif id == _offer_drop:
		_close(_offer_drop)
		_offer_drop = ""
		if label == CAST_CHIP:
			start_cast("dip")
	elif id == _result_drop and label == EXPLORE_CHIP:
		_close(_result_drop)
		_result_drop = ""
		start_cast("explore")
	return {}


## A line typed in chat: true when the game took it.
func typed(text: String) -> bool:
	var t: String = text.strip_edges()
	var low: String = t.to_lower()
	if low == "explore":
		start_cast("explore")
		return true
	if low in ["meridian", "meridians", "organ clock"]:
		meridian_now()
		return true
	if low == "form" or low == "forms" or low.begins_with("form ") or low.begins_with("my form "):
		_form_typed(t, low)
		return true
	if low in ["quest", "next step", "what next", "what next?"]:
		quest_now()
		return true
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
	if source == "explore":
		ask = "Explore: shake 6 times. The top trigram gives the direction, the moving lines the distance."
	elif question != "":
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
	var explore_next: bool = session.source == "explore"
	_result_drop = say(lines[0], [] if explore_next else [EXPLORE_CHIP], lines.slice(1))
	moves.add({"kind": "cast", "at": Clock.wall_now_ms(), "source": String(session.source), "question": String(session.question),
		"throws": session.throws.duplicate(), "number": int(r.number), "relating_number": int(r.relating_number),
		"moving": (r.moving_lines as Array).duplicate()})
	var m: Object = _model()
	var ro: Object = m.get_meta("reflect_ctl") if m != null and m.has_meta("reflect_ctl") else null
	if ro != null and is_instance_valid(ro) and ro.has_method("take_cast"):
		ro.call("take_cast", session.throws.duplicate())
	last_cast = {"bits": int(r.bits), "relating": int(r.relating), "moving": int(r.moving), "question": String(session.question)}
	if explore_next:
		start_explore(int(r.bits), int(r.moving))
	else:
		give_quest(int(r.bits))


# --- quests ----------------------------------------------------------------------------

## The quest from your hexagram now (the rhythm's six lines).
func quest_now() -> void:
	var rh: Variant = _tick().get("rhythm")
	if not (rh is Dictionary) or (rh as Dictionary).get("hex") == null:
		say("Shake for a cast first: I have no hexagram of yours yet.")
		start_cast("question")
		return
	give_quest(int((rh as Dictionary).hex))


func give_quest(bits: int) -> void:
	if not quest.is_empty():
		_quest_end("skip", false)
	var rh: Variant = _tick().get("rhythm")
	var levels: Array = (rh as Dictionary).get("levels", []) if rh is Dictionary else []
	var fr: Dictionary = GoalBearing.friend(_tick())
	var peer: Dictionary = {"id": String(fr.get("id", "")), "name": String(fr.get("name", "A Hexy near"))} if not fr.is_empty() else {}
	var f: Dictionary = focus_of(bits)
	quest = QuestScript.pick_line(bits, int(f.line), peer) if int(f.line) >= 0 else QuestScript.pick(bits, levels, peer)
	_quest_ms = now_of.call()
	_sense = {"moving_s": 0.0, "still_s": 0.0, "steps": 0, "on": 0, "peer_near": false}
	print("hexy proof: game_quest lens=%s check=%s line=%d by=%s" % [String(quest.lens), String(quest.check), int(f.line), String(f.by)])
	quest_drop = say("Next step: " + String(quest.text), [DONE, SKIP], [String(f.why)] if String(f.why) != "" else [])


## (step 4) Local seconds of the day (a test hands its own).
func local_seconds() -> int:
	if clock_of.is_valid():
		return int(clock_of.call())
	var t: Dictionary = Time.get_time_dict_from_system()
	return int(t.hour) * 3600 + int(t.minute) * 60 + int(t.second)


## What tunes the quest: {line (-1 none), by, why}. The meridian hour: the lowest line where
## your hexagram differs from the hour's sovereign.
func focus_of(bits: int) -> Dictionary:
	var ln: int = MeridianScript.focus_line(bits, local_seconds())
	if ln < 0:
		return {"line": -1, "by": "rhythm", "why": ""}
	var h: Dictionary = MeridianScript.now(local_seconds())
	return {"line": ln, "by": "meridian", "why": "The %s meridian's hours: your %s differ from the hour. A moment for %s." % [String(h.meridian), MeridianScript.LEVEL[ln], String(h.practice)]}


func meridian_now() -> void:
	var mine: int = hex_now()
	var ls: Array[String] = MeridianScript.lines(mine, local_seconds())
	print("hexy proof: game_meridian k=%d mine=%d" % [MeridianScript.hour_of(local_seconds()), mine])
	say(ls[0], [], ls.slice(1))


func _quest_done(tapped: bool) -> Dictionary:
	var ok: bool = FormsScript.done(quest) if String(quest.get("check", "")) == "pose" else QuestScript.checked(quest, _sense_view())
	if ok or not bool(has_motion.call()):
		return _quest_end("done", ok)
	if tapped:
		say("Not sensed yet. Keep going; I will notice when it is done.")
	return {}


func _quest_end(result: String, sensed: bool) -> Dictionary:
	print("hexy proof: game_quest_end result=%s sensed=%s lens=%s" % [result, str(sensed), String(quest.get("lens", ""))])
	moves.add({"kind": "quest", "at": Clock.wall_now_ms(), "lens": String(quest.get("lens", "")), "text": String(quest.get("text", "")),
		"result": result, "sensed": sensed, "hex": int(quest.get("hex", 0)), "to": int(quest.get("to", quest.get("hex", 0))),
		"poses": quest.get("poses", [])})
	_close(quest_drop)
	if result == "done":
		say("Done, and I felt it." if sensed else "Done.")
	quest = {}
	quest_drop = ""
	return {"result": result, "sensed": sensed}


func _sense_view() -> Dictionary:
	var v: Dictionary = _sense.duplicate()
	var n: int = int(v.get("steps", 0))
	v["on_course_frac"] = float(v.get("on", 0)) / float(n) if n > 0 else 0.0
	return v


# --- explore ---------------------------------------------------------------------------

func start_explore(bits: int, moving: int) -> void:
	var g: Dictionary = ExploreScript.goal(bits, ExploreScript.moving_count(moving))
	explore = g.duplicate()
	explore["hex"] = bits
	explore["steps"] = ExploreScript.steps_for(float(g.metres))
	explore["next_guide"] = GUIDE_EVERY
	_sense = {"moving_s": 0.0, "still_s": 0.0, "steps": 0, "on": 0, "peer_near": false}
	_quest_ms = now_of.call()
	var r: Object = _ring()
	if r != null:
		r.set("explore_goal", {"id": "explore", "deg": float(g.deg), "src": "explore", "m": float(g.metres)})
	print("hexy proof: game_explore deg=%d m=%d trigram=%d" % [int(g.deg), int(g.metres), int(g.trigram)])
	say("Go %s, %d deg, %d m. The ring points the way." % [String(g.dir), int(g.deg), int(g.metres)], [],
		[ExploreScript.guide_line(_tick().get("compass"), float(g.deg), float(g.metres))])


func _explore_end(arrived: bool) -> void:
	moves.add({"kind": "place", "at": Clock.wall_now_ms(), "deg": int(explore.deg), "metres": int(explore.metres),
		"steps": int(_sense.get("steps", 0)), "arrived": arrived, "hex": int(explore.hex)})
	var r: Object = _ring()
	if r != null:
		r.set("explore_goal", {})
	if arrived:
		print("hexy proof: game_arrived steps=%d" % int(_sense.get("steps", 0)))
		say("You are there. Look around: what is here for you?")
	explore = {}


# --- senses, every frame -----------------------------------------------------------------

func _process(_delta: float) -> void:
	_bind_stage()
	var now: int = now_of.call()
	var dt: float = 0.0 if _last_ms < 0 else clampf(float(now - _last_ms) / 1000.0, 0.0, 0.5)
	_last_ms = now
	var a: Vector3 = accel_of.call()
	var live: bool = a != Vector3.ZERO
	var dev: float = absf(a.length() - CastScript.GRAVITY)
	if casting() and live:
		_shake_step(a.length(), now)
	if (not quest.is_empty() or not explore.is_empty()) and live:
		if dev > 1.5:
			_sense["moving_s"] = float(_sense.moving_s) + dt
		if dev < 0.4:
			_sense["still_s"] = float(_sense.still_s) + dt
		else:
			_sense["still_s"] = 0.0 if dev > 1.0 else float(_sense.still_s)
	if not quest.is_empty() or not explore.is_empty():
		_walk_step(now)
		_sense["peer_near"] = not GoalBearing.friend(_tick()).is_empty()
	if not quest.is_empty() and String(quest.get("check", "")) == "pose":
		_pose_step(dt)
	elif not quest.is_empty() and QuestScript.checked(quest, _sense_view()):
		_quest_end("done", true)
	if not explore.is_empty():
		_explore_step()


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


func _walk_step(now: int) -> void:
	var r: Object = _ring()
	var se: Object = r.get("senses") if r != null else null
	if se == null or not se.has_method("step_instants_since"):
		return
	var n: int = (se.call("step_instants_since", _quest_ms) as Array).size()
	var added: int = n - int(_sense.steps)
	if added <= 0:
		return
	_sense["steps"] = n
	var deg: Variant = explore.get("deg", quest.get("deg"))
	var hd: Variant = _tick().get("compass")
	if deg != null and hd != null and ExploreScript.on_course(float(hd), float(deg)):
		_sense["on"] = int(_sense.on) + added
	elif deg != null and hd == null:
		_sense["on"] = int(_sense.on) + added  # no compass: steps alone count


func _explore_step() -> void:
	var need: int = int(explore.steps)
	var done_frac: float = float(_sense.steps) / float(maxi(1, need))
	if ExploreScript.arrived(need, int(_sense.steps), float(_sense_view().on_course_frac)):
		_explore_end(true)
		return
	if done_frac >= float(explore.next_guide):
		explore["next_guide"] = float(explore.next_guide) + GUIDE_EVERY
		var left: float = float(explore.metres) * maxf(0.0, 1.0 - done_frac)
		say(ExploreScript.guide_line(_tick().get("compass"), float(explore.deg), left))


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


# --- (step 3) body forms ---------------------------------------------------------------------

## Your hexagram now: the rhythm's, else the last cast's; -1 none.
func hex_now() -> int:
	var rh: Variant = _tick().get("rhythm")
	if rh is Dictionary and (rh as Dictionary).get("hex") != null:
		return int((rh as Dictionary).hex) & 63
	return int(last_cast.get("bits", -1))


## The learned poses with a sign, {name: sign} (RemoteMap's own poses on the phone).
func learned_poses() -> Dictionary:
	if learned_of.is_valid():
		return learned_of.call()
	var out: Dictionary = {}
	var rm: GDScript = load("res://scripts/logic/body/remote_map.gd")
	var cs: Dictionary = rm.call("customs")
	for id in cs:
		var e: Dictionary = cs[id]
		if String(e.get("kind", "")) == "pose" and e.get("sign") != null:
			out[String(e.get("name", id)).to_lower()] = int(e.sign)
	return out


func _form_typed(t: String, low: String) -> void:
	if low == "forms":
		var all: Dictionary = forms.all()
		say("Your forms: " + (", ".join(PackedStringArray(all.keys())) if not all.is_empty() else "none yet."), [],
			["Save one: my form NAME: pose, pose, pose (your learned poses)."])
		return
	if low.begins_with("my form "):
		var rest: String = t.substr(8)
		var ix: int = rest.find(":")
		if ix < 1:
			say("Write it like this: my form morning: tree, arms up, warrior.")
			return
		var fname: String = rest.left(ix).strip_edges()
		var r: Dictionary = FormsScript.from_names(Array(rest.substr(ix + 1).split(",")), learned_poses())
		if not bool(r.ok):
			say(String(r.why))
			return
		forms.save(fname, r.poses)
		print("hexy proof: game_form_saved name=%s poses=%d" % [fname.replace(" ", "_"), (r.poses as Array).size()])
		say("Saved your form %s: %d poses. Type: form %s" % [fname, (r.poses as Array).size(), fname.to_lower()])
		return
	if low.begins_with("form "):
		var key: String = low.substr(5).strip_edges()
		var all2: Dictionary = forms.all()
		if not all2.has(key):
			say("No form named %s. Type forms to see yours." % key)
			return
		var ps: Array = all2[key]
		_give(FormsScript.quest_of(ps, int(ps[0]), int(ps[-1]), key))
		return
	var from: int = hex_now()
	if from < 0:
		say("Shake for a cast first: a form walks from your hexagram now.")
		start_cast("question")
		return
	_give(FormsScript.quest(from, form_target(from)))


## Where a form walks: the cast's next hexagram; with no moving line, the whole body turned.
func form_target(from: int) -> int:
	if not last_cast.is_empty() and int(last_cast.get("moving", 0)) != 0:
		return int(last_cast.relating)
	return from ^ 63


## Give a quest made elsewhere (a form): the same bubble and journal as give_quest.
func _give(q: Dictionary) -> void:
	if not quest.is_empty():
		_quest_end("skip", false)
	quest = q
	_quest_ms = now_of.call()
	_sense = {"moving_s": 0.0, "still_s": 0.0, "steps": 0, "on": 0, "peer_near": false}
	_held_sign = -1
	_held_s = 0.0
	print("hexy proof: game_quest lens=%s check=%s poses=%d" % [String(quest.lens), String(quest.check), (quest.get("poses", []) as Array).size()])
	quest_drop = say("Next step: " + String(quest.text), [DONE, SKIP], ["The camera checks each pose: open Live so it sees you."] if String(quest.check) == "pose" else [])


## The sign the camera reads now, -1 none.
func sign_now() -> int:
	if sign_of.is_valid():
		return int(sign_of.call())
	var n: PackedFloat32Array = PackedFloat32Array()
	if pose_of.is_valid():
		n = pose_of.call()
	else:
		var m: Object = _model()
		if m != null and m.has_meta("gesture_skill"):
			var gs: Object = m.get_meta("gesture_skill")
			if gs != null and Clock.now_ms() - int(gs.get("_pose_ms")) <= 500:
				n = gs.get("_pose")
	if n.size() != 33 * 4:
		return -1
	var r: Dictionary = HavataSign.lines(n)
	return int(r.mask) if int(r.seen) >= 3 else -1


func _pose_step(dt: float) -> void:
	var s: int = sign_now()
	if s == _held_sign:
		_held_s += dt
	else:
		_held_sign = s
		_held_s = 0.0
	var at: int = int(quest.get("at", 0))
	FormsScript.step(quest, _held_sign, _held_s)
	if int(quest.at) != at:
		print("hexy proof: game_form_pose n=%d sign=%d" % [int(quest.at), _held_sign])
		_held_s = 0.0
		if FormsScript.done(quest):
			_quest_end("done", true)
		else:
			say(FormsScript.next_cue(quest))
