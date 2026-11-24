extends RefCounted
## (b204, owner) LEARN > BODY: THE BOARD OF THE 64 SIGN POSES. Body opens the board (sign_board.gd:
## 8 x 8, upper trigram rows, lower trigram columns, King Wen order); a learned pose is bright, one
## not yet learned dim; no words on it. The gesture remote's map stays one chip away ("gestures").
##   practise  a tap on a cell: the body sense on, the live skeleton drawn in the cube, each limb lit
##             when its line matches the sign, a hold ring that fills over the 1 s of stillness
##             (static_pose.gd), three round dots. A caught hold teaches the user's own version
##             (sign_poses.gd hold: three holds make it theirs); it matches when Havata's joint lines
##             or the user's version read the sign.
##   form      "form" then tap poses in order (the cells joined like a path), "save" then the name
##             typed in the chat (hexy_game's form store); "run" gives the form as the game's quest
##             (forms.gd quest_of: the camera checks each stance in order; XP at its end).
## Proof lines: learn_board view=<board|practise|form> / learn_board_tap sign=<s> /
## learn_board_hold sign=<s> n=<k> matched=<bool> / learn_board_form saved=<name> poses=<n>.

const SignBoard = preload("res://scripts/logic/body/sign_board.gd")
const StaticPose = preload("res://scripts/logic/body/static_pose.gd")
const SignPoses = preload("res://scripts/logic/body/sign_poses.gd")
const HavataSign = preload("res://scripts/logic/body/havata_sign.gd")
const FormsScript = preload("res://scripts/logic/q6/forms.gd")
const GestureSkill = preload("res://scripts/integration/gesture_skill.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const KingWen = preload("res://scripts/logic/q6/king_wen.gd")

const ROUNDS: int = 3
const FRESH_MS: int = 500


static func open(m: Object) -> bool:
	return m.get("state") != null and int(m.get("state")) == 4 and String(m.get_meta("learn_slot_open", "")) == "body" \
		and String(m.get_meta("learn_body_view", "board")) == "board"


static func signs_of(m: Object) -> RefCounted:
	var g: Object = m.get_meta("hexy_game") if m.has_meta("hexy_game") else null
	if g != null and is_instance_valid(g) and g.get("signs") != null:
		return g.get("signs")
	if not m.has_meta("learn_board_signs"):
		m.set_meta("learn_board_signs", SignPoses.new())
	return m.get_meta("learn_board_signs")


static func practice(m: Object) -> Dictionary:
	return m.get_meta("learn_board_practice", {}) if m.has_meta("learn_board_practice") else {}


static func form(m: Object) -> Array:
	return m.get_meta("learn_board_form", []) if m.has_meta("learn_board_form") else []


static func building(m: Object) -> bool:
	return bool(m.get_meta("learn_board_building", false))


## Open the board on Learn (chat "signs", "sign N", "form" come here too).
static func show(m: Object, now_ms: int, sign: int = -1) -> void:
	if m.get("state") != null and int(m.get("state")) != 4 and m.has_method("go"):
		m.go(4, now_ms)
	m.set_meta("learn_slot_open", "body")
	m.set_meta("learn_body_view", "board")
	ProofScript.raw("learn_board view=board")
	if sign >= 0:
		start(m, sign & 63, now_ms)


static func start(m: Object, sign: int, now_ms: int) -> void:
	var h: RefCounted = StaticPose.new()
	m.set_meta("learn_board_holder", h)
	m.set_meta("learn_board_practice", {"sign": sign, "phase": "away", "hold": 0.0, "caught": 0, "rounds": ROUNDS,
		"limbs": [-1, -1, -1, -1, -1, -1], "matched": 0, "skeleton": [], "since": now_ms})
	ProofScript.raw("learn_board view=practise sign=%d" % sign)


static func stop(m: Object) -> void:
	m.set_meta("learn_board_practice", {})
	m.set_meta("learn_board_holder", null)


static func view(m: Object) -> Dictionary:
	if not open(m):
		return {}
	var signs: RefCounted = signs_of(m)
	var cells: Array = []
	for c: Dictionary in SignBoard.cells():
		var d: Dictionary = c.duplicate()
		d["learned"] = bool(signs.card(int(c.sign)).own)
		d["figure"] = SignBoard.figure(int(c.sign))
		cells.append(d)
	var pr: Dictionary = practice(m).duplicate()
	if not pr.is_empty():
		pr["figure"] = SignBoard.figure(int(pr.sign))
	var path: Array = []
	for s: Variant in form(m):
		var at: Vector2i = SignBoard.cell_of(int(s))
		path.append([at.y, at.x])
	return {"cells": cells, "form": form(m), "path": path, "building": building(m), "practice": pr}


static func tap(m: Object, a: Dictionary, now_ms: int) -> void:
	match String(a.get("set", "")):
		"":
			var s: int = int(a.get("sign", -1))
			if s < 0 or s > 63:
				return
			ProofScript.raw("learn_board_tap sign=%d building=%s" % [s, str(building(m)).to_lower()])
			if building(m):
				var f: Array = form(m)
				if f.is_empty() or int(f[-1]) != s:
					f.append(s)
				m.set_meta("learn_board_form", f.slice(0, FormsScript.MAX_POSES))
				return
			start(m, s, now_ms)
		"back":
			if not practice(m).is_empty():
				stop(m)
			elif building(m):
				m.set_meta("learn_board_building", false)
				m.set_meta("learn_board_form", [])
			else:
				m.set_meta("learn_slot_open", "")
		"gestures":
			stop(m)
			m.set_meta("learn_body_view", "gestures")
		"form":
			stop(m)
			m.set_meta("learn_board_building", true)
			m.set_meta("learn_board_form", [])
			ProofScript.raw("learn_board view=form")
		"clear":
			m.set_meta("learn_board_form", [])
		"save":
			if form(m).size() < FormsScript.MIN_POSES:
				m.say("A form needs %d poses." % FormsScript.MIN_POSES, now_ms)
				return
			m.set_meta("learn_form_naming", form(m).duplicate())
			m.say("Name your form:", now_ms)
		"run":
			run(m, String(a.get("name", "")), now_ms)


## The line typed while a form waits for its name: saved in the game's form store.
static func name_typed(m: Object, t: String, now_ms: int) -> bool:
	var poses: Variant = m.get_meta("learn_form_naming", null) if m.has_meta("learn_form_naming") else null
	if not (poses is Array) or (poses as Array).is_empty():
		return false
	m.set_meta("learn_form_naming", null)
	var name: String = t.strip_edges().to_lower().left(20)
	if name == "":
		return false
	var g: Object = m.get_meta("hexy_game") if m.has_meta("hexy_game") else null
	var store: RefCounted = g.get("forms") if g != null and is_instance_valid(g) else FormsScript.FormStore.new()
	store.save(name, poses)
	m.set_meta("learn_board_saved", name)
	m.set_meta("learn_board_building", false)
	ProofScript.raw("learn_board_form saved=%s poses=%d" % [name.replace(" ", "_"), (poses as Array).size()])
	m.say("Form %s saved: %d poses." % [name, (poses as Array).size()], now_ms)
	return true


## The form challenge: the game's form quest over the saved poses (XP at its end).
static func run(m: Object, name: String, now_ms: int) -> void:
	var g: Object = m.get_meta("hexy_game") if m.has_meta("hexy_game") else null
	var key: String = name if name != "" else String(m.get_meta("learn_board_saved", ""))
	if g == null or not is_instance_valid(g) or key == "":
		m.say("Save a form first.", now_ms)
		return
	var all: Dictionary = g.get("forms").all()
	if not all.has(key):
		m.say("No form named %s." % key, now_ms)
		return
	var ps: Array = all[key]
	g.call("_give", FormsScript.quest_of(ps, int(ps[0]), int(ps[-1]), key))
	m.set_meta("learn_board_form", ps.duplicate())
	ProofScript.raw("learn_board_form run=%s poses=%d" % [key.replace(" ", "_"), ps.size()])


## Whether the body sense should be on for the board (practise or a form running).
static func wants_body(m: Object) -> bool:
	if int(m.state) != 4:
		return false
	if not practice(m).is_empty():
		return true
	var g: Object = m.get_meta("hexy_game") if m.has_meta("hexy_game") else null
	return g != null and is_instance_valid(g) and String((g.get("quest") as Dictionary).get("check", "")) == "pose"


## One tick: the newest skeleton through the hold; a caught hold teaches the sign.
static func step(m: Object, now_ms: int) -> void:
	var p: Dictionary = practice(m)
	if p.is_empty():
		return
	if not open(m):
		stop(m)
		return
	var gs: RefCounted = GestureSkill.of(m)
	var n: PackedFloat32Array = gs.get("_pose") if now_ms - int(gs.get("_pose_ms")) <= FRESH_MS else PackedFloat32Array()
	feed(m, n, now_ms)


## The hold fed one frame (tests call it with their own frames).
static func feed(m: Object, n: PackedFloat32Array, now_ms: int) -> Dictionary:
	var p: Dictionary = practice(m)
	if p.is_empty():
		return {}
	var h: RefCounted = m.get_meta("learn_board_holder", null)
	if h == null:
		h = StaticPose.new()
		m.set_meta("learn_board_holder", h)
	var sign: int = int(p.sign)
	var r: Dictionary = h.feed(n, now_ms)
	p["phase"] = String(r.phase)
	p["hold"] = float(r.hold)
	if StaticPose.in_view(n):
		p["limbs"] = SignBoard.limbs(HavataSign.lines(n).lines, sign)
		p["skeleton"] = Array(SignPoses.normalise(n))
	else:
		p["limbs"] = [-1, -1, -1, -1, -1, -1]
		p["skeleton"] = []
	if String(r.phase) == "caught":
		var pose: PackedFloat32Array = r.pose
		var signs: RefCounted = signs_of(m)
		var matched: bool = int(HavataSign.lines(pose).mask) == sign or signs.read(pose) == sign
		signs.hold(sign, pose)
		p["caught"] = int(p.caught) + 1
		p["matched"] = int(p.get("matched", 0)) + (1 if matched else 0)
		ProofScript.raw("learn_board_hold sign=%d n=%d matched=%s" % [sign, int(p.caught), str(matched).to_lower()])
		if int(p.caught) >= ROUNDS:
			p["phase"] = "learned"
	m.set_meta("learn_board_practice", p)
	return p


## The chat line and chips while the board is open.
static func guide(m: Object) -> Dictionary:
	var back: Dictionary = {"label": "back", "taps": [{"do": "learn_board", "set": "back"}]}
	var p: Dictionary = practice(m)
	if not p.is_empty():
		return {"face": "learn", "phase": "board_practise", "text": "Pose %d · hold it still" % KingWen.number(int(p.sign)), "chips": [back]}
	if building(m):
		var chips: Array = []
		if form(m).size() >= FormsScript.MIN_POSES:
			chips.append({"label": "save", "taps": [{"do": "learn_board", "set": "save"}]})
		chips.append({"label": "clear", "taps": [{"do": "learn_board", "set": "clear"}]})
		chips.append(back)
		return {"face": "learn", "phase": "board_form", "text": "Tap poses in order · %d" % form(m).size(), "chips": chips}
	var cs: Array = [{"label": "form", "taps": [{"do": "learn_board", "set": "form"}]}]
	if String(m.get_meta("learn_board_saved", "")) != "":
		cs.append({"label": "run", "taps": [{"do": "learn_board", "set": "run"}]})
	cs.append({"label": "gestures", "taps": [{"do": "learn_board", "set": "gestures"}]})
	cs.append(back)
	return {"face": "learn", "phase": "board", "text": "Tap a pose to practise it", "chips": cs}
