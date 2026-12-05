extends RefCounted
## (b205b, mock v7) TEACH AND LEARN ON THE RING. Loaded lazily (screen_model, live, live_glass):
## off the first frame. No menu inside the cube: the disc is the practice, the ring cells
## (hex_ring.gd) are the choices.
##   TEACH (Hexy teaches you)  the disc: the gold target (the stance of the journey's step, or a
##       sign) and your white ghost in ONE frame (practice_match.gd: hips centred, shoulder-hip
##       span, mirrored as Live); a hold ring fills while you match it (practice_match HOLD_MS). A match finishes the step: the game's quest end (moves journal + XP), the step
##       done for Reflect, one line. The ring: the phase's steps, the vision skills, form, sign.
##   LEARN (you teach Hexy)    the disc: the capture ring with ROUNDS ticks and your mirror. The
##       ring: what Hexy learned (own moves, signs, sense triggers) and one empty "+" that starts
##       a capture (learn_board.gd: three holds make a sign yours). Each thing learned fills a
##       cell and grows Hexy (meta learned_count, hex_ring.gd hexy_len).
## Proof lines: practice_pick face=.. id=.. / practice_done hex=.. / practice_learned sign=..

const Journey = preload("res://scripts/logic/q6/journey.gd")
const JourneyData = preload("res://scripts/integration/journey_data.gd")
const KingWen = preload("res://scripts/logic/q6/king_wen.gd")
const HavataSign = preload("res://scripts/logic/body/havata_sign.gd")
const SignBoard = preload("res://scripts/logic/body/sign_board.gd")
const RemoteMap = preload("res://scripts/logic/body/remote_map.gd")
const Commands = preload("res://scripts/logic/body/commands.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const LEARN_BOARD: String = "res://scripts/integration/model/learn_board.gd"
const TEACH_MODEL: String = "res://scripts/integration/model/teach.gd"
const GESTURE_SKILL: String = "res://scripts/integration/gesture_skill.gd"
const LEARN_SLOTS: String = "res://scripts/integration/model/learn_slots.gd"
const SENSE_WORDS: String = "res://ui/sense_glyph.gd"
const SKILL: String = "skill:"
## "+" asks what to teach; each chip answers it: a sign (3 holds), a move or a pose of your own
## (gesture_skill.gd rounds), a sense (learn_slots.gd: the sense's slot, teach / rules / practise).
const ASK: PackedStringArray = ["sign", "move", "pose", "sense"]
const SENSES: PackedStringArray = ["motion", "light", "mic", "baro", "loc", "near"]

const TEACH: int = 3
const LEARN: int = 4
const HOLD_S: float = 2.0
const FRESH_MS: int = 500
const STEPS_SHOWN: int = 5
const VISION: PackedStringArray = ["look", "find", "person", "motion", "loom", "room"]
const PLUS: String = "+"
## The first look at a face: every practice id starts here.
const STEP: String = "step:"
const SIGN: String = "sign:"


static func _state(m: Object) -> int:
	return int(m.get("state")) if m.get("state") != null else 0


static func _now(m: Object) -> int:
	var t: Variant = m.get("_now_ms")
	return int(t) if t != null else 0


static func _game(m: Object) -> Object:
	var g: Object = m.get_meta("hexy_game") if m.has_meta("hexy_game") else null
	return g if g != null and is_instance_valid(g) else null


# ── the journey ──────────────────────────────────────────────────────────────

## The King Wen numbers of the steps done (Teach's matches), oldest first.
static func done_hexes(m: Object) -> Array:
	return (m.get_meta("journey_done", []) as Array).duplicate() if m.has_meta("journey_done") else []


static func _hour(m: Object) -> int:
	var h: Variant = m.get_meta("journey_hour") if m.has_meta("journey_hour") else null
	return int(h) if h != null else int(Clock.the().local_seconds_of_day()) / 3600


## The steps of the phase the clock is in now ([] with no journey file).
static func phase_steps(m: Object) -> Array:
	if not JourneyData.read_once():
		return []
	var ph: int = Journey.phase_of_hour(_hour(m))
	return Journey.steps().filter(func(s): return int(s.get("phase", 0)) == ph)


## The journey's next step: the phase's first not done, else the next phase's ({} none).
static func next_step(m: Object) -> Dictionary:
	if not JourneyData.read_once():
		return {}
	var done: Array = done_hexes(m)
	var all: Array = Journey.steps()
	var ph: int = Journey.phase_of_hour(_hour(m))
	for k in range(Journey.PHASES):
		var p: int = posmod(ph - 1 + k, Journey.PHASES) + 1
		for s: Dictionary in all:
			if int(s.get("phase", 0)) == p and not done.has(int(s.get("hex", 0))):
				return s
	return {}


# ── TEACH ────────────────────────────────────────────────────────────────────

## The practice in hand: the pick, else the journey's next step.
static func teach_pick(m: Object) -> String:
	var p: String = String(m.get_meta("teach7_pick", ""))
	if p != "":
		return p
	var s: Dictionary = next_step(m)
	return STEP + str(int(s.hex)) if not s.is_empty() else SIGN + str(_next_sign(m))


## The stance (Havata sign bits) of a practice id, -1 when it is no stance.
static func stance_of(id: String) -> int:
	if id.begins_with(STEP):
		return KingWen.bits_of(int(id.trim_prefix(STEP)))
	if id.begins_with(SIGN):
		return int(id.trim_prefix(SIGN)) & 63
	return -1


static func _signs(m: Object) -> RefCounted:
	return load(LEARN_BOARD).signs_of(m)


## The first sign (King Wen order) not yet yours.
static func _next_sign(m: Object) -> int:
	var own: Dictionary = _signs(m).get("own")
	for n in range(1, 65):
		var b: int = KingWen.bits_of(n)
		if not own.has(str(b)):
			return b
	return KingWen.bits_of(1)


static func teach_cells(m: Object) -> Array:
	var pick: String = teach_pick(m)
	var done: Array = done_hexes(m)
	var out: Array = []
	var steps: Array = phase_steps(m)
	for s: Dictionary in steps.slice(0, STEPS_SHOWN):
		var id: String = STEP + str(int(s.hex))
		out.append({"id": id, "word": str(int(s.hex)), "gold": id == pick, "fill": done.has(int(s.hex)) or id == pick})
	if pick.begins_with(STEP) and not out.any(func(c): return String(c.id) == pick):
		out.push_front({"id": pick, "word": pick.trim_prefix(STEP), "gold": true, "fill": true})
	for row: Dictionary in _skill_rows(m):
		var kid: String = SKILL + String(load(TEACH_MODEL).cell_key(row))
		out.append({"id": kid, "word": String(row.get("name", "")).left(6), "gold": kid == pick,
			"fill": not bool(row.get("offer", false)) and row.get("available", true) != false})
	var sid: String = pick if pick.begins_with(SIGN) else SIGN + str(_next_sign(m))
	out.append({"id": sid, "word": "sign", "gold": pick == sid, "fill": pick == sid})
	out.append({"id": "form", "word": "form", "gold": pick == "form", "fill": pick == "form"})
	for v: String in VISION:
		out.append({"id": v, "word": v, "gold": pick == v, "fill": pick == v})
	return out


## An offer picked on the ring and asked for (its confirm is Teach's own line).
static func _offer_pending(m: Object) -> Dictionary:
	var key: String = String(m.get_meta("teach_pick", ""))
	if key == "" or not String(m.get_meta("teach7_pick", "")).begins_with(SKILL):
		return {}
	for row: Dictionary in _skill_rows(m):
		if bool(row.get("offer", false)) and String(load(TEACH_MODEL).cell_key(row)) == key:
			return row
	return {}


## Teach's recorded skills and the skills a Hexy near offers (teach.gd view cells).
static func _skill_rows(m: Object) -> Array:
	if not m.has_method("_list"):
		return []
	return (load(TEACH_MODEL).view(m) as Dictionary).get("cells", [])


static func _holder(m: Object) -> Dictionary:
	return m.get_meta("teach7", {}) if m.has_meta("teach7") else {}


## (b205b2) Teach's match: practice_match.gd (lazy). PROOF_MS apart, its proof line.
const MATCH: String = "res://scripts/logic/body/practice_match.gd"
const PROOF_MS: int = 1000


## One frame of the body (tests feed their own; frame_ms < 0: this call is a new frame): the
## match scored on it, the hold moved on by dt. A stale or empty frame only moves the hold.
static func teach_feed(m: Object, n: PackedFloat32Array, dt: float, now_ms: int, frame_ms: int = -1) -> Dictionary:
	var PM: GDScript = load(MATCH)
	var id: String = teach_pick(m)
	var sign: int = stance_of(id)
	var h: Dictionary = _holder(m)
	if String(h.get("id", "")) != id or not h.has("hold_ms"):
		# (s205b) after a step finished, its target waits for the pose to leave it (REST)
		var prev: int = int(m.get_meta("teach7_prev", -1))
		m.set_meta("teach7_prev", -1)
		h = PM.fresh(id, prev if sign >= 0 else -1, now_ms)
	if sign < 0:
		m.set_meta("teach7", h)
		return h
	var fm: int = now_ms if frame_ms < 0 else frame_ms
	if n.size() == 33 * 4 and fm != int(h.frame_ms):
		var rd: int = _signs(m).read(n)
		PM.frame(h, n, fm, sign, now_ms, rd == sign, int(h.prev) >= 0 and rd == int(h.prev))
	var full: bool = PM.advance(h, now_ms, dt)
	m.set_meta("teach7", h)
	if now_ms - int(m.get_meta("teach7_proof_ms", -1000000)) >= PROOF_MS:
		m.set_meta("teach7_proof_ms", now_ms)
		ProofScript.raw(PM.proof(h))
	if full:
		_teach_done(m, id, sign, now_ms)
	return h


## (b205b2) Teach's stance at the camera's rate (live_glass.gd, each frame; the model's tick is
## 1 Hz): the newest pose fed when it is new, the hold moved on. True when the drawing changed.
static func frame_step(m: Object, now_ms: int) -> bool:
	if _state(m) != TEACH or not bool(m.get_meta("teach7_live", false)):
		m.set_meta("practice_frame_ms", -1)
		return false
	var last: int = int(m.get_meta("practice_frame_ms", -1))
	m.set_meta("practice_frame_ms", now_ms)
	if last < 0:
		return false
	var gs: RefCounted = load(GESTURE_SKILL).of(m)
	var pm: int = int(gs.get("_pose_ms")) if gs != null else -1
	var p: PackedFloat32Array = gs.get("_pose") if gs != null and now_ms - pm <= 3000 else PackedFloat32Array()
	var before: Dictionary = _holder(m)
	var was: Array = [int(before.get("frame_ms", -2)), snappedf(float(before.get("hold", 0.0)), 0.02), String(before.get("id", ""))]
	var h: Dictionary = teach_feed(m, p, clampf(float(now_ms - last) / 1000.0, 0.0, 0.25), now_ms, pm)
	return [int(h.get("frame_ms", -2)), snappedf(float(h.get("hold", 0.0)), 0.02), String(h.get("id", ""))] != was


static func _teach_done(m: Object, id: String, sign: int, now_ms: int) -> void:
	m.set_meta("teach7", {})
	m.set_meta("teach7_pick", "")
	m.set_meta("teach7_prev", sign)
	var num: int = KingWen.number(sign)
	var title: String = KingWen.name(sign)
	if id.begins_with(STEP):
		var d: Array = done_hexes(m)
		if not d.has(num):
			d.append(num)
		m.set_meta("journey_done", d)
		var st: Dictionary = Journey.step_by_hex(num)
		title = String(st.get("title", title))
	ProofScript.raw("practice_done hex=%d id=%s" % [num, id])
	var g: Object = _game(m)
	if g != null:
		g.set("quest", {"lens": "teach", "text": "%d %s" % [num, title], "hex": sign, "check": "pose"})
		g.call("_quest_end", "done", true)
	else:
		m.call("say", "%d %s: done." % [num, title], now_ms)


static func teach_view(m: Object) -> Dictionary:
	var run: Dictionary = m.call("_dict", "teach") if m.has_method("_dict") else {}
	if not run.is_empty():
		return {"id": SKILL + String(run.get("skill", "")), "practice_skill": String(run.get("skill", "")),
			"hold": clampf(float(run.get("held_s", 0.0)) / HOLD_S, 0.0, 1.0), "skeleton": _pose(m)}
	var id: String = teach_pick(m)
	var sign: int = stance_of(id)
	if sign < 0:
		if VISION.has(id) or id == "form":
			return {"id": id, "skill": id}
		return {"id": id, "practice_skill": id.trim_prefix(SKILL), "hold": 0.0, "skeleton": _pose(m)}
	var h: Dictionary = _holder(m)
	var PM: GDScript = load(MATCH)
	var pts: Array = []
	var pose: PackedFloat32Array = h.get("pose", PackedFloat32Array())
	if pose.size() == 33 * 4 and _now(m) - int(h.get("frame_ms", -1000000)) <= PM.LOST_MS:
		var t: Array = PM.torso(pose)
		pts = PM.points(pose, t if not t.is_empty() else h.get("torso", []))
	return {"id": id, "sign": sign, "figure": PM.placed(SignBoard.figure(sign), PM.halves(pts)),
		"hold": float(h.get("hold", 0.0)), "lines": h.get("lines", []), "skeleton": _pose(m), "ghost": pts}


static func teach_line(m: Object) -> String:
	var id: String = teach_pick(m)
	var sign: int = stance_of(id)
	if sign >= 0:
		var num: int = KingWen.number(sign)
		var st: Dictionary = Journey.step_by_hex(num) if id.begins_with(STEP) else {}
		return "%d %s. Match me, hold." % [num, String(st.get("title", KingWen.name(sign)))]
	if id == "form":
		return "A form: your poses in order. Make one on Learn."
	if id.begins_with(SKILL):
		return "%s: tap it to practise." % id.trim_prefix(SKILL).trim_prefix("|")
	return "%s: point the camera." % id.capitalize()


# ── LEARN ────────────────────────────────────────────────────────────────────

static func learned(m: Object) -> Array:
	var out: Array = []
	for cid: String in RemoteMap.customs():
		out.append({"id": cid, "word": RemoteMap.word(cid)})
	var own: Dictionary = _signs(m).get("own")
	for k: String in own:
		out.append({"id": SIGN + k, "word": str(KingWen.number(int(k)))})
	for fid: String in Commands.found_ids():
		if fid.begins_with(Commands.SENSE_PREFIX):
			out.append({"id": fid, "word": Commands.word(fid)})
	return out


static func learn_count(m: Object) -> int:
	m.set_meta("learned_count", learned(m).size())
	return int(m.get_meta("learned_count"))


static func learn_cells(m: Object) -> Array:
	var out: Array = []
	for c: Dictionary in learned(m):
		out.append({"id": String(c.id), "word": String(c.word), "gold": false, "fill": true})
	out.append({"id": PLUS, "word": PLUS, "gold": true, "fill": false})
	m.set_meta("learned_count", out.size() - 1)
	return out


static func learn_view(m: Object) -> Dictionary:
	var p: Dictionary = load(LEARN_BOARD).practice(m)
	var out: Dictionary = {"skeleton": _pose(m), "rounds": 3, "caught": 0, "hold": 0.0}
	if not p.is_empty():
		out["sign"] = int(p.sign)
		out["caught"] = int(p.get("caught", 0))
		out["rounds"] = int(p.get("rounds", 3))
		out["hold"] = float(p.get("hold", 0.0))
	return out


static func learn_guide(m: Object) -> Dictionary:
	var ask: String = String(m.get_meta("learn7_ask", ""))
	var chips: Array = []
	if ask == "what":
		for w: String in ASK:
			chips.append({"label": w, "taps": [{"do": "practice_ask", "v": w}]})
		return {"face": "learn", "phase": "ask", "text": "What will you teach me?", "chips": chips}
	if ask == "sense":
		for sid: String in SENSES:
			chips.append({"label": String(load(SENSE_WORDS).word(sid)), "taps": [{"do": "learn_slot", "id": sid}]})
		return {"face": "learn", "phase": "ask_sense", "text": "Which sense?", "chips": chips}
	return {"face": "learn", "phase": "capture", "text": learn_line(m), "chips": []}


static func learn_line(m: Object) -> String:
	var p: Dictionary = load(LEARN_BOARD).practice(m)
	if p.is_empty():
		return "Tap + and show me something new."
	return "Your sign %d. Hold it still: %d of %d" % [KingWen.number(int(p.sign)), int(p.get("caught", 0)), int(p.get("rounds", 3))]


static func _learn_step(m: Object, now_ms: int) -> void:
	var LB: GDScript = load(LEARN_BOARD)
	var p: Dictionary = LB.practice(m)
	if p.is_empty() or String(p.get("phase", "")) != "learned":
		return
	LB.stop(m)
	ProofScript.raw("practice_learned sign=%d" % int(p.sign))
	m.call("say", "Sign %d is yours: I grow." % KingWen.number(int(p.sign)), now_ms)


# ── both ─────────────────────────────────────────────────────────────────────

## Whether the face is on its v7 practice: no older flow open (Teach's recorded-skill practice or
## card; Learn's slots, a recording, a new gesture's rounds, the board's form).
static func idle(m: Object) -> bool:
	if m.has_method("sense_card_view") and not (m.call("sense_card_view") as Dictionary).is_empty():
		return false
	match _state(m):
		TEACH:
			return m.has_method("_dict") and (m.call("_dict", "teach") as Dictionary).is_empty() 				and String(m.get_meta("teach_skill_open", "")) == "" and _offer_pending(m).is_empty()
		LEARN:
			var slot: String = String(m.get_meta("learn_slot_open", ""))
			if slot != "" and not (slot == "body" and String(m.get_meta("learn_body_view", "board")) == "board"):
				return false
			if bool(m.get_meta("learn_board_building", false)):
				return false
			var st: String = String((m.call("_dict", "learn") as Dictionary).get("state", "")) if m.has_method("_dict") else ""
			if st in ["recording", "paused", "finished"]:
				return false
			var gs: RefCounted = load(GESTURE_SKILL).of(m)
			return gs == null or not gs.has_method("learning") or not bool(gs.call("learning"))
	return false


## The newest mirror (33 x 4 normalized), [] when stale.
static func _pose(m: Object) -> Array:
	var gs: RefCounted = load(GESTURE_SKILL).of(m)
	if gs == null or _now(m) - int(gs.get("_pose_ms")) > FRESH_MS:
		return []
	return Array(gs.get("_pose"))


## Whether the body sense is wanted: Learn's mirror, Teach's stance.
static func wants_body(m: Object) -> bool:
	if not idle(m):
		return false
	match _state(m):
		LEARN:
			return true
		TEACH:
			return stance_of(teach_pick(m)) >= 0 and not _own_camera(m)
	return false


## (b205b fix) Teach's own camera (the centre's switch, a vision skill's pipe) holds the lens.
static func _own_camera(m: Object) -> bool:
	if bool(m.get_meta("teach_cam", false)):
		return true
	var p: Dictionary = load(TEACH_MODEL).pipes_for(String(m.get_meta("teach_active", "")))
	return bool(p.camera) or bool(p.ar)


static func cells(m: Object) -> Array:
	match _state(m):
		TEACH:
			return teach_cells(m)
		LEARN:
			return learn_cells(m)
	return []


static func view(m: Object) -> Dictionary:
	match _state(m):
		TEACH:
			return teach_view(m)
		LEARN:
			return learn_view(m)
	return {}


## The one chat line, no chips.
static func guide(m: Object) -> Dictionary:
	if not idle(m):
		return {}
	match _state(m):
		TEACH:
			return {"face": "teach", "phase": "practice", "text": teach_line(m), "chips": []}
		LEARN:
			return learn_guide(m)
	return {}


static func step(m: Object, now_ms: int) -> void:
	var last: int = int(m.get_meta("practice_ms", now_ms))
	m.set_meta("practice_ms", now_ms)
	match _state(m):
		TEACH:
			# (b205b2) this tick is 1 Hz: it only says whether the stance runs; live_glass.gd
			# frame_step feeds the match at the camera's rate (here too, for a shell without it)
			m.set_meta("teach7_live", wants_body(m))
			if int(m.get_meta("practice_frame_ms", -1)) < 0 or now_ms - int(m.get_meta("practice_frame_ms", -1)) > 1500:
				m.set_meta("practice_frame_ms", last)
				frame_step(m, now_ms)
		LEARN:
			if String(m.get_meta("learn_slot_open", "")) not in ["", "body"] or String(m.get_meta("learn_gesture", "")) != "":
				m.set_meta("learn7_ask", "")
			_learn_step(m, now_ms)


static func tap(m: Object, a: Dictionary, now_ms: int) -> Dictionary:
	var id: String = String(a.get("id", ""))
	if String(a.get("do", "")) == "practice_ask":
		return _answer(m, String(a.get("v", "")), now_ms)
	if String(a.get("do", "")) != "ring_cell" or id == "":
		return {}
	ProofScript.raw("practice_pick face=%d id=%s" % [_state(m), id])
	if _state(m) == TEACH:
		m.set_meta("teach7_pick", id)
		m.set_meta("teach7", {})
		if stance_of(id) >= 0:
			# (b205b fix) a stance is practised with the body sense: Teach's own camera let go
			m.set_meta("teach_cam", false)
			load(TEACH_MODEL).switch_to(m, "")
		if id.begins_with(SKILL):
			var T2: GDScript = load(TEACH_MODEL)
			var v: Dictionary = T2.view(m)
			for row: Dictionary in v.get("cells", []):
				if SKILL + String(T2.cell_key(row)) != id:
					continue
				if bool(row.get("offer", false)) and String(m.get_meta("teach_pick", "")) == String(T2.cell_key(row)):
					T2.tap(m, {"do": "teach_centre"}, T2.view(m), now_ms)
				else:
					T2.tap(m, {"do": "skill", "row": row}, v, now_ms)
			return {"picked": id}
		if VISION.has(id):
			var T: GDScript = load(TEACH_MODEL)
			m.set_meta("teach_cam", true)
			T.tap_cell(m, {"do": "teach_cell", "kind": "look" if id == "look" else "skill", "id": id}, {}, now_ms)
		return {"picked": id}
	if _state(m) == LEARN:
		var LB: GDScript = load(LEARN_BOARD)
		if id == PLUS:
			LB.stop(m)
			m.set_meta("learn7_ask", "what")
		elif id.begins_with(SIGN):
			LB.show(m, now_ms, int(id.trim_prefix(SIGN)))
		elif RemoteMap.is_custom(id):
			_open_move(m, id)
		else:
			m.call("say", "%s: I know it." % Commands.word(id) if id.begins_with(Commands.SENSE_PREFIX) else "%s: I know it." % RemoteMap.word(id), now_ms)
		return {"picked": id}
	return {}


static func _open_move(m: Object, g: String) -> void:
	m.set_meta("learn_slot_open", "body")
	m.set_meta("learn_body_view", "gestures")
	m.set_meta("learn_gesture", g)


## A chip of "+"'s question answered.
static func _answer(m: Object, v: String, now_ms: int) -> Dictionary:
	ProofScript.raw("practice_ask v=%s" % v)
	m.set_meta("learn7_ask", "")
	match v:
		"sign":
			load(LEARN_BOARD).show(m, now_ms, _next_sign(m))
		"move", "pose":
			_open_move(m, "")
			load(LEARN_SLOTS).remote_tap(m, {"id": "new" if v == "move" else "new_pose"}, now_ms)
		"sense":
			m.set_meta("learn7_ask", "sense")
	return {"asked": v}
