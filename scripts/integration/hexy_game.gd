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
const ProgressScript := preload("res://scripts/logic/q6/progress.gd")
const HexyGameDay := preload("res://scripts/integration/game_day.gd")
const RelationScript := preload("res://scripts/logic/q6/relation.gd")
const GameIntent := preload("res://scripts/logic/q6/game_intent.gd")
const SignPoses := preload("res://scripts/logic/body/sign_poses.gd")
const HdChart := preload("res://scripts/logic/q6/hd_chart.gd")
## (b184 a) a held pose counts after this many still seconds; the next needs a move first
const SIGN_HOLD_S: float = 2.0
const SIGN_STILL: float = 0.05
const SIGN_MOVED: float = 0.25
const OnlineScript := preload("res://scripts/integration/online_llm.gd")
## (b184 b) Qwen's answers count only inside this window (the A22's 6-10 s).
const WORD_WAIT_MS: int = 10000
## (step 8) the bond's two wire kinds, over Mesh.send_wallet (a direct P2P link only)
const BOND_M: String = "game_bond"
const BOND_DONE_M: String = "game_bond_done"
const BOND_RESEND_MS: int = 30000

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
var accel_of: Callable = func() -> Vector3:
	var v: Variant = (load("res://scripts/logic/senses/motion_seam.gd") as GDScript).call("accelerometer")
	return v if v is Vector3 else Vector3.ZERO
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
## (step 9) the chosen goal hexagram (-1 none), kept in goal.json beside the journal
var goal: int = -1
var goal_path: String = "user://journal/goal.json"
## (step 8) the peers' hexagrams heard {id: hex}, the last send per peer, the mesh bound
var bond_heard: Dictionary = {}
var _bond_sent: Dictionary = {}
## (b190, b189 A22: the bond quest paid +25 XP every few seconds) "<peer>|<local day>" -> true:
## a bond quest with a peer is offered and paid once a day.
var bond_paid: Dictionary = {}
## (b191) kept on the phone, so a restart does not pay the same peer again that day
var bond_paid_path: String = "user://hexy_bond_paid.json"
var _bond_paid_loaded: bool = false


func _bond_paid_has(key: String) -> bool:
	if not _bond_paid_loaded:
		_bond_paid_loaded = true
		var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(bond_paid_path)) if FileAccess.file_exists(bond_paid_path) else null
		if v is Dictionary:
			for k in v:
				bond_paid[String(k)] = true
	return bond_paid.has(key)


func _bond_paid_set(key: String) -> void:
	_bond_paid_has(key)
	bond_paid[key] = true
	var today: String = key.get_slice("|", 1)
	var keep: Dictionary = {}
	for k in bond_paid:
		if String(k).ends_with("|" + today):
			keep[k] = true
	bond_paid = keep
	var f := FileAccess.open(bond_paid_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(keep))


func _bond_key(peer: String) -> String:
	return "%s|%s" % [peer, Clock.the().local_date_of(int(now_of.call()))]
var _mesh_bound: Object = null
var mesh_of: Callable = Callable()
## (b184 b, d) the offline Qwen (Mnn) and the optional online model
var mnn_of: Callable = Callable()
var online: Node = null
var _word_serial: int = 0
## (b184 a) the user's own sign poses, and the sign being taught (-1 none)
var signs = SignPoses.new()
## (b184 c) the stamped birth's figure (tick_time.birth_figure), a test's stand-in; the chart cached
var figure_of: Callable = Callable()
var _hd: Dictionary = {}
var _hd_unix: int = -1
var teach_sign: int = -1
var _teach_prev: PackedFloat32Array = PackedFloat32Array()
var _teach_still_s: float = 0.0
var _teach_need_move: bool = false
var _teach_last_held: PackedFloat32Array = PackedFloat32Array()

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
	goal_path = dir.path_join("goal.json")
	_set_online(OnlineScript.new(dir.path_join("gemini.bin")))
	signs = SignPoses.new(dir.path_join("sign_poses.json"))
	_xp_cache = -1
	goal = -1
	_load_goal()


