extends RefCounted
## (gd6, owner: "teach your own gesture") THE USER'S OWN GESTURES, learned and recognised by
## the SAME fly-brain mushroom body the other skills use (scripts/logic/brain/skills.gd over
## FlySkillMemory, ffbrain-mb: a KC code per window, s = clamp(PAM - PPL1)). No DTW.
##
## ROWS. The body (pose 33 landmarks) and the hand (21) are turned into one compact row per
## sample (scripts/logic/body/gesture_features.gd, C = 18, shift- and scale-invariant), sampled
## at the live senses' rate (skills.RATE_HZ = 16) into a ring of the last skills.SAMPLES rows
## (32 = 2 s): the window [C, T] the engine is configured for. One engine for C = 18 (skills.gd
## keeps one FlySkillMemory per channel count), its own floors (FLOORS).
##
## LEARN (Learn -> Body -> "+ new"): the guided rounds of practice's auto capture: armed
## (ARM_MS countdown: "show your gesture now"), now (one window, 2 s), caught / missed (missed:
## nobody seen, or nothing moved), the next round arms by itself (NEXT_MS); three caught ->
## skills.record_examples (each example one YES window) -> name -> action -> saved in the
## gesture map's user json (remote_map.gd CUSTOM), on, this phone.
##   hexy proof: gesture_learn name=<n|-> round=<k> ok=<bool>
##
## WATCH (Live's body sense running, own gestures saved): at most SCORE_HZ (8 Hz) the live
## window is scored for every own gesture at once (skills.match_many); a gesture fires when
## s >= PASS_S is held >= HOLD_MS, never inside COOLDOWN_MS of the last fire, and not again
## until let go (s under PASS_S) -- body_remote.gd's rules.
##   hexy proof: gesture_match name=<n> s=<s> fired=<bool>    (on a fire, and at most once a
##                                                             second per gesture above 0.5)
## REWARD: the person's yes / no to "I saw your <name>" teaches the fired window once more as
## YES (PAM, +1) or NO (PPL1, -1) through skills.teach_window, and the column is saved again.
##   hexy proof: gesture_reward name=<n> r=<+1|-1>
##
## Pure apart from the gesture map's file: no node, no clock (every call takes now_ms).

const Features = preload("res://scripts/logic/body/gesture_features.gd")
const SkillsScript = preload("res://scripts/logic/brain/skills.gd")
const RemoteMap = preload("res://scripts/logic/body/remote_map.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")

const C: int = Features.C
const T: int = SkillsScript.SAMPLES
const ROW_MS: float = 1000.0 / SkillsScript.RATE_HZ
const PASS_S: float = 0.7
const HOLD_MS: int = 600
const COOLDOWN_MS: int = 1500
const SCORE_HZ: float = 8.0
const SCORE_MS: int = int(1000.0 / SCORE_HZ)
const HAND_FRESH_MS: int = 500
const POSE_FRESH_MS: int = 500
const ROUNDS: int = 3
const ARM_MS: int = 1500
const NEXT_MS: int = 2500
## A caught example: the body or a hand seen on at least this share of its rows, and something
## moved (a still channel's range or a wrist's speed past these).
const SEEN_FRAC: float = 0.75
const MOVED_RANGE: float = 0.35
const MOVED_SPEED: float = 1.0
const NAME_CHIPS: PackedStringArray = ["hello", "my sign", "salute", "clap"]
## Floors per channel (FlySkillMemory robust z-score): positions / angles / ratios, speeds.
const FLOOR_STILL: float = 0.1
const FLOOR_SPEED: float = 0.5

var skills: RefCounted = null
var _pose: PackedFloat32Array = PackedFloat32Array()
var _pose_ms: int = -1000000
var _hand: PackedFloat32Array = PackedFloat32Array()
var _hand_ms: int = -1000000
var _next_row_ms: float = -1.0
var rows: Array = []  # the last T rows (PackedFloat32Array C each)
## (b176) the same ring in the body-pose channels (Features.pose_row): a pose is the skeleton held
var prows: Array = []
## (b176) what the rounds learn: "gesture" (moving, arms and hand) or "pose" (the body held still)
var mode: String = "gesture"
## (b176) Havata's sign of the held pose (scripts/logic/body/havata_sign.gd: the six joint lines,
## its 64 sign poses), -1 until a round caught one; saved with the pose so both twins name it alike.
const HavataSign = preload("res://scripts/logic/body/havata_sign.gd")
var pose_sign: int = -1
var _cap_pose: Array = []
const POSE_NAME_CHIPS: PackedStringArray = ["stand tall", "arms up", "tree", "warrior"]
## A held pose: the joints move less than this (torso units) and the wrists slower than POSE_SPEED.
const POSE_RANGE: float = 0.35
const POSE_SPEED: float = 0.8
var _restored: Dictionary = {}  # id -> true once its columns are in the engine

