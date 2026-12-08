extends RefCounted
## (b205c, mock v7) CONNECT, SHARE AND REFLECT ON THE RING. Loaded lazily (screen_model, live_glass,
## the faces' draw): off the first frame. The disc holds the live thing, the ring cells (hex_ring.gd)
## the choices found by doing, the chat one line.
##   CONNECT  the radar (face_connect.gd: dots at the chirp's distance and the measured bearing) with a
##       bond ring on each dot (the match's agreed share) and hot / cold on the one followed (the
##       touched Hexy, else the nearest): its distance against the last said one. A touched Hexy's
##       remote acts fill the ring (remote_cmd.gd ALLOW, sent over the direct link by live_glass.gd
##       send_remote; "hi" is Connect's chat door). Meeting a Hexy (direct, linked, here) marks the
##       journey's next person step done for Reflect.
##   SHARE    the live stage in the disc (lit while an act runs) and six seats around it (me and
##       the Hexys linked directly; filled = in the act); the six acts on the ring (share.gd's one
##       act at a time: tap = select, again = start, running = stop). An ask from another phone
##       (together's offer) lights the menu cube's gold dot, Hexy flies to it and the chat asks
##       yes / no on every face.
##   REFLECT  the journey wheel (journey.gd): 12 phase arcs (the clock's phase lit, the next window
##       the forecast), 64 step ticks (done lit), your step (gold), the Sun and the Moon on the 64,
##       three layer rings (codon, centre, nerve: a tap says the layer), the cast in the middle
##       (reflect_oracle.gd). The step's tasks go to faces as ring cells (quest.gd's lens).
## Proof lines: connect7 target=.. / connect_remote .. / journey_meet .. / share7 .. / share_ask ..
## / reflect7 ..