func _set_online(o: Node) -> void:
	if online != null and is_instance_valid(online):
		online.queue_free() if online.is_inside_tree() else online.free()
	online = o
	if is_inside_tree():
		add_child(online)


func _ready() -> void:
	ProgressScript.day_of = HexyGameDay.local  # (b186) q6 stays pure; a static, not a lambda bound to this node (exit crash)
	if online == null:
		_set_online(OnlineScript.new())
	elif not online.is_inside_tree():
		add_child(online)


func _exit_tree() -> void:
	ProgressScript.day_of = Callable()
	pass


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and online != null and is_instance_valid(online) and not online.is_inside_tree():
		online.free()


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


## (b186, b185 duo: "profile" and "signs" went to the friend as chat) a game command by name:
## it reaches the game first, even with a friend chat open or the birth asked.
static func is_command(text: String) -> bool:
	var low: String = text.strip_edges().to_lower()
	if low in ["gemini", "profile", "my profile", "human design", "my design", "signs", "path", "journal", "my path",
			"today", "xp", "level", "goal", "explore", "meridian", "meridians", "organ clock", "form", "forms",
			"quest", "next step", "what next", "what next?", "cast", "toss", "cast the coins"]:
		return true
	for pre: String in ["gemini ", "sign ", "goal ", "form ", "my form "]:
		if low.begins_with(pre):
			return true
	return false


## A line typed in chat: true when the game took it.
func typed(text: String) -> bool:
	var t: String = text.strip_edges()
	var low: String = t.to_lower()
	if low == "gemini" or low.begins_with("gemini "):
		_gemini_typed(t)
		return true
	if low in ["profile", "my profile", "human design", "my design"]:
		profile_now()
		return true
	if low == "signs" or low.begins_with("sign "):
		_sign_typed(t, low)
		return true
	if low in ["path", "journal", "my path"]:
		journal_now()
		return true
	if low == "today":
		say(ProgressScript.today_line(moves.rows(), Clock.wall_now_ms()))
		return true
	if low in ["xp", "level"]:
		var xp: int = xp_now()
		say("Level %d, %d XP." % [ProgressScript.level(xp), xp])
		return true
	if low == "goal" or low.begins_with("goal "):
		_goal_typed(low.substr(4).strip_edges() if low.length() > 4 else "")
		return true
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
	# (b184 b) the keywords, on a short line; then the offline Qwen as the fallback
	if low.split(" ", false).size() <= 5:
		var it: String = GameIntent.parse(t)
		if it != "" and run_intent(it):
			print("hexy proof: game_intent %s by=keyword" % it)
			return true
	if GameIntent.fallback_ok(t) and _mnn_free():
		_classify(t)
		return true
	return false


## Run one intent; false when it does not apply now (done/skip with no quest).
func run_intent(it: String) -> bool:
	match it:
		"cast": start_cast("question")
		"quest": quest_now()
		"explore": start_cast("explore")
		"goal": _goal_typed("")
		"path": journal_now()
		"meridian": meridian_now()
		"today": say(ProgressScript.today_line(moves.rows(), Clock.wall_now_ms()))
		"done", "skip":
			if quest.is_empty():
				return false
			chip(quest_drop, DONE if it == "done" else SKIP)
		_: return false
	return true


# --- (b184 b) Qwen: the fallback parser and the friendly wording ----------------------------------

func _mnn() -> Object:
	if mnn_of.is_valid():
		return mnn_of.call()
	var r: Object = _ring()
	return r.get("mnn") if r != null else null


func _mnn_free() -> bool:
	var mn: Object = _mnn()
	return mn != null and mn.has_method("generate") and bool(mn.call("live")) and not bool(mn.call("busy"))