# learn
## idle | armed | now | caught | missed | name | action | saved | failed
var phase: String = "idle"
var examples: Array = []
var marks: Array = []
var _cap: Array = []
var _phase_ms: int = 0
var columns: Array = []
var pending_name: String = ""
var why: String = ""
var _tmp_id: String = ""

# watch
var _last_score_ms: int = -1000000
## The scoring period (SCORE_MS: 8 Hz); a test may slow it.
var score_ms: int = SCORE_MS
## What the last score cost in wall time: the period backs off to 4x it (cheap on the A22).
var _cost_ms: int = 0
## false: a test on a fake clock (the desktop's slow GDScript encode must not stretch it).
var adaptive: bool = true
var _above_ms: Dictionary = {}  # id -> ms it first held >= PASS_S
var _fired_held: Dictionary = {}  # id -> true until let go
var _last_fire_ms: int = -1000000
var _said_ms: Dictionary = {}
var last_scores: Dictionary = {}
## The last fire, kept for the person's yes / no: {id, name, action, window}.
var last_fire: Dictionary = {}
var fires: int = 0


func _init(p_skills: RefCounted = null) -> void:
	skills = p_skills if p_skills != null else SkillsScript.new()
	var fl: Dictionary = {}
	for c in range(C):
		fl[c] = FLOOR_SPEED if c >= Features.STATIC_C else FLOOR_STILL
	skills.floors_by_channels[C] = fl


## The one instance per screen model (Learn records with it, Live watches with it).
static func of(m: Object) -> RefCounted:
	if not m.has_meta("gesture_skill"):
		m.set_meta("gesture_skill", (load("res://scripts/integration/gesture_skill.gd") as GDScript).new())
	return m.get_meta("gesture_skill")


# ── the frames ─────────────────────────────────────────────────────────────────

func feed_pose(norm: PackedFloat32Array, now_ms: int) -> void:
	if norm.size() == 33 * 4:
		_pose = norm
		_pose_ms = now_ms


func feed_hand(lms: PackedFloat32Array, now_ms: int) -> void:
	if lms.size() == 21 * 3:
		_hand = lms
		_hand_ms = now_ms


## Rows at 16 Hz from the freshest frames (a stale part reads 0). Returns rows added.
func sample(now_ms: int) -> int:
	if _next_row_ms < 0.0:
		_next_row_ms = float(now_ms)
	var added: int = 0
	while float(now_ms) >= _next_row_ms:
		var pose: PackedFloat32Array = _pose if now_ms - _pose_ms <= POSE_FRESH_MS else PackedFloat32Array()
		var hand: PackedFloat32Array = _hand if now_ms - _hand_ms <= HAND_FRESH_MS else PackedFloat32Array()
		var prev: PackedFloat32Array = rows[-1] if not rows.is_empty() else PackedFloat32Array()
		var r: PackedFloat32Array = Features.row(pose, hand, prev, ROW_MS / 1000.0)
		rows.append(r)
		if rows.size() > T:
			rows.pop_front()
		var pprev: PackedFloat32Array = prows[-1] if not prows.is_empty() else PackedFloat32Array()
		var pr: PackedFloat32Array = Features.pose_row(pose, pprev, ROW_MS / 1000.0)
		prows.append(pr)
		if prows.size() > T:
			prows.pop_front()
		if phase == "now":
			_cap.append(pr if mode == "pose" else r)
			if mode == "pose" and not pose.is_empty():
				_cap_pose.append(pose)
		_next_row_ms += ROW_MS
		added += 1
		if added > T:  # a long gap: start the grid again from now
			_next_row_ms = float(now_ms) + ROW_MS
			break
	return added


static func window_of(rs: Array) -> PackedFloat32Array:
	return SkillsScript.window_at(rs, 0, C)