const Journey = preload("res://scripts/logic/q6/journey.gd")
const JourneyData = preload("res://scripts/integration/journey_data.gd")
const KingWen = preload("res://scripts/logic/q6/king_wen.gd")
const Quest = preload("res://scripts/logic/q6/quest.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const Spine = preload("res://scripts/logic/floor/spine.gd")
const CONNECT_MODEL: String = "res://scripts/integration/model/connect.gd"
const SHARE_MODEL: String = "res://scripts/integration/model/share.gd"
const PRACTICE: String = "res://scripts/integration/model/practice_ring.gd"
const ORACLE: String = "res://scripts/integration/reflect_oracle.gd"
const REMOTE_CMD: String = "res://scripts/logic/mesh/remote_cmd.gd"

const HOME: int = 1
const LIVE: int = 2
const TEACH: int = 3
const CONNECT: int = 5
## (mock v7) Connect's own line with nobody near (the mesh on).
const ALONE_LINE: String = "Looking for Hexys near."
const SHARE: int = 6
const REFLECT: int = 7
## The remote acts a touched Hexy offers: [action, word]; "chat" is Connect's chat door.
const REMOTE: Array = [["vibrate", "buzz"], ["sound", "sound"], ["torch", "torch"], ["photo", "photo"], ["chat", "hi"]]
const REMOTE_ID: String = "remote:"
## A touched Hexy's acts the ring does not hold: chips on Hexy's line (owner: keep both).
const PEER_CHIPS: PackedStringArray = [Spine.DOOR_MATCH, "together"]
## The order of Share's acts on the ring (mock v7).
const SHARE_ACTS: PackedStringArray = [Spine.DOOR_RHYTHM, Spine.DOOR_SONG, Spine.DOOR_SHOT, "look", "live", Spine.DOOR_PAY]
const SEATS: int = 6
## The stage stays lit this long after its act ends (ms).
const STAGE_HOLD_MS: int = 4000
## Hot / cold: a change of distance this big (m) is said.
const HOT_M: float = 0.25
## A step's tasks: the face of each quest lens (quest.gd), Teach's stance always first.
const LENS_FACE: Dictionary = {"body": TEACH, "rest": LIVE, "place": LIVE, "person": CONNECT}
const FACE_WORD: Dictionary = {TEACH: "Teach", CONNECT: "Conn", LIVE: "Live"}
const TASK_ID: String = "task:"
## Reflect's three layer rings, outside in.
const LAYERS: PackedStringArray = ["codon", "centre", "nerve"]


## The face in front: 01 (the wake's resting state) IS Connect's radar (cube_view.face_of), so its
## ring, line, proof and meetings are Connect's (build 71f9eda: 01 printed no connect7, empty ring).
static func _state(m: Object) -> int:
	var s: int = int(m.get("state")) if m.get("state") != null else 0
	return CONNECT if s == HOME else s


## Whether the social ring holds the face in state `s` (01 and 05 Connect, 06 Share, 07 Reflect).
static func holds(s: int) -> bool:
	return s == HOME or (s >= CONNECT and s <= REFLECT)


static func _now(m: Object) -> int:
	var t: Variant = m.get("_now_ms")
	return int(t) if t != null else 0


static func _C() -> GDScript:
	return load(CONNECT_MODEL)


static func _S() -> GDScript:
	return load(SHARE_MODEL)


static func _P() -> GDScript:
	return load(PRACTICE)


# ── CONNECT ──────────────────────────────────────────────────────────────────

## The chirp's distance to `id` (m), or null.
static func distance_of(m: Object, id: String) -> Variant:
	var rg: Variant = _C().together(m).get("ranges")
	var r: Variant = (rg as Dictionary).get(id) if rg is Dictionary else null
	var d: Variant = (r as Dictionary).get("m") if r is Dictionary else null
	return float(d) if (d is float or d is int) else null


## The bond with `id`: the share of the six figure lines the match agreed (0..1), or null.
static func bond_of(m: Object, id: String) -> Variant:
	var all: Variant = m.tick.get("match") if m.get("tick") is Dictionary else null
	var row: Variant = (all as Dictionary).get(id) if all is Dictionary else null
	var res: Variant = (row as Dictionary).get("result") if row is Dictionary else null
	if not (res is Dictionary):
		return null
	return float(6 - clampi(int((res as Dictionary).get("sun_figure_distance", 6)), 0, 6)) / 6.0


## The Hexy followed: the touched one, else the nearest with a distance, else the first near.
static func target(m: Object) -> String:
	var sel: String = _C().selected(m)
	if sel != "":
		return sel
	var best: String = ""
	var bd: float = INF
	var first: String = ""
	for mk: Dictionary in _C().radar_marks(m):
		var id: String = String(mk["id"])
		if first == "":
			first = id
		var d: Variant = distance_of(m, id)
		if d != null and float(d) < bd:
			bd = float(d)
			best = id
	return best if best != "" else first


## warmer / colder / "" for the Hexy followed (step keeps the last distance said).
static func hot(m: Object) -> String:
	var h: Dictionary = m.get_meta("hot7", {}) if m.has_meta("hot7") else {}
	return String(h.get("trend", "")) if String(h.get("id", "")) == target(m) else ""


static func _hot_step(m: Object) -> void:
	var id: String = target(m)
	var h: Dictionary = m.get_meta("hot7", {}) if m.has_meta("hot7") else {}
	var d: Variant = distance_of(m, id) if id != "" else null
	if id == "" or d == null:
		return
	if String(h.get("id", "")) != id:
		m.set_meta("hot7", {"id": id, "d": float(d), "trend": ""})
		return
	var was: float = float(h.get("d", d))
	if absf(float(d) - was) >= HOT_M:
		m.set_meta("hot7", {"id": id, "d": float(d), "trend": "warmer" if float(d) < was else "colder"})


static func _peer_ok(m: Object, id: String) -> bool:
	return _C().linked_direct(m, id)


static func connect_cells(m: Object) -> Array:
	var sel: String = _C().selected(m)
	if sel == "":
		return []
	var ok: bool = _peer_ok(m, sel)
	var last: String = String(m.get_meta("remote7_last", ""))
	var out: Array = []
	for r: Array in REMOTE:
		var id: String = REMOTE_ID + String(r[0])
		out.append({"id": id, "word": String(r[1]), "gold": id == last, "fill": ok})
	return out


static func connect_view(m: Object) -> Dictionary:
	var dots: Dictionary = {}
	for mk: Dictionary in _C().radar_marks(m):
		var id: String = String(mk["id"])
		dots[id] = {"bond": bond_of(m, id)}
	var t: String = target(m)
	return {"dots": dots, "target": t, "sel": _C().selected(m), "hot": hot(m), "proof": connect_proof(m)}


static func connect_proof(m: Object) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for mk: Dictionary in _C().radar_marks(m):
		var id: String = String(mk["id"])
		var d: Variant = distance_of(m, id)
		var b: Variant = bond_of(m, id)
		var pb: Dictionary = _C().GoalBearing.peer_bearing(m.tick, _C().peer_row(m, id))
		parts.append("%s:%s:%s:%s" % [id.left(8), ("%.1f" % float(d)) if d != null else "?",
			str(int(roundf(float(pb["deg"])))) if pb.get("deg") is float or pb.get("deg") is int else "?",
			str(int(roundf(float(b) * 100.0))) if b != null else "?"])
	var t: String = target(m)
	# dots: id8:distance_m:bearing_deg:bond_pct ("?" unmeasured)
	return "connect7 dots=%s target=%s hot=%s remote=%s" % [",".join(parts) if not parts.is_empty() else "none",
		t.left(8) if t != "" else "none", hot(m) if hot(m) != "" else "none", _C().selected(m).left(8) if _C().selected(m) != "" else "none"]


static func connect_line(m: Object) -> String:
	var t: String = target(m)
	if t == "":
		return "Nobody near yet."
	var parts: PackedStringArray = [String(_C().said_name(_C().peer_row(m, t), t, m))]
	var d: Variant = distance_of(m, t)
	if d != null:
		parts.append(("%.1f m" % float(d)) if float(d) < 10.0 else "%d m" % int(roundf(float(d))))
	if hot(m) != "":
		parts.append(hot(m))
	var b: Variant = bond_of(m, t)
	if b != null:
		parts.append("bond %d%%" % int(roundf(float(b) * 100.0)))
	return " · ".join(parts)


## A remote cell: the act runs on the touched Hexy's phone (live_glass.gd send_remote, P2P).
static func _remote(m: Object, act: String, now_ms: int) -> Dictionary:
	var sel: String = _C().selected(m)
	if sel == "":
		return {}
	m.set_meta("remote7_last", REMOTE_ID + act)
	var why: String = ""
	var r: Dictionary = {}
	if not _peer_ok(m, sel):
		why = "not linked yet"
	elif not (load(REMOTE_CMD) as GDScript).ALLOW.has(act):
		why = "action not allowed"
	else:
		var door: Variant = m.get_meta("remote_send") if m.has_meta("remote_send") else null
		if door is Callable and (door as Callable).is_valid():
			r = (door as Callable).call(act, sel)
			why = String(r.get("reason", ""))
		else:
			why = "no remote door"
	ProofScript.raw("connect_remote to=%s action=%s ok=%s why=%s" % [sel.left(8), act, str(why == "").to_lower(), why.replace(" ", "_") if why != "" else "-"])
	if act == "chat":
		# (2026-12-07, owner) "hi": sent to that Hexy over the direct link (its phone says
		# "hi from <name>" and opens the chat), and the chat with it opened here too
		if why != "":
			m.call("say", "hi: %s" % why, now_ms)
		_C().tap(m, {"do": "peer_act", "act": Spine.DOOR_CHAT}, {}, now_ms)
		return {"ok": why == "", "reason": why}
	var word: String = act
	for row: Array in REMOTE:
		if String(row[0]) == act:
			word = String(row[1])
	m.call("say", ("%s → %s" % [word, String(_C().said_name(_C().peer_row(m, sel), sel, m))]) if why == "" else "%s: %s" % [word, why], now_ms)
	return {"ok": why == "", "reason": why}


## Meeting a Hexy (direct, linked, heard here or near) once: the journey's next person step done.
static func _meet_step(m: Object, now_ms: int) -> void:
	var met: Dictionary = m.get_meta("journey_met", {}) if m.has_meta("journey_met") else {}
	for mk: Dictionary in _C().radar_marks(m):
		var id: String = String(mk["id"])
		if met.has(id) or not _peer_ok(m, id) or not (String(mk.get("band", "")) in ["here", "near"]):
			continue
		met[id] = now_ms
		m.set_meta("journey_met", met)
		var s: Dictionary = person_step(m)
		if s.is_empty():
			continue
		var hex: int = int(s.hex)
		var d: Array = _P().done_hexes(m)
		if not d.has(hex):
			d.append(hex)
		m.set_meta("journey_done", d)
		ProofScript.raw("journey_meet hex=%d peer=%s" % [hex, id.left(8)])
		var g: Object = m.get_meta("hexy_game") if m.has_meta("hexy_game") and is_instance_valid(m.get_meta("hexy_game")) else null
		if g != null:
			g.set("quest", {"lens": "person", "text": "%d %s" % [hex, String(s.get("title", ""))], "hex": KingWen.bits_of(hex), "check": "near"})
			g.call("_quest_end", "done", true)
		else:
			m.call("say", "Met %s: %d %s done." % [String(_C().said_name(_C().peer_row(m, id), id, m)), hex, String(s.get("title", ""))], now_ms)


## The lens (quest.gd) of a step's hexagram, a peer near.
static func lens_of(hex: int) -> String:
	var b: int = KingWen.bits_of(hex)
	return Quest.weakest(Quest.lens_scores(Quest.levels_of_bits(b), true))


## The next step not done whose lens is a person: this phase first, then onward ({} none).
static func person_step(m: Object) -> Dictionary:
	if not JourneyData.read_once():
		return {}
	var done: Array = _P().done_hexes(m)
	var ph: int = Journey.phase_of_hour(_P()._hour(m))
	var all: Array = Journey.steps()
	for k in range(Journey.PHASES):
		var p: int = posmod(ph - 1 + k, Journey.PHASES) + 1
		for s: Dictionary in all:
			if int(s.get("phase", 0)) == p and not done.has(int(s.get("hex", 0))) and lens_of(int(s.hex)) == "person":
				return s
	return {}


# ── SHARE ────────────────────────────────────────────────────────────────────

static func _offer(m: Object) -> Dictionary:
	var off: Variant = _C().together(m).get("offer")
	if not (off is Dictionary):
		return {}
	var kind: String = String((off as Dictionary).get("kind", (off as Dictionary).get("act", "")))
	if not Spine.TOGETHER.has(kind):
		return {}
	# (2026-12-07, Fold: a no to one shot hid every later ask from that Hexy) one key per offer
	var key: String = "%s:%s:%s" % [String((off as Dictionary).get("by", "")), kind, String((off as Dictionary).get("act", ""))]
	if String(m.get_meta("share_ask_no", "")) == key:
		return {}
	return {"kind": kind, "by": String((off as Dictionary).get("by", "")), "key": key}


## An ask from another phone, on every face: yes / no in the chat ({} none).
static func ask(m: Object) -> Dictionary:
	var o: Dictionary = _offer(m)
	if o.is_empty():
		return {}
	var who: String = String(_C().said_name(_C().peer_row(m, String(o.by)), String(o.by), m))
	if String(m.get_meta("share_ask_said", "")) != String(o.key):
		m.set_meta("share_ask_said", String(o.key))
		ProofScript.raw("share_ask kind=%s by=%s face=%d" % [String(o.kind), String(o.by).left(8), _state(m)])
		if String(o.kind) == Spine.DOOR_SHOT:
			ProofScript.raw("shot_ask shown by=%s face=%d" % [String(o.by).left(8), _state(m)])
	return {"face": "share", "phase": "ask_" + String(o.kind), "text": "%s asks: %s together?" % [who, String(o.kind)],
		"chips": [{"label": "yes", "taps": [{"do": "share_ask", "v": true}]}, {"label": "no", "taps": [{"do": "share_ask", "v": false}]}]}


static func _answer(m: Object, yes: bool, now_ms: int) -> Dictionary:
	var o: Dictionary = _offer(m)
	if o.is_empty():
		return {}
	ProofScript.raw("share_ask_answer kind=%s yes=%s" % [String(o.kind), str(yes).to_lower()])
	if String(o.kind) == Spine.DOOR_SHOT:
		ProofScript.raw("shot_ask %s by=%s" % ["yes" if yes else "no", String(o.by).left(8)])
	if not yes:
		m.set_meta("share_ask_no", String(o.key))
		# (2026-12-07, owner) no = declined: this phone stays out of the act (no join is sent)
		var off: Variant = _C().together(m).get("offer")
		var offered: bool = String(_C().together(m).get("phase", "")) == "offered" 			or (off is Dictionary and String((off as Dictionary).get("act", "")).begins_with("ask:"))
		var left: Variant = m.call("act", Spine.ACT_ACT_LEAVE, {}) if offered and m.has_method("act") else null
		if String(o.kind) == Spine.DOOR_SHOT:
			var lok: bool = left is Dictionary and bool((left as Dictionary).get("ok", false))
			ProofScript.raw("shot_decline by=%s ok=%s" % [String(o.by).left(8), str(lok).to_lower()])
		return {"asked": false}
	if _state(m) != SHARE:
		m.call("go", SHARE, now_ms)
	return _S().tap(m, {"do": "join_offer"}, {}, now_ms)


## Another face waits: the ask, while Share is not in front.
static func waiting(m: Object) -> bool:
	return _state(m) != SHARE and not _offer(m).is_empty()


static func share_cells(m: Object) -> Array:
	var S: GDScript = _S()
	var why: Dictionary = {}
	for d: Dictionary in (S.view(m).get("activity_doors", []) as Array):
		why[String(d["name"])] = String(d.get("why", ""))
	var open: String = String(m.get_meta("share_open", ""))
	var out: Array = []
	for a: String in SHARE_ACTS:
		var run: bool = S.act_running(m, a)
		out.append({"id": a, "word": a, "gold": run or a == open, "fill": run or String(why.get(a, "")) == ""})
	return out


## The seats: me first, then each Hexy linked directly (at most SEATS): {id, me, in, chosen, name}.
static func seats(m: Object) -> Array:
	var S: GDScript = _S()
	var run: String = S.active(m)
	var t: Dictionary = _C().together(m)
	var roster: Array = t.get("roster", []) if t.get("roster") is Array else []
	var chosen: String = S.chosen_peer(m)
	var out: Array = [{"id": "", "me": true, "in": run != "", "chosen": false, "name": ""}]
	for p: Dictionary in S.nodes(m.tick.get("peers")):
		if out.size() >= SEATS:
			break
		var id: String = String(p["id"])
		out.append({"id": id, "me": false, "in": run != "" and roster.has(id), "chosen": id == chosen,
			"name": String(p.get("name", "")), "linked": bool(p.get("linked", false))})
	return out


## The stage an act lights (counting or running), held STAGE_HOLD_MS after it ends: a shot runs for
## an instant (its countdown then one frame), so the disc lit only that long was never seen
## (Fold, build 71f9eda: share7 stage=shot here=2, both screens showed the plain rings).
static func lit_stage(m: Object) -> String:
	var run: String = _S().active(m)
	var now: int = _now(m)
	if run != "":
		m.set_meta("share7_lit", {"act": run, "ms": now})
		return run
	var l: Dictionary = m.get_meta("share7_lit", {}) if m.has_meta("share7_lit") else {}
	return String(l.get("act", "")) if not l.is_empty() and now - int(l.get("ms", 0)) <= STAGE_HOLD_MS else ""


static func share_view(m: Object) -> Dictionary:
	var run: String = _S().active(m)
	var lit: String = lit_stage(m)
	var st: Array = seats(m)
	var n: int = 0
	for s: Dictionary in st:
		if bool(s["in"]):
			n += 1
	var o: Dictionary = _offer(m)
	# the stage: the act running, held lit STAGE_HOLD_MS after it ends (lit_stage)
	return {"seats": st, "stage": lit, "here": n, "proof": "share7 stage=%s here=%d seats=%d ask=%s" % [lit if lit != "" else "none", n, st.size(),
		String(o.kind) if not o.is_empty() else "none"]}


static func _share_cell(m: Object, id: String, now_ms: int) -> Dictionary:
	var S: GDScript = _S()
	if S.act_running(m, id):
		return S.tap(m, {"do": "share_stop", "act": id}, {}, now_ms)
	if String(m.get_meta("share_open", "")) == id:
		return S.tap(m, {"do": "activity_door", "act": id}, {}, now_ms)
	return S.tap(m, {"do": "share_cell", "act": id}, {}, now_ms)


# ── REFLECT ──────────────────────────────────────────────────────────────────

## Your step: the journey's next one ({} none).
static func your_step(m: Object) -> Dictionary:
	return _P().next_step(m)


## The step index (0..63, Rave-wheel order) of gate `g`, -1 none.
static func index_of(g: int) -> int:
	var s: Dictionary = Journey.step_by_hex(g)
	return int(s.get("index", -1)) if not s.is_empty() else -1


## A step's tasks: Teach's stance first, then the face of its lens.
static func tasks_of(s: Dictionary) -> Array:
	if s.is_empty():
		return []
	var out: Array = [TEACH]
	var f: int = int(LENS_FACE.get(lens_of(int(s.hex)), TEACH))
	if not out.has(f):
		out.append(f)
	return out


static func reflect_cells(m: Object) -> Array:
	var out: Array = []
	var tasks: Array = tasks_of(your_step(m))
	for i in range(tasks.size()):
		out.append({"id": TASK_ID + str(int(tasks[i])), "word": String(FACE_WORD.get(int(tasks[i]), "")), "gold": i == 0, "fill": true})
	return out


static func _wheel(m: Object) -> Dictionary:
	var o: Object = (load(ORACLE) as GDScript).of(m)
	return o.call("wheel") if o != null else {}


static func _hour_now(m: Object) -> int:
	return int(_P()._hour(m))


static func reflect_view(m: Object) -> Dictionary:
	if not JourneyData.read_once():
		return {}
	var ph: int = Journey.phase_of_hour(_hour_now(m))
	var s: Dictionary = your_step(m)
	var done: Array = []
	for h: Variant in _P().done_hexes(m):
		var k: int = index_of(int(h))
		if k >= 0:
			done.append(k)
	var w: Dictionary = _wheel(m)
	var sun: int = index_of(int((w.get("sun", {}) as Dictionary).get("gate", 0))) if w.get("sun") is Dictionary else -1
	var moon: int = index_of(int((w.get("moon", {}) as Dictionary).get("gate", 0))) if w.get("moon") is Dictionary else -1
	var snap: Dictionary = (load(ORACLE) as GDScript).of(m).call("snapshot")
	var now: Dictionary = snap.get("now", {}) if snap.get("now") is Dictionary else {}
	var drawn: int = int(snap.get("drawn", 0))
	var cast: Dictionary = {}
	if drawn > 0:
		cast = {"lines": snap.get("building", []), "moving": snap.get("building_moving", []), "number": 0}
	elif not now.is_empty():
		cast = {"lines": now.get("lines", []), "moving": now.get("moving", []), "number": int(now.get("number", 0))}
	elif m.tick.get("cast") is Dictionary and (m.tick.cast as Dictionary).get("figure") is int:
		# the cast the phone keeps (rf_cast, reflect.gd): its figure, its moving lines
		var fg: int = int(m.tick.cast.figure)
		var mv: int = int(m.tick.cast.get("moving", 0)) if m.tick.cast.get("moving") is int else 0
		cast = {"lines": KingWen.lines(fg), "moving": KingWen.lines(mv), "number": KingWen.number(fg)}
	var you: int = int(s.get("index", -1)) if not s.is_empty() else -1
	var phase: Dictionary = (Journey.phases()[ph - 1] as Dictionary) if ph >= 1 and ph <= Journey.phases().size() else {}
	var nxt: int = ph % Journey.PHASES + 1
	# (mock v7) under the centre number: "31 Influence" / "phase 7 · approach to the cave" (the step's own phase)
	var sp: int = int(s.get("phase", 0)) if not s.is_empty() else 0
	var sphase: Dictionary = (Journey.phases()[sp - 1] as Dictionary) if sp >= 1 and sp <= Journey.phases().size() else {}
	var step_name: String = ("%d %s" % [int(s.hex), String(s.get("title", ""))]).strip_edges() if not s.is_empty() else ""
	var step_phase: String = ("phase %d · %s" % [sp, String(sphase.get("phase_name", "")).to_lower()]) if sp > 0 else ""
	return {"step_name": step_name, "step_phase": step_phase, "phase": ph, "next": nxt, "phase_name": String(phase.get("phase_name", "")), "you": you, "sun": sun, "moon": moon,
		"done": done, "step": s, "bits": KingWen.bits_of(int(s.hex)) if not s.is_empty() else -1, "cast": cast,
		"layer": String(m.get_meta("reflect7_layer", "")),
		"proof": "reflect7 step=%d:%d phase=%d sun=%d moon=%d next=%d cast=%d done=%d" % [you + 1, int(s.get("hex", 0)), ph, sun + 1, moon + 1, nxt,
			int(cast.get("number", 0)), done.size()]}


static func reflect_line(m: Object) -> String:
	var s: Dictionary = your_step(m)
	if s.is_empty():
		return "The journey is done."
	var t: Array = tasks_of(s)
	return "Step %d · %d %s: on %s" % [int(s.index) + 1, int(s.hex), String(s.get("title", "")), String(FACE_WORD.get(int(t[0]), "Teach"))]


## A phase arc, a layer ring, a task: Hexy says it.
static func _reflect_say(m: Object, a: Dictionary, now_ms: int) -> Dictionary:
	match String(a.get("do", "")):
		"rf7_phase":
			var i: int = clampi(int(a.get("i", 1)), 1, Journey.PHASES)
			var p: Dictionary = Journey.phases()[i - 1]
			ProofScript.raw("reflect_tap kind=phase id=%d" % i)
			var now_ph: bool = i == Journey.phase_of_hour(_hour_now(m))
			m.call("say_reflect", "Phase %d %s, %s: %s%s." % [i, String(p.get("phase_name", "")), String(p.get("time_window", "")), String(p.get("meridian", "")),
				", the phase now" if now_ph else ""], now_ms)
		"rf7_layer":
			var k: String = String(a.get("k", ""))
			var s: Dictionary = your_step(m)
			m.set_meta("reflect7_layer", k)
			ProofScript.raw("reflect_tap kind=layer id=%s" % k)
			var said: String = "No step now."
			if not s.is_empty():
				match k:
					"codon":
						said = "Codon %s, %s; %s." % [String(s.get("codon", "")), String(s.get("amino", "")), String(s.get("ganzhi", ""))]
					"centre":
						said = "Centre: %s." % String(s.get("center", ""))
					"nerve":
						said = "Spinal nerve %s." % String(s.get("nerve", ""))
			m.call("say_reflect", said, now_ms)
		"rf7_why":
			var s2: Dictionary = your_step(m)
			m.call("say_reflect", String(s2.get("instruction", "The journey is done.")), now_ms)
	return {}


static func _task(m: Object, face: int, now_ms: int) -> Dictionary:
	var s: Dictionary = your_step(m)
	ProofScript.raw("reflect_task face=%d hex=%d" % [face, int(s.get("hex", 0))])
	if face == TEACH and not s.is_empty():
		m.set_meta("teach7_pick", "step:%d" % int(s.hex))
		m.set_meta("teach7", {})
	m.call("go", face, now_ms)
	return {"go": face}


# ── all three ────────────────────────────────────────────────────────────────

static func cells(m: Object) -> Array:
	match _state(m):
		CONNECT:
			return connect_cells(m)
		SHARE:
			return share_cells(m)
		REFLECT:
			return reflect_cells(m)
	return []


static func view(m: Object, k: int = -1) -> Dictionary:
	match _state(m) if k < 0 else k:
		CONNECT:
			return connect_view(m)
		SHARE:
			return share_view(m)
		REFLECT:
			return reflect_view(m)
	return {}


## The one chat line: the ask first (on every face), then the face's own.
static func guide(m: Object) -> Dictionary:
	var a: Dictionary = ask(m)
	if not a.is_empty():
		return a
	match _state(m):
		CONNECT:
			# (mock v7) nobody near: with the mesh on, Hexy says it is looking; mesh off: no line
			# (test_silence: no sensors, no peer, zero chat lines)
			if target(m) == "":
				if String(m._dict("mesh").get("state", "")) == "on":
					return {"face": "connect", "phase": "alone", "text": ALONE_LINE, "chips": []}
				return {}
			# a touched Hexy: match and together on Hexy's line (the chat shows its last line; the
			# ring holds the remote acts and "hi")
			var chips: Array = []
			if _C().selected(m) != "":
				for pa: String in PEER_CHIPS:
					chips.append({"label": pa, "taps": [{"do": "peer_act", "act": pa}]})
			return {"face": "connect", "phase": "radar", "text": connect_line(m), "chips": chips}
		REFLECT:
			var g: Array = [{"label": "go", "taps": [{"do": "ring_cell", "id": TASK_ID + str(int(tasks_of(your_step(m))[0]))}]}] if not your_step(m).is_empty() else []
			g.append({"label": "cast", "taps": [{"do": "rf_line"}]})
			g.append({"label": "why", "taps": [{"do": "rf7_why"}]})
			return {"face": "reflect", "phase": "journey", "text": reflect_line(m), "chips": g}
	return {}


static func step(m: Object, now_ms: int) -> void:
	if _state(m) == CONNECT:
		_hot_step(m)
		_meet_step(m, now_ms)
	var pv: String = ""
	match _state(m):
		CONNECT:
			pv = connect_proof(m)
		SHARE:
			pv = String(share_view(m).proof)
		REFLECT:
			pv = String(reflect_view(m).get("proof", ""))
	if pv != "" and pv != String(m.get_meta("social7_proof", "")):
		m.set_meta("social7_proof", pv)
		_proof(pv)


## A proof line printed whole (ProofScript.raw cuts at 120 characters), kept in its tail.
static func _proof(t: String) -> void:
	var l: String = ProofScript.PREFIX + t
	print(l)
	ProofScript.tail.append(l)
	while ProofScript.tail.size() > ProofScript.TAIL_MAX:
		ProofScript.tail.pop_front()


static func tap(m: Object, a: Dictionary, now_ms: int) -> Dictionary:
	var d: String = String(a.get("do", ""))
	if d == "share_ask":
		return _answer(m, a.get("v") == true, now_ms)
	if d.begins_with("rf7_"):
		return _reflect_say(m, a, now_ms)
	var id: String = String(a.get("id", ""))
	if d != "ring_cell" or id == "":
		return {}
	ProofScript.raw("social_pick face=%d id=%s" % [_state(m), id])
	if id.begins_with(REMOTE_ID):
		return _remote(m, id.trim_prefix(REMOTE_ID), now_ms)
	if id.begins_with(TASK_ID):
		return _task(m, int(id.trim_prefix(TASK_ID)), now_ms)
	if _state(m) == SHARE and SHARE_ACTS.has(id):
		return _share_cell(m, id, now_ms)
	return {}