func _classify(t: String) -> void:
	var asked: int = int(now_of.call())
	var sig: Signal = _mnn().call("generate", GameIntent.classify_prompt(t), 6)
	sig.connect(func(reply: String) -> void:
		var it: String = GameIntent.from_reply(reply) if int(now_of.call()) - asked <= WORD_WAIT_MS else ""
		print("hexy proof: game_intent %s by=qwen" % (it if it != "" else "none"))
		if it == "" or not run_intent(it):
			_to_chat(t), CONNECT_ONE_SHOT)


## Not the game's after all: the line goes to Hexy's chat as it would have.
func _to_chat(t: String) -> void:
	var m: Object = _model()
	if m == null or not m.has_method("act"):
		return
	var now: int = int(now_of.call())
	var r: Dictionary = m.call("act", "prompt", {"text": t})
	if not bool(r.get("ok", false)):
		m.call("say", String(r.get("reason", "")), now)
	if r.get("said") is Dictionary and m.has_method("_chat_drops"):
		m.call("_chat_drops", {"said": [r["said"]]}, now)


## The grounded fact said at once; a friendlier line follows from Gemini (when on) or Qwen.
func word(fact: String) -> void:
	_word_serial += 1
	var serial: int = _word_serial
	var asked: int = int(now_of.call())
	var prompt: String = GameIntent.word_prompt(fact)
	var by_qwen: Callable = func() -> void:
		if not _mnn_free():
			return
		var sig: Signal = _mnn().call("generate", prompt, 48)
		sig.connect(func(reply: String) -> void: _worded(reply, fact, serial, asked, false), CONNECT_ONE_SHOT)
	if online != null and online.call("live"):
		online.call("ask", prompt, func(ok: bool, text: String) -> void:
			if ok and _worded(text, fact, serial, asked, true):
				return
			by_qwen.call())
		return
	by_qwen.call()


func _worded(reply: String, fact: String, serial: int, asked: int, is_online: bool) -> bool:
	if serial != _word_serial or int(now_of.call()) - asked > WORD_WAIT_MS:
		return false
	var line: String = GameIntent.grounded(reply, fact)
	if line == "":
		return false
	print("hexy proof: game_worded by=%s" % ("gemini" if is_online else "qwen"))
	say(line, [], ["online model: Gemini"] if is_online else [])
	return true


# --- (b184 d) the online model's settings -------------------------------------------------------------

func _gemini_typed(t: String) -> void:
	var low: String = t.to_lower()
	if online == null:
		return
	if low.begins_with("gemini key "):
		var ok: bool = bool(online.call("set_key", t.substr(11)))
		say("Key kept on this phone only. Gemini is on; Qwen stays the offline fallback." if ok else "That does not look like a Gemini API key.")
		return
	if low == "gemini on":
		online.call("set_on", true)
		say("Gemini is on." if online.call("live") else "Paste your key first: gemini key YOUR_KEY")
		return
	if low == "gemini off":
		online.call("set_on", false)
		say("Gemini is off. Only the offline Qwen words my lines.")
		return
	if low == "gemini forget":
		online.call("forget")
		say("Key removed from this phone.")
		return
	say("Gemini is %s." % ("on" if online.call("live") else "off"), [],
		["gemini key YOUR_KEY: your own key, kept on this phone", "gemini on / gemini off / gemini forget"])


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
	_tap_last_ms = int(now_of.call())
	# (b190, owner: "Cast by clicking on Hexy, shake isn't practical") six taps on Hexy, bottom to top
	var ask: String = "Tap Hexy once for each line: 6 taps, bottom to top."
	if source == "explore":
		ask = "Explore: tap Hexy 6 times. The top trigram gives the direction, the moving lines the distance."
	elif question != "":
		ask = "Hold your question. " + ask
	say(ask, [], ["the coins: when you tap + Hexy's brain now"])