## Whether an example is one: {ok, why}.
static func judge(ex: Array) -> Dictionary:
	var seen: int = 0
	var lo := PackedFloat32Array()
	var hi := PackedFloat32Array()
	lo.resize(Features.STATIC_C)
	hi.resize(Features.STATIC_C)
	lo.fill(INF)
	hi.fill(-INF)
	var speed: float = 0.0
	for r: PackedFloat32Array in ex:
		var any: bool = false
		for c in range(Features.STATIC_C):
			if r[c] != 0.0:
				any = true
				lo[c] = minf(lo[c], r[c])
				hi[c] = maxf(hi[c], r[c])
		seen += 1 if any else 0
		for c in range(Features.STATIC_C, C):
			speed = maxf(speed, absf(r[c]))
	if float(seen) < SEEN_FRAC * float(ex.size()):
		return {"ok": false, "why": "I could not see you"}
	var span: float = 0.0
	for c in range(Features.STATIC_C):
		if hi[c] >= lo[c]:
			span = maxf(span, hi[c] - lo[c])
	if span < MOVED_RANGE and speed < MOVED_SPEED:
		return {"ok": false, "why": "nothing moved"}
	return {"ok": true, "why": ""}


## (b176) Whether a pose example is one: the skeleton seen (at least four channels) in most
## rows, and HELD: no joint wandered past POSE_RANGE, the wrists slower than 2 POSE_SPEED.
static func judge_pose(ex: Array) -> Dictionary:
	var seen: int = 0
	var lo := PackedFloat32Array()
	var hi := PackedFloat32Array()
	lo.resize(Features.STATIC_C)
	hi.resize(Features.STATIC_C)
	lo.fill(INF)
	hi.fill(-INF)
	var speed: float = 0.0
	for r: PackedFloat32Array in ex:
		var n: int = 0
		for c in range(Features.STATIC_C):
			if r[c] != 0.0:
				n += 1
				lo[c] = minf(lo[c], r[c])
				hi[c] = maxf(hi[c], r[c])
		seen += 1 if n >= 4 else 0
		for c in range(Features.STATIC_C, C):
			speed = maxf(speed, absf(r[c]))
	if float(seen) < SEEN_FRAC * float(ex.size()):
		return {"ok": false, "why": "I could not see your body"}
	var span: float = 0.0
	for c in range(Features.STATIC_C):
		if hi[c] >= lo[c]:
			span = maxf(span, hi[c] - lo[c])
	if span > POSE_RANGE or speed > POSE_SPEED * 2.0:
		return {"ok": false, "why": "hold the pose still"}
	return {"ok": true, "why": ""}


## (b176) A HELD POSE AS THE MEMORY SEES IT. The fly-brain memory codes how each channel moves
## in a window, and a held pose does not move: the pose (the mean of the window's seen rows) is
## shown to it as one fixed sweep, rows k = pose * sin(pi (k + 0.5) / T), so each channel's swing
## is its value and the code is the pose's. Learn and watch build it the same way.
static func pose_sweep(rs: Array) -> Array:
	var mean := PackedFloat32Array()
	mean.resize(C)
	var n: int = 0
	for r: PackedFloat32Array in rs:
		var any: bool = false
		for c in range(Features.STATIC_C):
			any = any or r[c] != 0.0
		if not any:
			continue
		n += 1
		for c in range(Features.STATIC_C):
			mean[c] += r[c]
	var out: Array = []
	for k in range(T):
		var row := PackedFloat32Array()
		row.resize(C)
		var e: float = sin(PI * (float(k) + 0.5) / float(T))
		for c in range(Features.STATIC_C):
			row[c] = (mean[c] / float(n)) * e if n > 0 else 0.0
		out.append(row)
	return out


# ── learn ──────────────────────────────────────────────────────────────────────

func learning() -> bool:
	return phase in ["armed", "now", "caught", "missed", "name", "action"]


func begin(now_ms: int, p_mode: String = "gesture") -> Dictionary:
	mode = "pose" if p_mode == "pose" else "gesture"
	pose_sign = -1
	_cap_pose = []
	var av: Dictionary = skills.available()
	if not bool(av.ok):
		phase = "failed"
		why = String(av.reason)
		ProofScript.raw("gesture_learn name=- round=0 ok=false")
		return {"ok": false, "reason": why}
	examples = []
	marks = []
	columns = []
	pending_name = ""
	why = ""
	_arm(now_ms)
	return {"ok": true, "reason": ""}