## (b190) One tap on Hexy while casting: one line from the tap's timing and the brain.
var _tap_last_ms: int = 0
func tap_line() -> Dictionary:
	if not casting():
		return {}
	var now: int = int(now_of.call())
	var gap: int = maxi(1, now - _tap_last_ms)
	_tap_last_ms = now
	var c: Dictionary = session.tap(gap, _brain_now(), session.throws.size() * 7919 + now)
	if c.is_empty():
		return c
	print("hexy proof: game_line n=%d v=%d tap_ms=%d brain=%.2f" % [int(c.line), int(c.value), int(c.tap_ms), float(c.brain)])
	var lung: Object = _lung()
	if lung != null and lung.has_method("cast_land"):
		lung.call("cast_land", int(c.line) - 1, int(c.value))
	say(CastScript.cause_text(c))
	if session.done():
		_finish()
	return c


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
	word(" ".join(PackedStringArray(lines.slice(0, mini(3, lines.size())))))
	moves.add({"kind": "cast", "at": Clock.wall_now_ms(), "source": String(session.source), "question": String(session.question),
		"throws": session.throws.duplicate(), "number": int(r.number), "relating_number": int(r.relating_number),
		"moving": (r.moving_lines as Array).duplicate()})
	var m: Object = _model()
	var ro: Object = m.get_meta("reflect_ctl") if m != null and m.has_meta("reflect_ctl") else null
	if ro != null and is_instance_valid(ro) and ro.has_method("take_cast"):
		ro.call("take_cast", session.throws.duplicate())
	last_cast = {"bits": int(r.bits), "relating": int(r.relating), "moving": int(r.moving), "question": String(session.question)}
	if session.source == "goal":
		set_goal(int(r.relating) if int(r.moving) != 0 else int(r.bits))
		var mine: int = hex_now()
		say("Your goal: %d %s." % [KingWen.number(goal), KingWen.name(goal)], [], [goal_text(mine)] if mine >= 0 else [])
	elif explore_next:
		start_explore(int(r.bits), int(r.moving))
	else:
		give_quest(int(r.bits))


# --- quests ----------------------------------------------------------------------------

## The quest from your hexagram now (the rhythm's six lines).
func quest_now() -> void:
	var rh: Variant = _tick().get("rhythm")
	if not (rh is Dictionary) or (rh as Dictionary).get("hex") == null:
		say("Tap Hexy for a cast first: I have no hexagram of yours yet.")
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
	var f: Dictionary = goal_focus(bits)
	if int(f.line) < 0:
		f = focus_of(bits)
	quest = QuestScript.pick_line(bits, int(f.line), peer) if int(f.line) >= 0 else QuestScript.pick(bits, levels, peer)
	_quest_ms = now_of.call()
	_sense = {"moving_s": 0.0, "still_s": 0.0, "steps": 0, "on": 0, "peer_near": false}
	print("hexy proof: game_quest lens=%s check=%s line=%d by=%s" % [String(quest.lens), String(quest.check), int(f.line), String(f.by)])
	var sub: Array = [String(f.why)] if String(f.why) != "" else []
	var hd: Dictionary = hd_chart()
	if not hd.is_empty():
		quest["strategy"] = String(hd.strategy)
		sub.append("As a %s: %s." % [HdChart.TYPE_WORDS[hd.type], String(hd.strategy)])
	if goal >= 0:
		sub.append(goal_text(bits))
	quest_drop = say("Next step: " + String(quest.text), [DONE, SKIP], sub)
	word(String(quest.text))


## (step 4) Local seconds of the day (a test hands its own).
func local_seconds() -> int:
	if clock_of.is_valid():
		return int(clock_of.call())
	return Clock.the().local_seconds_of_day()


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
	if String(quest.get("lens", "")) == "bond":
		return _bond_local_done(tapped)
	var ok: bool = FormsScript.done(quest) if String(quest.get("check", "")) == "pose" else QuestScript.checked(quest, _sense_view())
	if ok or not bool(has_motion.call()):
		return _quest_end("done", ok)
	if tapped:
		say("Not sensed yet. Keep going; I will notice when it is done.")
	return {}