func cancel() -> void:
	if _tmp_id != "":
		skills.forget(_tmp_id, 1, C)
	_tmp_id = ""
	phase = "idle"
	_cap = []


func _arm(now_ms: int) -> void:
	phase = "armed"
	_phase_ms = now_ms
	_cap = []


func left_s(now_ms: int) -> float:
	match phase:
		"armed":
			return maxf(0.0, float(ARM_MS - (now_ms - _phase_ms)) / 1000.0)
		"now":
			return maxf(0.0, float(T - _cap.size()) * ROW_MS / 1000.0)
	return 0.0


## The rounds moved on; call each frame (after sample). Returns the phase.
func learn_tick(now_ms: int) -> String:
	match phase:
		"armed":
			if now_ms - _phase_ms >= ARM_MS:
				phase = "now"
				_phase_ms = now_ms
				_cap = []
		"now":
			if _cap.size() >= T:
				var ex: Array = _cap.slice(0, T)
				_cap = []
				var j: Dictionary = judge_pose(ex) if mode == "pose" else judge(ex)
				marks.append("ok" if bool(j.ok) else "miss")
				why = String(j.why)
				ProofScript.raw("gesture_learn name=- round=%d ok=%s" % [marks.size(), str(bool(j.ok)).to_lower()])
				_phase_ms = now_ms
				if bool(j.ok):
					examples.append(pose_sweep(ex) if mode == "pose" else ex)
					if mode == "pose":
						var sg: int = HavataSign.sign_of(_cap_pose)
						if sg >= 0:
							pose_sign = sg
					phase = "caught"
					if examples.size() >= ROUNDS:
						_record()
				else:
					phase = "missed"
				_cap_pose = []
		"caught", "missed":
			if now_ms - _phase_ms >= NEXT_MS:
				_arm(now_ms)
	return phase


func _record() -> void:
	var n: int = 1
	while RemoteMap.customs().has("%s%d" % [RemoteMap.CUSTOM_PREFIX, n]):
		n += 1
	_tmp_id = "gesture:%s%d" % [RemoteMap.CUSTOM_PREFIX, n]
	var r: Dictionary = skills.record_examples(_tmp_id, examples, C, "gesture")
	if not bool(r.ok):
		phase = "failed"
		why = String(r.reason)
		_tmp_id = ""
		ProofScript.raw("gesture_learn name=- round=%d ok=false" % marks.size())
		return
	columns = r.columns
	phase = "name"


func set_name(name: String) -> void:
	if phase != "name" or name.strip_edges() == "":
		return
	pending_name = name.strip_edges().left(20)
	phase = "action"


## The action picked: saved in the map, on. {ok, id, line}.
func save(action: String) -> Dictionary:
	if phase != "action":
		return {"ok": false, "line": "Nothing to save."}
	var r: Dictionary = RemoteMap.add_custom(pending_name, action, [], RemoteMap.ME, mode, pose_sign if mode == "pose" else -1)
	var id: String = String(r.id)
	# the columns carry the skill id the engine knows it by: the map id's
	var sid: String = skill_of(id)
	if sid != _tmp_id:
		var cols: Array = []
		for rec: Dictionary in columns:
			var c: Dictionary = rec.duplicate(true)
			c["skill_id"] = SkillsScript.step_id(sid, 0)
			cols.append(c)
		skills.forget(_tmp_id, 1, C)
		skills.restore(cols, C)
		columns = cols
	RemoteMap.set_columns(id, columns)
	_restored[id] = true
	_tmp_id = ""
	phase = "saved"
	ProofScript.raw("gesture_learn name=%s round=%d ok=true kind=%s" % [pending_name.replace(" ", "_"), marks.size(), mode])
	return {"ok": true, "id": id, "line": "Saved %s: %s." % [pending_name, action]}


static func skill_of(id: String) -> String:
	return "gesture:" + id


# ── watch ──────────────────────────────────────────────────────────────────────

## Own gestures that are on (their ids), their columns put into the engine once.
func watched() -> Array:
	var out: Array = []
	var cs: Dictionary = RemoteMap.customs()
	for id: String in cs:
		var e: Dictionary = cs[id]
		if not bool(e.get("on", false)):
			continue
		if not _restored.has(id):
			var cols: Array = e.get("columns", []) if e.get("columns") is Array else []
			_restored[id] = bool(skills.restore(cols, C).get("ok", false)) if not cols.is_empty() else false
		if bool(_restored[id]):
			out.append(id)
	return out