func _quest_end(result: String, sensed: bool) -> Dictionary:
	print("hexy proof: game_quest_end result=%s sensed=%s lens=%s" % [result, str(sensed), String(quest.get("lens", ""))])
	var lv_before: int = ProgressScript.level(xp_now())
	_xp_cache = -1
	moves.add({"kind": "quest", "at": Clock.wall_now_ms(), "lens": String(quest.get("lens", "")), "text": String(quest.get("text", "")),
		"result": result, "sensed": sensed, "hex": int(quest.get("hex", 0)), "to": int(quest.get("to", quest.get("hex", 0))),
		"poses": quest.get("poses", [])})
	_close(quest_drop)
	if result == "done":
		var gain: int = ProgressScript.xp_of({"kind": "quest", "result": result, "sensed": sensed, "lens": String(quest.get("lens", ""))})
		say(("Done, and I felt it." if sensed else "Done.") + (" +%d XP." % gain if gain > 0 else ""))
		var lv_after: int = ProgressScript.level(xp_now())
		if lv_after > lv_before:
			print("hexy proof: game_level_up %d xp=%d" % [lv_after, xp_now()])
			say("Level %d: I grow." % lv_after)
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
	elif not quest.is_empty() and String(quest.get("lens", "")) == "bond":
		# (b190) a step never finishes in the tick it starts
		if not bool(quest.get("mine_done", false)) and now > int(quest.get("given_ms", now)) and bond_checked(quest, _sense_view()):
			_bond_local_done(false)
	elif not quest.is_empty() and QuestScript.checked(quest, _sense_view()):
		_quest_end("done", true)
	_bond_step(now)
	if not explore.is_empty():
		_explore_step()
	if teach_sign >= 0:
		_teach_step(dt)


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
	# (b190) every tap on Hexy while casting throws one line; the first tap starts the cast
	if mode == "casting" and res.get("line") != null:
		if not casting():
			start_cast("tap")
		tap_line()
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
	if low == "form" or low == "forms":
		_board()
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
		say("Tap Hexy for a cast first: a form walks from your hexagram now.")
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


## The sign the camera reads now FOR THIS USER (their own versions first), -1 none.
func sign_now() -> int:
	if sign_of.is_valid():
		return int(sign_of.call())
	var n: PackedFloat32Array = skeleton_now()
	return signs.read(n) if n.size() == 33 * 4 else -1


## The held skeleton now, 33 x (x, y, z, vis), or empty.
func skeleton_now() -> PackedFloat32Array:
	var n: PackedFloat32Array = PackedFloat32Array()
	if pose_of.is_valid():
		n = pose_of.call()
	else:
		var m: Object = _model()
		if m != null and m.has_meta("gesture_skill"):
			var gs: Object = m.get_meta("gesture_skill")
			if gs != null and Clock.now_ms() - int(gs.get("_pose_ms")) <= 500:
				n = gs.get("_pose")
	return n


# --- (b184 a) the 64 sign poses, editable ------------------------------------------------------

## (b204, owner) "signs", "sign N ..." and "form" open the board of the 64 sign poses on Learn.
func _board(sign: int = -1) -> void:
	var m: Object = model_of.call() if model_of.is_valid() else null
	if m != null and is_instance_valid(m):
		(load("res://scripts/integration/model/learn_board.gd") as GDScript).show(m, int(now_of.call()) if now_of.is_valid() else 0, sign)