## Score at <= SCORE_HZ; the fire due now: {} or {id, name, action, target, s}.
func watch_tick(now_ms: int) -> Dictionary:
	if learning() or now_ms - _last_score_ms < maxi(score_ms, 4 * _cost_ms if adaptive else 0) or rows.size() < T:
		return {}
	var ids: Array = watched()
	if ids.is_empty():
		return {}
	_last_score_ms = now_ms
	var win: PackedFloat32Array = window_of(rows)
	# (b176) own poses are scored on the pose window, own gestures on the gesture window
	var cs0: Dictionary = RemoteMap.customs()
	var g_ids: Array = ids.filter(func(i): return String((cs0[i] as Dictionary).get("kind", "gesture")) != "pose")
	var p_ids: Array = ids.filter(func(i): return String((cs0[i] as Dictionary).get("kind", "gesture")) == "pose")
	ids = g_ids + p_ids
	var t0: int = Clock.now_ms()
	var scored: Array = []
	if not g_ids.is_empty():
		scored.append_array(skills.match_many(g_ids.map(func(i): return skill_of(String(i))), 0, win, C))
	# a pose is scored only while it is held (judge_pose), on its sweep
	var pwin: PackedFloat32Array = window_of(pose_sweep(prows)) if prows.size() >= T and bool(judge_pose(prows).ok) else PackedFloat32Array()
	if not p_ids.is_empty():
		if pwin.is_empty():
			for _i in p_ids:
				scored.append({"ok": false, "s": 0.0})
		else:
			scored.append_array(skills.match_many(p_ids.map(func(i): return skill_of(String(i))), 0, pwin, C))
	# A22: a score never takes more than a quarter of the frame time it is given
	_cost_ms = Clock.now_ms() - t0
	var due: Dictionary = {}
	for k in range(ids.size()):
		var id: String = String(ids[k])
		var sc: Dictionary = scored[k]
		var s: float = float(sc.s) if bool(sc.ok) else 0.0
		last_scores[id] = s
		if s < PASS_S:
			_above_ms.erase(id)
			_fired_held.erase(id)
			if s >= 0.5 and now_ms - int(_said_ms.get(id, -1000000)) >= 1000:
				_said_ms[id] = now_ms
				ProofScript.raw("gesture_match name=%s s=%.2f fired=false" % [_word(id), s])
			continue
		if not _above_ms.has(id):
			_above_ms[id] = now_ms
		if due.is_empty() and not _fired_held.has(id) and now_ms - int(_above_ms[id]) >= HOLD_MS \
				and now_ms - _last_fire_ms >= COOLDOWN_MS:
			var e: Dictionary = RemoteMap.customs()[id]
			_fired_held[id] = true
			_last_fire_ms = now_ms
			fires += 1
			due = {"id": id, "name": String(e.name), "action": String(e.action), "target": String(e.get("target", RemoteMap.ME)), "s": s}
			last_fire = due.duplicate()
			last_fire["window"] = pwin if p_ids.has(id) else win
			ProofScript.raw("gesture_match name=%s s=%.2f fired=true" % [_word(id), s])
	return due


static func _word(id: String) -> String:
	return RemoteMap.word(id).replace(" ", "_")


## The person's yes / no on the last fire: the window taught once more, the column saved.
## {ok, line}.
func reward(yes: bool) -> Dictionary:
	if last_fire.is_empty():
		return {"ok": false, "line": "Nothing to answer."}
	var id: String = String(last_fire.id)
	var r: Dictionary = skills.teach_window(skill_of(id), 0, last_fire.window, C, "yes" if yes else "no")
	ProofScript.raw("gesture_reward name=%s r=%s" % [_word(id), "+1" if yes else "-1"])
	var nm: String = String(last_fire.name)
	last_fire = {}
	if not bool(r.get("ok", false)):
		return {"ok": false, "line": String(r.get("reason", "not taught"))}
	RemoteMap.set_columns(id, [r.column])
	return {"ok": true, "line": ("Good, I keep your %s." % nm) if yes else ("Sorry, that was not your %s." % nm)}