func _sign_typed(t: String, low: String) -> void:
	if low == "signs":
		_board()
	elif low.begins_with("sign "):
		var p0: PackedStringArray = t.substr(5).strip_edges().split(" ", false)
		_board(int(p0[0]) if not p0.is_empty() and p0[0].is_valid_int() and p0.size() == 1 else -1)
	if low == "signs":
		var mine: Array = []
		for k in signs.own:
			if (signs.own[k] as Dictionary).has("pose"):
				mine.append("%s (%s)" % [String(signs.card(int(k)).name), String(signs.card(int(k)).area)])
		say("64 sign poses. Yours: " + (", ".join(PackedStringArray(mine)) if not mine.is_empty() else "none yet."), [],
			["sign N: see one", "sign N teach: hold your own version 3 times", "sign N name WORD / sign N area feet|knees|hips|chest|arms|head / sign N reset"])
		return
	var parts: PackedStringArray = t.substr(5).strip_edges().split(" ", false)
	if parts.is_empty() or not parts[0].is_valid_int() or int(parts[0]) < 0 or int(parts[0]) > 63:
		say("Write sign and a number 0 to 63, like sign 12.")
		return
	var sg: int = int(parts[0])
	var verb: String = parts[1].to_lower() if parts.size() > 1 else ""
	# (b190, b189 phones: the keyboard autocorrects "area" to "área") the verb is read without accents
	verb = verb.replace("á", "a").replace("â", "a").replace("ã", "a").replace("é", "e").replace("ê", "e")
	var rest: String = " ".join(parts.slice(2)) if parts.size() > 2 else ""
	match verb:
		"teach":
			teach_sign = sg
			_teach_prev = PackedFloat32Array()
			_teach_still_s = 0.0
			_teach_need_move = false
			print("hexy proof: game_sign_teach sign=%d" % sg)
			say("Show me your sign %d: hold it still, 3 times, moving between. Open Live so the camera sees you." % sg)
			return
		"name":
			if rest == "":
				say("Write sign %d name WORD." % sg)
				return
			signs.rename(sg, rest)
		"area":
			if not signs.set_area(sg, rest.to_lower()):
				say("Areas: " + ", ".join(SignPoses.AREAS))
				return
		"reset":
			signs.reset(sg)
	var c: Dictionary = signs.card(sg)
	say("%s: %s. Trains the %s. %s" % [String(c.name), FormsScript.describe(sg), String(c.area),
		"Your own version." if bool(c.own) else "Havata's default."])


func _teach_step(dt: float) -> void:
	var n: PackedFloat32Array = skeleton_now()
	var z: PackedFloat32Array = SignPoses.normalise(n)
	if z.is_empty():
		_teach_still_s = 0.0
		return
	var moved: float = SignPoses.distance(z, Array(_teach_prev)) if _teach_prev.size() == z.size() else INF
	_teach_prev = z
	if _teach_need_move:
		if SignPoses.distance(z, Array(_teach_last_held)) > SIGN_MOVED:
			_teach_need_move = false
		return
	_teach_still_s = _teach_still_s + dt if moved < SIGN_STILL else 0.0
	if _teach_still_s < SIGN_HOLD_S:
		return
	_teach_still_s = 0.0
	_teach_need_move = true
	_teach_last_held = z
	var held: int = int(signs.card(teach_sign).holds) + 1
	var c: Dictionary = signs.hold(teach_sign, n)
	print("hexy proof: game_sign_hold sign=%d n=%d own=%s" % [teach_sign, held, str(c.own)])
	if bool(c.own) and int(c.holds) == 0:
		say("Your sign %d is saved. Forms now use your version." % teach_sign)
		teach_sign = -1
	else:
		say("Held %d of %d. Move, then hold it again." % [held, SignPoses.HOLDS])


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


# --- (step 6) the journal of moves -------------------------------------------------------------

func journal_now() -> void:
	var ls: Array[String] = ProgressScript.journal_lines(moves.rows())
	print("hexy proof: game_journal rows=%d" % ls.size())
	if ls.is_empty():
		say("Your path is empty yet. Type cast or quest to take a first step.")
		return
	say("Your path, newest first:", [], ls)


# --- (step 7) xp and levels --------------------------------------------------------------------

var _xp_cache: int = -1

func xp_now() -> int:
	if _xp_cache < 0:
		_xp_cache = ProgressScript.total_xp(moves.rows())
	return _xp_cache


## The growth phase shown (0..5): the higher of the xp level and the steady-days phase.
func growth_phase(steady_phase: int) -> int:
	return ProgressScript.growth(xp_now(), steady_phase)


# --- (step 9) the best-self goal -----------------------------------------------------------------

func _load_goal() -> void:
	if not FileAccess.file_exists(goal_path):
		return
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(goal_path))
	if v is Dictionary and (v as Dictionary).get("goal") != null:
		goal = int(v.goal) & 63


func set_goal(bits: int) -> void:
	goal = bits & 63 if bits >= 0 else -1
	DirAccess.make_dir_recursive_absolute(goal_path.get_base_dir())
	var f: FileAccess = FileAccess.open(goal_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"goal": goal if goal >= 0 else null}))
		f.close()
	print("hexy proof: game_goal hex=%d" % (KingWen.number(goal) if goal >= 0 else 0))


func goal_text(bits: int) -> String:
	var n: int = ProgressScript.goal_distance(bits, goal)
	if n == 0:
		return "You are on your goal, %d %s." % [KingWen.number(goal), KingWen.name(goal)]
	return "%d lines from your goal, %d %s." % [n, KingWen.number(goal), KingWen.name(goal)]


## The goal's next line to tend (the shortest Q6 path's first step), {line -1} with no goal.
func goal_focus(bits: int) -> Dictionary:
	if goal < 0:
		return {"line": -1, "by": "", "why": ""}
	var ln: int = ProgressScript.goal_line(bits, goal)
	if ln < 0:
		return {"line": -1, "by": "", "why": ""}
	return {"line": ln, "by": "goal", "why": "Toward your goal: tend your %s." % MeridianScript.LEVEL[ln]}


func _goal_typed(arg: String) -> void:
	if arg == "":
		var mine: int = hex_now()
		var head: String = ("Your goal: %d %s. " % [KingWen.number(goal), KingWen.name(goal)]) if goal >= 0 else "No goal yet. "
		var sub: Array = ["goal cast: tap Hexy for it", "goal NUMBER or NAME: one of the 64", "goal clear: no goal"]
		if goal >= 0 and mine >= 0:
			sub.push_front(goal_text(mine))
		say(head + "Pick the hexagram you want to become.", [], sub)
		return
	if arg == "clear":
		set_goal(-1)
		say("Goal cleared.")
		return
	if arg == "cast":
		start_cast("goal")
		return
	var b: int = ProgressScript.parse_goal(arg)
	if b < 0:
		say("I do not know %s. Write a number 1 to 64 or a name, like goal peace." % arg)
		return
	set_goal(b)
	var mine2: int = hex_now()
	say("Goal set: %d %s." % [KingWen.number(b), KingWen.name(b)], [], [goal_text(mine2)] if mine2 >= 0 else [])


# --- (step 8) the friend shared quest --------------------------------------------------------------

func _mesh() -> Object:
	if mesh_of.is_valid():
		return mesh_of.call()
	var r: Object = _ring()
	return r.get("mesh") if r != null else null


func bond_checked(q: Dictionary, s: Dictionary) -> bool:
	if not bool(s.get("peer_near", false)):
		return false
	match String(q.get("check", "")):
		"walk_near": return int(s.get("steps", 0)) >= int(q.get("steps", 70))
		"motion_near": return float(s.get("moving_s", 0.0)) >= float(q.get("need_s", 10))
	return true


func _bond_step(now: int) -> void:
	var me: Object = _mesh()
	if me == null or not me.has_method("send_wallet"):
		return
	if me != _mesh_bound and me.has_signal("wallet_heard"):
		_mesh_bound = me
		me.connect("wallet_heard", bond_hear)
	var mine: int = hex_now()
	var fr: Dictionary = GoalBearing.friend(_tick())
	if mine < 0 or fr.is_empty():
		return
	var id: String = String(fr.id)
	if now - int(_bond_sent.get(id, -BOND_RESEND_MS)) < BOND_RESEND_MS:
		return
	if bool(me.call("send_wallet", id, {"m": BOND_M, "hex": mine})):
		_bond_sent[id] = now
		print("hexy proof: game_bond_sent hex=%d" % mine)


func _my_id() -> String:
	var me: Object = _mesh()
	return String(me.call("my_id")) if me != null and me.has_method("my_id") else ""


## A message from a linked Hexy: its hexagram (offer the shared quest) or its done.
func bond_hear(peer: String, msg: Dictionary) -> void:
	var m: String = String(msg.get("m", ""))
	if m == BOND_M and (msg.get("hex") is int or msg.get("hex") is float):
		bond_heard[peer] = int(msg.hex) & 63
		var mine: int = hex_now()
		if mine < 0 or (String(quest.get("lens", "")) == "bond" and String(quest.get("peer", "")) == peer):
			return
		if _bond_paid_has(_bond_key(peer)):
			return
		var rel: Dictionary = RelationScript.relate(_my_id(), mine, peer, int(msg.hex))
		if String(rel.pair_id) == "":
			return
		var fr: Dictionary = GoalBearing.friend(_tick())
		var q: Dictionary = ProgressScript.bond_quest(int(rel.changing_mask), String(fr.get("name", "your friend")))
		q["peer"] = peer
		q["pair"] = String(rel.pair_id)
		q["hex"] = mine
		q["to"] = int(msg.hex) & 63
		q["given_ms"] = int(now_of.call())
		print("hexy proof: game_bond_quest kind=%s line=%d mask=%d" % [String(q.bond), int(q.line), int(rel.changing_mask)])
		_give(q)
		# answer at once so the other phone offers the same quest
		var me: Object = _mesh()
		if me != null:
			me.call("send_wallet", peer, {"m": BOND_M, "hex": mine})
			_bond_sent[peer] = int(now_of.call())
	elif m == BOND_DONE_M and String(quest.get("lens", "")) == "bond" and String(msg.get("pair", "")) == String(quest.get("pair", "")):
		quest["peer_done"] = true
		print("hexy proof: game_bond_peer_done")
		if bool(quest.get("mine_done", false)):
			_bond_paid_set(_bond_key(peer))
			_quest_end("done", true)


func _bond_local_done(tapped: bool) -> Dictionary:
	if not bond_checked(quest, _sense_view()) and bool(has_motion.call()):
		if tapped:
			say("Not sensed yet: both of you, together, near.")
		return {}
	if not bool(quest.get("mine_done", false)):
		quest["mine_done"] = true
		var me: Object = _mesh()
		if me != null:
			me.call("send_wallet", String(quest.peer), {"m": BOND_DONE_M, "pair": String(quest.pair)})
		print("hexy proof: game_bond_mine_done")
	if bool(quest.get("peer_done", false)):
		_bond_paid_set(_bond_key(String(quest.get("peer", ""))))
		return _quest_end("done", true)
	if tapped:
		say("Done here. Waiting for your friend's phone to feel it too.")
	return {}


# --- (b184 c) the full Human Design profile -----------------------------------------------------

## The chart of the stamped birth ({} with none), computed once per birth.
func hd_chart() -> Dictionary:
	var fig: Variant = null
	if figure_of.is_valid():
		fig = figure_of.call()
	else:
		var r: Object = _ring()
		var tt: Object = r.get("tick_time") if r != null else null
		fig = tt.call("birth_figure") if tt != null and tt.has_method("birth_figure") else null
	if not (fig is Dictionary) or not (fig as Dictionary).has("design") or is_nan(float(fig.design.get("jd", NAN))):
		return {}
	if int(fig.get("birth_unix", -1)) != _hd_unix:
		_hd = HdChart.chart(fig)
		_hd_unix = int(fig.get("birth_unix", -1))
	return _hd


func profile_now() -> void:
	var c: Dictionary = hd_chart()
	if c.is_empty():
		say("Tell me your birth first: date, time and city in one line, like 1985-03-14 07:30 Lisbon.")
		return
	var ls: Array[String] = HdChart.lines(c)
	print("hexy proof: game_profile type=%s authority=%s centres=%d" % [String(c.type), String(c.authority), (c.centres as Array).size()])
	say(ls[0], [], ls.slice(1) + ["Computed on this phone; the birth never leaves it."])
