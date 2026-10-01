class_name SkillLesson
extends Node

const _SkillContracts := preload("res://scripts/logic/brain/learning/skill_contracts.gd")
const _SkillWindow := preload("res://scripts/logic/brain/learning/skill_window.gd")
const _FlyConnectome := preload("res://scripts/logic/brain/fly_connectome.gd")
const _FlySkillMemory := preload("res://scripts/logic/brain/fly_skill_memory.gd")
const _SkillMemoryPolicy := preload("res://scripts/logic/brain/learning/skill_memory_policy.gd")
const _TeachingSupport := preload("res://scripts/logic/brain/learning/teaching_support.gd")
const _FlyRecall := preload("res://scripts/logic/brain/fly_recall.gd")
const _FlyHash := preload("res://scripts/logic/brain/fly_hash.gd")
## HAND-IN (brain may load only itself and q6; the frozen file preloaded
## core/msg.gd and named HexyTopic): the mesh's message schema, HexyMsg, set by
## scripts/integration/hand_ins.gd and read at publish time. Any object
## answering `sense(organ, door, t_ns, value, meta)`. None: a recognised or
## taught skill is still scored, remembered and returned exactly as before; it
## is just not announced on the bus.
static var msg_schema: Object = null
## HexyTopic.TOPIC_SENSE, as a literal (brain may not load mesh).
const BUS_TOPIC_SENSE := "/sense"

## P1 teach loop for a `kind = gesture` skill on one universal `[C,T]`
## channel set (universal skill contract §4). Wired in P1 to
## `LightAdapter` / `light.log_lux`, but nothing below reads the sensor: it
## only ever sees `hexy/skill-window/1` plus its raw values.
##
## FLY ALONE (decision 2026-09-22, night). `ffbrain-mb/1` (`FlySkillMemory`)
## is the ONLY engine in this path. There is no second scorer, no referee and
## no second verdict: the fly's `s`/`verdict` IS the lesson's verdict, the one
## the expression, the pulse, the observation row, the Receipt signature and
## `rolling_play` all read. `prototype_dtw` still exists as a file, but only
## as the OFFLINE ruler in `scratch/skill/replay_dumps.gd` -- it never runs
## inside a live lesson and the lesson stores no exemplar windows at all.
## It does not touch the frozen acceptance policy (confidence >= 0.8,
## margin >= 0.2) which lives in the coordinator/evaluator path and is
## reachable only through `sealed_test`. A `rolling_play` skill here may drive
## a purely visual creature expression (D6) and may NEVER produce a Receipt.
##
## **Ordering is mandatory: score first, absorb second.** `teach()` scores the
## new window against the column as it stands, writes the immutable
## `hexy/observation-log/1` entry with the user's yes/no, and only then lets
## the column move (`mb.teach()` enforces the same order internally).
## `_trace` records that order for the tests.
##
## With no pack the lesson is UNAVAILABLE: `mb_status` says why and `score()`
## answers `unsure` with that reason. It never falls back to a second engine.

signal state_changed(snapshot: Dictionary)
signal observation_logged(observation: Dictionary)

const KIND := "gesture"
const MAX_EXEMPLARS := _SkillContracts.DEFAULT_MAX_EXEMPLARS
const HALF_LIFE_DAYS := _SkillContracts.DEFAULT_HALF_LIFE_DAYS
const ROLLING_N := _SkillContracts.ROLLING_PLAY_N
const CONSENT_KEY := _SkillContracts.CONSENT_KEY
const OBSERVATION_RING := 500
const TARGET_EXEMPLARS := 3

## N8 step 3 "Ask" -- how many recently scored windows the lesson keeps, with
## the code overlap each one had against the skill. Small on purpose: this is
## the creature's short memory of "what have I just been shown", not a store.
const ASK_RING := 16

## N8 step 4 -- the transport shape and the ceiling it must fit under. A skill
## is one sparse column plus a prototype window; if that does not fit in 4 KB
## the record is REFUSED with a reason, never truncated -- a half column would
## import silently and teach the pupil something nobody taught.
const SKILL_RECORD_VERSION := "hexy/mb-skill-record/1"
const SKILL_RECORD_MAX_BYTES := 4096

## N10 step 7 -- the bus organ/door a recognised skill is published under.
## `tarsi` because a taught gesture reaches the creature through the same
## contact channel a touch does; `skill` because it is not a touch.
const SENSE_ORGAN := "tarsi"
const SENSE_DOOR := "skill"

## N10 step 8 -- how many episodes the creature keeps. LRU beyond it.
const EPISODE_CAP := 256

## N10 step 6 -- the "[knows: ...]" line's ceiling, the same 60 the mb line
## lives under: a 0.6B model gets one short line about what it can do.
const KNOWS_LINE_MAX := 60

## N10 step 6 -- the width the name codes live in, the GTE embedding's own.
const NAME_VECTOR_DIM := 768

var skill_id := "skill-shadow-wave"
var skill_name := "shadow wave"

## The fly mushroom-body column -- the ONLY engine (decision 2026-09-22,
## night). `null` until a pack is found; then `mb_status` is "ready", else
## "unavailable:<reason>" and the lesson is unavailable: it scores `unsure`
## with that reason and never reaches for a second engine.
var mb: _FlySkillMemory = null
var mb_status := "unavailable:not_loaded"
var _mb_pack_dir_override := ""
var _mb_configured := false
var _last_mb_score: Dictionary = {}

## N8 step 3 -- the ring of windows seen in THIS lesson session: for each, the
## code overlap mb measured against the skill and what the human said about it
## (empty while nobody has said anything yet). See ask_counterexample().
var _ask_ring: Array = []
var _windows_seen := 0
## The verdict the creature last acted on, from score() as well as teach();
## `_last_score` only ever holds a taught one.
var _last_verdict := ""
## N8 step 10: the name a HUMAN confirmed for this column. Empty until then --
## `qwen_menu()` asks for one while it is, and only a confirmed name ever
## reaches the record wrapper. mb's own export never carries it.
var _confirmed_name := ""

## N8 step 4 -- the mesh, when a caller has one. Optional: a lesson with no
## mesh teaches exactly as before, it just cannot ship or receive a column.
var _wmn: Object = null

## N8 step 7 (knob 3) -- the living brain, when a caller has one. Optional:
## a lesson with no brain teaches with `reward_gain = 1.0` exactly as before.
## Only `dan_drive()` is ever read off it, at teach time, never stored.
var _brain: Object = null

## N10 step 7 -- the bus a recognised skill is announced on, when a caller has
## one. Duck typed: anything with `publish(topic, msg)` (a `HexyTopic`) will
## do, and with nothing attached the lesson is silent exactly as before.
var _topic: Object = null

## N10 step 6 -- the embedder that turns a CONFIRMED NAME into a vector, when
## one is loaded. Duck typed on `embed(text) -> PackedFloat32Array`. Names are
## the only place words ever meet the fly, and even here the vector is only
## ever a recall key: text never scores a window.
var _embedder: Object = null

## N10 step 8 -- what this creature felt and when, keyed by the window's KC
## code. Capped, LRU. Created on demand so a lesson nobody ever recognises
## anything in allocates nothing.
var _episodes: _FlyRecall = null

## N10 step 6 -- the names this creature has had confirmed, under the sparse
## code of the name itself, so a peer's word can find a column here.
var _names: _FlyRecall = null
var _name_ids: Dictionary = {}

var _consent := false
var _revision := 0
var _channels := 0
var _samples := 0
var _rate_hz := 0.0
var _channel_ids: Array = []
var _channel_manifest: Array = []
var _feature_manifest_hash := ""
## How many YES / NO windows this lesson has taught. Counters, not a store:
## the fly keeps the window in its column, not on the shelf.
var _yes_count := 0
var _no_count := 0
var _observations: Array = []
var _trace: Array[String] = []
var _last_score: Dictionary = {}
var _error: Dictionary = {}
var _now_days := 0.0
var _seq := 0


func configure(new_skill_id: String, new_skill_name: String) -> void:
	skill_id = new_skill_id
	skill_name = new_skill_name
	_emit()


## Test seam: forces the mushroom-body engine to load a specific pack dir
## (e.g. the toy pack) instead of `FlyConnectome.resolve_pack_dir()`. Must be
## called before the first `teach()` to take effect.
func set_mb_pack_dir_for_test(dir: String) -> void:
	_mb_pack_dir_override = dir
	_mb_configured = false
	mb = null
	mb_status = "unavailable:not_loaded"


func set_consent(granted: bool) -> void:
	_consent = granted
	_emit()


func consent_granted() -> bool:
	return _consent


## Injected clock, in days, for decay. Tests drive it; the app advances it
## from wall time at lesson open only (decay prunes exemplars, never moves a
## threshold).
func set_now_days(value: float) -> void:
	_now_days = value


func revision() -> int:
	return _revision


## How many YES windows have been taught (no window is kept).
func exemplar_count() -> int:
	return _yes_count


## How many NO windows have been taught (no window is kept).
func background_count() -> int:
	return _no_count


func observations() -> Array:
	return _observations.duplicate(true)


## Ordered record of what happened inside teach(): "score", "log", "absorb".
func trace() -> Array:
	return _trace.duplicate()


func clear_trace() -> void:
	_trace.clear()


func reset() -> void:
	_revision = 0
	_channels = 0
	_samples = 0
	_rate_hz = 0.0
	_channel_ids.clear()
	_feature_manifest_hash = ""
	_yes_count = 0
	_no_count = 0
	_observations.clear()
	_trace.clear()
	_last_score.clear()
	_error.clear()
	mb = null
	mb_status = "unavailable:not_loaded"
	_mb_configured = false
	_last_mb_score.clear()
	_ask_ring.clear()
	_windows_seen = 0
	_last_verdict = ""
	_episodes = null
	_names = null
	_name_ids.clear()
	_confirmed_name = ""
	_emit()


func last_error() -> Dictionary:
	return _error.duplicate(true)


# --- scoring ------------------------------------------------------------

## Scores a raw `[C,T]` window against the CURRENT column. Never mutates.
##
## The fly's own result at top level -- `s`, `verdict`, `matched`, `s_plus`,
## `s_minus`, `raw`, `bag` -- plus `mb` holding the engine's untouched dict.
## `verdict` is the lesson vocabulary (`recognized` / `unsure` / `no`) via
## `mb_verdict_to_lesson`. With no pack: `ok = false`, `verdict = "unsure"`
## and `reason = mb_status`. There is no fallback engine and no distance.
func score(values: PackedFloat32Array) -> Dictionary:
	if mb == null or not mb.ready():
		_last_verdict = "unsure"
		return {"ok": false, "verdict": "unsure", "reason": mb_status,
			"error": {"code": "mb_unavailable", "reason": mb_status},
			"s": 0.0, "matched": 0, "bag": 0, "revision": _revision}
	if values.size() != _channels * _samples:
		_last_verdict = "unsure"
		return {"ok": false, "verdict": "unsure", "reason": "window_shape_mismatch",
			"error": {"code": "window_shape_mismatch"},
			"s": 0.0, "matched": 0, "bag": 0, "revision": _revision}
	_last_mb_score = mb.score(skill_id, values)
	var scored := _lesson_score(_last_mb_score)
	# N8 step 3: remember this window and how much of its code is already the
	# skill's, so an unsure creature can ask for the most informative "no".
	_remember_window(values, "")
	# N10 steps 1, 7 and 8: a RECOGNISED window is a thing that happened to the
	# creature. It is worth dopamine, it is worth saying out loud on the bus,
	# and it is worth remembering when it happened. `unsure` and `no` are worth
	# none of the three -- nothing happened.
	if String(scored.get("verdict", "")) == "recognized":
		_on_recognized(values, float(scored.get("s", 0.0)))
	return scored


## The fly's dict, lifted into the lesson's vocabulary. The only translation
## is the verdict word; every number is the engine's own.
func _lesson_score(mb_score: Dictionary) -> Dictionary:
	var code: PackedInt32Array = mb_score.get("code", PackedInt32Array())
	var verdict := mb_verdict_to_lesson(String(mb_score.get("verdict", "")))
	_last_verdict = verdict
	return {
		"ok": true,
		"engine": String(mb_score.get("engine", "")),
		"verdict": verdict,
		"mb_verdict": String(mb_score.get("verdict", "")),
		"s": float(mb_score.get("s", 0.0)),
		"s_plus": float(mb_score.get("s_plus", 0.0)),
		"s_minus": float(mb_score.get("s_minus", 0.0)),
		"raw": float(mb_score.get("raw", 0.0)),
		"matched": int(mb_score.get("matched", 0)),
		"bag": code.size(),
		"quiet": bool(mb_score.get("quiet", false)),
		"revision": _revision,
		"mb": mb_score.duplicate(true),
	}


## mb speaks recognized / unsure / background; the lesson speaks recognized /
## unsure / no. "Nothing happened" and "not this skill" are both `no` here.
static func mb_verdict_to_lesson(verdict: String) -> String:
	match verdict:
		"recognized":
			return "recognized"
		"background":
			return "no"
		_:
			return "unsure"


func last_score() -> Dictionary:
	return _last_score.duplicate(true)


# --- teach loop ---------------------------------------------------------

func _pin_contract(window: Dictionary) -> String:
	var contract := _SkillWindow.window_contract(window)
	if _channels == 0:
		_channels = int(contract["C"])
		_samples = int(contract["T"])
		_rate_hz = float(contract["rate_hz"])
		_channel_ids = (contract["channels"] as Array).duplicate()
		_channel_manifest = (window.get("channels", []) as Array).duplicate(true)
		_feature_manifest_hash = String(window.get("feature_manifest_hash", ""))
		_init_mb(_channel_manifest)
		return ""
	if int(contract["C"]) != _channels or int(contract["T"]) != _samples:
		return "window_shape_mismatch"
	if String(window.get("feature_manifest_hash", "")) != _feature_manifest_hash:
		return "feature_manifest_hash_mismatch"
	return ""


## RESTORE (2026-09-23): pin the window contract from a skill record instead of
## a window, so `mb` mounts before any teach. The wrapper written by
## `export_skill_record()` carries `channels`, `samples`, `rate_hz`,
## `channel_ids`, `feature_manifest_hash` and the two maps `_init_mb` derives
## from a manifest (`circular`, `sd_floor`, keyed by channel index) -- the maps
## and not the manifest, because a manifest at [11,64] would push the record
## past SKILL_RECORD_MAX_BYTES. An older wrapper without them pins C/T from the
## inner skill and mounts with empty maps.
## Returns "" or a reason; a lesson already pinned to a different shape refuses.
func pin_from_record(record: Dictionary) -> String:
	var skill: Dictionary = record.get("skill", {}) as Dictionary
	var c := int(record.get("channels", skill.get("channels", 0)))
	var t := int(record.get("samples", skill.get("samples", 0)))
	if c <= 0 or t <= 0:
		return "no_contract"
	if _channels != 0:
		return "" if (c == _channels and t == _samples) else "window_shape_mismatch"
	_channels = c
	_samples = t
	_rate_hz = float(record.get("rate_hz", 0.0))
	_channel_ids = (record.get("channel_ids", []) as Array).duplicate()
	_channel_manifest = []
	_feature_manifest_hash = String(record.get("feature_manifest_hash", ""))
	_init_mb([])
	if mb == null:
		return mb_status
	mb.set_circular_channels(record.get("circular", {}) as Dictionary)
	mb.set_sd_floors(record.get("sd_floor", {}) as Dictionary)
	return ""


## Setup of THE engine, once the window contract is pinned. Any failure leaves
## `mb = null` and `mb_status = "unavailable:<reason>"`, which makes the whole
## lesson unavailable -- there is no second engine to fall back to.
func _init_mb(manifest: Array = []) -> void:
	if _mb_configured:
		return
	_mb_configured = true
	var dir: String = _mb_pack_dir_override
	if dir == "":
		dir = _FlyConnectome.resolve_pack_dir()
	if dir == "":
		mb = null
		mb_status = "unavailable:no_pack"
		return
	var candidate: _FlySkillMemory = _FlySkillMemory.new()
	if not candidate.load_pack(dir):
		mb = null
		mb_status = "unavailable:%s" % String(candidate.load_error)
		return
	candidate.configure(_channels, _samples, 8)
	if candidate.configure_error != "":
		mb = null
		mb_status = "unavailable:%s" % String(candidate.configure_error)
		return
	candidate.set_circular_channels(_FlySkillMemory.circular_map_from_manifest(manifest))
	candidate.set_sd_floors(_FlySkillMemory.sd_floor_from_manifest(manifest))
	mb = candidate
	mb_status = "ready"
	# N10 step 8: explain() grows `last_seen` only while a store is attached.
	if _episodes != null:
		mb.attach_episodes(_episodes)


## SHOW -> CREATURE TRIES -> USER SAYS -> ABSORB.
##
## `user_label` is `yes` (this was the gesture) or `no` (it was not). The
## observation is logged before the exemplar store changes and is never
## rewritten afterwards except for its own `absorbed` flag.
func teach(window: Dictionary, values: PackedFloat32Array, user_label: String) -> Dictionary:
	_error.clear()
	if not _consent:
		_error = {"code": "consent_required", "consent_key": CONSENT_KEY}
		return {"ok": false, "error": _error.duplicate()}
	if not ["yes", "no"].has(user_label):
		_error = {"code": "invalid_user_label"}
		return {"ok": false, "error": _error.duplicate()}
	if _SkillContracts.validate_window(window) != "":
		_error = {"code": _SkillContracts.validate_window(window)}
		return {"ok": false, "error": _error.duplicate()}
	var mismatch := _pin_contract(window)
	if mismatch != "":
		_error = {"code": mismatch}
		return {"ok": false, "error": _error.duplicate()}
	if values.size() != _channels * _samples:
		_error = {"code": "window_shape_mismatch"}
		return {"ok": false, "error": _error.duplicate()}
	if bool(window.get("unit_fixture", false)) and String(window.get("provenance", "")) != "fixture":
		_error = {"code": "fixture_provenance_mismatch"}
		return {"ok": false, "error": _error.duplicate()}

	if mb == null or not mb.ready():
		_error = {"code": "mb_unavailable", "reason": mb_status}
		return {"ok": false, "error": _error.duplicate()}

	# (1) SCORE against the column as it stands right now. `mb.teach()` scores
	# internally before it moves any weight and hands that score back.
	_trace.append("score")
	# N8 step 3: the ask ring measures overlap against the column as it stands
	# NOW, before mb.teach() moves a weight -- the same score-first ordering
	# the whole teach loop is built on.
	_remember_window(values, user_label)
	var taught_mb: Dictionary = mb.teach(skill_id, values, user_label, _reward_gain())
	if not bool(taught_mb.get("ok", false)):
		# The column did NOT move. Fly alone: there is no second engine to
		# absorb the window behind its back, so the lesson REFUSES loudly
		# instead of counting a teach that never happened (the Fold symptom:
		# "revision 3, mb yes=0 no=0" -- an empty_code window, silently eaten).
		_error = {"code": "mb_refused", "reason": String(taught_mb.get("error", "refused"))}
		push_warning("SkillLesson.teach refused by %s: %s" % [_FlySkillMemory.ENGINE, _error["reason"]])
		return {"ok": false, "error": _error.duplicate()}
	_last_mb_score = taught_mb.get("score", {}) as Dictionary
	var scored := _lesson_score(_last_mb_score)
	_last_score = scored.duplicate(true)

	# (2) LOG the test observation, immutable and pre-absorption.
	_trace.append("log")
	_seq += 1
	var observation := {
		"version": _SkillContracts.V_OBSERVATION_LOG,
		"observation_id": "obs-%s-%04d" % [skill_id, _seq],
		"skill_id": skill_id,
		"revision": _revision,
		"window_id": String(window["window_id"]),
		# The fly's own numbers: there is no distance and no second mark.
		"engine": _FlySkillMemory.ENGINE,
		"verdict": String(scored.get("verdict", "unsure")),
		"mb_verdict": String(scored.get("mb_verdict", "")),
		"s": float(scored.get("s", 0.0)),
		"matched": int(scored.get("matched", 0)),
		"bag": int(scored.get("bag", 0)),
		"user_label": user_label,
		"absorbed": false,
		"ts_mono": float(Time.get_ticks_msec()) / 1000.0,
		"exemplars_at_score": _yes_count,
		"engine_verdicts": {"mb": taught_mb.duplicate(true)},
	}
	_observations.append(observation)
	_observations = _SkillMemoryPolicy.trim_observation_log(_observations, OBSERVATION_RING)
	observation_logged.emit(observation.duplicate(true))

	# (3) ABSORB, strictly after the log entry exists. `mb.teach()` above
	# already moved the column; what lands here is the count the phase and
	# the panel read. No window is kept.
	_trace.append("absorb")
	if user_label == "yes":
		_yes_count += 1
		# N10 step 1: a human saying YES is an event in the creature's life,
		# not just an update to a column. The DAN fires on the pattern that was
		# live when it happened, which is what lets the habit tier learn WHEN
		# the human teaches while the skill column learns WHAT.
		_publish_skill_sense(float(taught_mb.get("s", 0.0)), "taught")
	else:
		_no_count += 1
	_revision += 1
	observation["absorbed"] = true

	_emit()
	return {"ok": true, "score": scored.duplicate(true),
		"observation": observation.duplicate(true), "revision": _revision}


## Undo the most recent teach, as far as a fly can: the column keeps what it
## learned (a dopamine step is not a shelf entry), so this only un-counts the
## window and marks the row. The observation log is immutable and keeps it.
## Returns `{"ok", "user_label", "window_id"}` or `{"ok": false}` when empty.
func undo_last() -> Dictionary:
	if _observations.is_empty():
		return {"ok": false, "error": {"code": "nothing_to_undo"}}
	for i in range(_observations.size() - 1, -1, -1):
		var obs: Dictionary = _observations[i]
		if not bool(obs.get("absorbed", false)) or bool(obs.get("undone", false)):
			continue
		var wid := String(obs.get("window_id", ""))
		var label := String(obs.get("user_label", ""))
		if label == "yes":
			_yes_count = maxi(0, _yes_count - 1)
		else:
			_no_count = maxi(0, _no_count - 1)
		obs["undone"] = true
		_revision += 1
		_last_score.clear()
		_emit()
		return {"ok": true, "user_label": label, "window_id": wid}
	return {"ok": false, "error": {"code": "nothing_to_undo"}}




# --- N10 steps 1, 6, 7, 8: what a recognised skill does to the creature ---

## Attach the sense bus (a `HexyTopic`, or anything with `publish`). Pass null
## to detach. N10 step 7: with one attached, a recognised skill becomes a
## `hexy/sense/1` event the 16 senses read like any other evidence.
func attach_senses(node: Object) -> void:
	_topic = node


## Attach the name embedder (anything with `embed(text)`). Pass null to
## detach. N10 step 6: without one (or with one answering empty) a confirmed
## name is kept under no vector -- known, never recalled by one -- and a lesson
## that never confirms a name builds nothing.
func attach_embedder(node: Object) -> void:
	_embedder = node


## The three consequences of a recognised window, in one place so score() and
## any future caller cannot get one of them and miss the others.
func _on_recognized(values: PackedFloat32Array, s: float) -> void:
	_last_recognized_ms = Time.get_unix_time_from_system() * 1000.0
	_publish_skill_sense(s, "recognized")
	_remember_episode(values, s)


## N15 §4 (additive, in-memory): wall ms of the last RECOGNISED window this
## session, -1 while none. Needs.motion_fading reads it through app.gd; a
## lesson restored from disk starts at -1 (nothing scored since boot).
var _last_recognized_ms: int = -1


func last_scored_ms() -> int:
	return _last_recognized_ms


## N10 step 7 -- the bus event. One `sense` message, `tarsi`/`skill`, value =
## the fly's own `s`, meta carrying the NAME (confirmed if there is one, the
## configured one otherwise) and the id. Senses that care read the name; no
## sense is obliged to, and one that does not is untouched.
## N10 step 1 / W10a: the same message is the DOPAMINE. `meta.event` is
## "recognized" or "taught"; the brain's `route_sense` turns it into the
## REWARDS entry of that name. The lesson never reaches the homeostat itself.
func _publish_skill_sense(s: float, event: String) -> void:
	if _topic == null or not _topic.has_method("publish") or msg_schema == null:
		return
	var t_ns: int = Time.get_ticks_usec() * 1000
	_topic.publish(BUS_TOPIC_SENSE, msg_schema.call("sense", SENSE_ORGAN, SENSE_DOOR, t_ns, s,
		{"name": skill_name_now(), "skill_id": skill_id, "event": event}))


## The name to say this skill by: the human-confirmed one when there is one,
## the configured display name otherwise. Never invented.
func skill_name_now() -> String:
	return _confirmed_name if _confirmed_name != "" else skill_name


## N10 step 8 -- one episode, under the window's own KC code. Not the text
## code: what recalls the moment later is FEELING SOMETHING SIMILAR, which is
## a fact about cells, not about words.
func _remember_episode(values: PackedFloat32Array, s: float) -> void:
	if mb == null or not mb.ready():
		return
	var explained: Dictionary = mb.explain(skill_id, values)
	var code: PackedInt32Array = explained.get("code", PackedInt32Array())
	if code.is_empty():
		return
	_episode_store().remember_code(
		_FlyRecall.code_from_indices(code, mb.kc_count()),
		skill_name_now(),
		{"name": skill_name_now(), "skill_id": skill_id, "s": s})


func _episode_store() -> _FlyRecall:
	if _episodes == null:
		# A tiny hasher: nothing in this store is ever keyed by a vector, so
		# the 768x2048 text wiring would be allocated and never read.
		_episodes = _FlyRecall.new(_FlyHash.new(8, 32, 4))
		_episodes.max_entries = EPISODE_CAP
		if mb != null:
			mb.attach_episodes(_episodes)
	return _episodes


## The episodes, oldest first, for tests and panels.
func episodes() -> Array:
	if _episodes == null:
		return []
	return _episodes.entries.duplicate(true)


## N10 step 8 -- when did this last feel like this. `{ts, name, s, similarity}`
## of the nearest prior episode, or `{}`. A pure read.
func last_seen(values: PackedFloat32Array) -> Dictionary:
	if mb == null or not mb.ready() or _episodes == null:
		return {}
	var explained: Dictionary = mb.explain(skill_id, values)
	var code: PackedInt32Array = explained.get("code", PackedInt32Array())
	if code.is_empty():
		return {}
	var rows: Array = _episodes.recall_code(
		_FlyRecall.code_from_indices(code, mb.kc_count()), 1)
	if rows.is_empty():
		return {}
	var row: Dictionary = rows[0]
	var meta: Dictionary = row.get("meta", {}) as Dictionary
	return {"ts": int(row.get("t", 0)), "name": String(meta.get("name", "")),
		"s": float(meta.get("s", 0.0)), "similarity": float(row.get("similarity", 0.0))}


# --- N10 step 6, the name bridge -----------------------------------------

## The vector for a name: the GTE embedder's when one is attached and answers
## with something usable (MnnRuntime.embed() answers EMPTY off device), and
## otherwise NOTHING -- an empty vector is absent, and no vector is invented.
## (port) The frozen file fell back to a hash-seeded "synthetic" vector here;
## that generator now lives with the tests (tests/brain/support/
## name_hash_embedder.gd) and is handed in through attach_embedder() by the
## tests that relied on it.
func _name_vector(name: String) -> PackedFloat32Array:
	if _embedder != null and _embedder.has_method("embed"):
		var v: PackedFloat32Array = _embedder.embed(name)
		if v.size() >= NAME_VECTOR_DIM:
			return v
	return PackedFloat32Array()


func _name_store() -> _FlyRecall:
	if _names == null:
		_names = _FlyRecall.new()
	return _names


## Remember (or refresh) the skill record summary under the NAME's code.
func _remember_name(name: String) -> void:
	var counts := {"yes": _yes_count, "no": _no_count}
	if mb != null and mb.ready():
		counts = mb.counts(skill_id)
	var payload := {"skill_id": skill_id, "name": name,
		"yes": int(counts["yes"]), "no": int(counts["no"]),
		"pack_hash": String(mb.pack_hash) if mb != null else ""}
	var store := _name_store()
	# One row per skill id: a renamed column replaces its own row rather than
	# leaving the creature claiming two names for one thing.
	if _name_ids.has(skill_id):
		var at: int = int(_name_ids[skill_id])
		if at >= 0 and at < store.entries.size():
			store.entries.remove_at(at)
	var vec := _name_vector(name)
	if vec.is_empty():
		# No embedding: the confirmed NAME is kept (a human said it, so
		# known_skills() and knows_line() still carry it) but under no vector,
		# so recall_skills() can never find it by one.
		payload["unkeyed"] = true
		store.entries.append({"text": name, "hash": PackedInt32Array(),
			"meta": payload, "t": int(Time.get_unix_time_from_system()), "used": 0})
	else:
		store.remember(name, vec, payload)
	_reindex_names()


func _reindex_names() -> void:
	_name_ids.clear()
	var store := _name_store()
	for i in range(store.entries.size()):
		var meta: Dictionary = (store.entries[i] as Dictionary).get("meta", {}) as Dictionary
		_name_ids[String(meta.get("skill_id", ""))] = i


## N10 step 6 -- what this creature knows, nearest to a query vector first.
## Rows are `{name, skill_id, yes, no, pack_hash, similarity}`. The vector is
## the CALLER's: a peer's embedder, this creature's, or a test's synthetic
## one. Text never scores a window; this only ever finds a record.
func recall_skills(query_vec: PackedFloat32Array, k: int = 5) -> Array:
	if _names == null:
		return []
	var out: Array = []
	if query_vec.is_empty():
		return out
	for row in _names.recall(query_vec, _names.entries.size()):
		var r: Dictionary = row
		var meta: Dictionary = r.get("meta", {}) as Dictionary
		if bool(meta.get("unkeyed", false)):
			continue  # kept under no vector: nothing to be near
		if out.size() >= k:
			break
		out.append({"name": String(r.get("text", "")),
			"skill_id": String(meta.get("skill_id", "")),
			"yes": int(meta.get("yes", 0)), "no": int(meta.get("no", 0)),
			"pack_hash": String(meta.get("pack_hash", "")),
			"similarity": float(r.get("similarity", 0.0))})
	return out


## Every name this creature has had confirmed, in the order they were
## confirmed, with the CURRENT teach counts (the record's counts are a
## snapshot; the column keeps moving after it).
func known_skills() -> Array:
	var out: Array = []
	if _names == null:
		return out
	for e in _names.entries:
		var meta: Dictionary = (e as Dictionary).get("meta", {}) as Dictionary
		var id := String(meta.get("skill_id", ""))
		var yes := int(meta.get("yes", 0))
		var no := int(meta.get("no", 0))
		if mb != null and mb.ready() and mb.has_skill(id):
			var c: Dictionary = mb.counts(id)
			yes = int(c["yes"])
			no = int(c["no"])
		out.append({"name": String((e as Dictionary).get("text", "")),
			"skill_id": id, "yes": yes, "no": no})
	return out


## N10 step 6 -- the ONE extra line the prompt may carry about what this
## creature can do: "[knows: wave 6/1, tap 3/0]", at most 60 characters, empty
## while no name has been confirmed. A pure read, like `mb_line()`: it moves
## nothing, and nothing the model says about it is ever evidence.
func knows_line() -> String:
	var known := known_skills()
	if known.is_empty():
		return ""
	var parts: Array[String] = ([] as Array[String])
	for item in known:
		var row: Dictionary = item
		var piece := "%s %d/%d" % [String(row["name"]), int(row["yes"]), int(row["no"])]
		var candidate: Array[String] = parts.duplicate()
		candidate.append(piece)
		if ("[knows: %s]" % ", ".join(candidate)).length() > KNOWS_LINE_MAX:
			break
		parts = candidate
	if parts.is_empty():
		return ""
	return "[knows: %s]" % ", ".join(parts)


# --- N8 step 3, ASK: the creature asks for a counterexample --------------

## Remembers one window's code overlap against the skill, keyed by the window
## itself so a WATCH score and the teach that follows it are one entry, not
## two. Only meaningful with `mb` mounted: overlap is a KC-code fact and there
## is no code space without a pack, so with no pack the ring stays empty and
## `ask_counterexample()` says nothing rather than guessing.
func _remember_window(values: PackedFloat32Array, user_label: String) -> void:
	if mb == null or not mb.ready():
		return
	var key := hash(values)
	for item in _ask_ring:
		var entry: Dictionary = item
		if int(entry["key"]) == key:
			if user_label != "":
				entry["user_label"] = user_label
			return
	var explained: Dictionary = mb.explain(skill_id, values)
	var code: PackedInt32Array = explained.get("code", PackedInt32Array())
	var hit: PackedInt32Array = explained.get("hit", PackedInt32Array())
	_windows_seen += 1
	_ask_ring.append({"key": key, "window_index": _windows_seen,
		"overlap": float(explained.get("overlap", 0.0)),
		"hit": hit.size(), "code": code.size(), "user_label": user_label})
	if _ask_ring.size() > ASK_RING:
		_ask_ring = _ask_ring.slice(_ask_ring.size() - ASK_RING)


## N8 step 3 -- on an UNSURE call, the informative next lesson is not another
## "yes": it is the window that already lights most of the skill's cells and
## that the human did NOT accept. Returns `{window_index, overlap, hint}`, or
## empty when there is nothing honest to ask for (no pack, not unsure, or no
## unaccepted window has overlapped at all yet). Qwen may narrate the hint;
## its text is never evidence, and it never chooses the window.
func ask_counterexample(for_skill_id: String = "") -> Dictionary:
	if for_skill_id == "":
		for_skill_id = skill_id
	if for_skill_id != skill_id:
		return {}
	if mb == null or not mb.ready():
		return {}
	if _last_verdict != "unsure":
		return {}
	var best: Dictionary = {}
	for item in _ask_ring:
		var entry: Dictionary = item
		if String(entry.get("user_label", "")) == "yes":
			continue
		if float(entry["overlap"]) <= 0.0:
			continue
		if best.is_empty() or float(entry["overlap"]) > float(best["overlap"]):
			best = entry
	if best.is_empty():
		return {}
	return {
		"skill_id": skill_id,
		"window_index": int(best["window_index"]),
		"overlap": float(best["overlap"]),
		"hint": "show me window %d again and tell me NO (%d of %d cells are already mine)"
			% [int(best["window_index"]), int(best["hit"]), int(best["code"])],
	}


## The ring, for tests and panels: newest last.
func ask_ring() -> Array:
	return _ask_ring.duplicate(true)


# --- N8 step 10, the bounded menu ----------------------------------------

## The AUTHORITATIVE request, computed here and nowhere else. The local Qwen
## may re-state it and choose the wording (`phrase_key`); it may not choose the
## request, and `TeachingSupport.validate_qwen_proposal` rejects any candidate
## whose `request_kind` is not letter-for-letter this one.
##
## The rules, in order: nothing scored yet is `none`; a QUIET window (no KC
## cleared the silence floor -- the phone is on the table) is `hold_still` and
## any other background window is `none`, so a still frame can never ask the
## human to show the gesture again; an `unsure` window asks for the most
## informative counterexample when the ask ring has one (`show_contrast`) and
## otherwise for a repeat (`show_again`); a recognised window whose column has
## no human-confirmed name asks for one; everything else is `none`.
func qwen_menu() -> Dictionary:
	var driving := _last_verdict
	var line := ""
	var counts := {"yes": 0, "no": 0}
	if mb != null and mb.ready():
		line = mb.mb_line(skill_id)
		counts = mb.counts(skill_id)
	var ask := ask_counterexample()
	var quiet := bool(_last_mb_score.get("quiet", false))
	var kind := "none"
	if driving == "":
		kind = "none"
	elif quiet:
		kind = "hold_still"
	elif driving == "no":
		kind = "none"
	elif driving == "unsure":
		kind = "show_contrast" if not ask.is_empty() else "show_again"
	elif driving == "recognized" and _confirmed_name == "":
		kind = "name_skill"
	return {"ok": true, "value": {
		"schema": _TeachingSupport.MENU_SCHEMA,
		"skill_id": skill_id,
		"phrase_key": _TeachingSupport.PHRASE_PLAIN,
		"request_kind": kind,
		"evidence": {
			"mb_line": line,
			"verdict": driving,
			"s": float(_last_mb_score.get("s", 0.0)),
			"yes": int(counts["yes"]),
			"no": int(counts["no"]),
			"counterexample": not ask.is_empty(),
		},
	}}


## The one line the prompt is allowed to carry about this skill: mb's own
## state line. Empty without a pack, so a creature with no mushroom body tells
## the model nothing it cannot prove. (The referee half is gone with the
## referee -- fly alone, decision 2026-09-22 night.)
func qwen_state_line() -> String:
	if mb == null or not mb.ready():
		return ""
	return mb.mb_line(skill_id)


## The human confirms a name for this column (the model may only propose one).
## Letters, digits and spaces, at most 24 characters, validated by the same
## rule the Qwen proposal is held to.
func confirm_skill_name(name: String) -> Dictionary:
	var error := _TeachingSupport.validate_skill_name(name)
	if error != "":
		return {"ok": false, "reason": error}
	_confirmed_name = name.strip_edges()
	# N10 step 6: the name is where words meet the fly, and the only thing the
	# word buys is a RECALL KEY -- the record summary filed under the name's
	# own sparse code. It never reaches a window and never moves a weight.
	_remember_name(_confirmed_name)
	_revision += 1
	_emit()
	return {"ok": true, "name": _confirmed_name}


func confirmed_skill_name() -> String:
	return _confirmed_name


# --- N8 step 4, TRANSPORT: creature to creature --------------------------

## Attach the mesh. Out: `send_skill_record()` puts a column on the air. In:
## every `skill_record` heard becomes an `import_skill_record()` attempt, which
## refuses on its own terms. Pass null to detach.
## N8 step 7 (knob 3) -- attach the living brain so teach() can read its DAN
## drive. Pass null to detach; detached is the pre-knob-3 lesson exactly.
func attach_brain(node: Object) -> void:
	_brain = node


func _reward_gain() -> float:
	if _brain != null and _brain.has_method("dan_drive"):
		return _FlyConnectome.reward_gain_for_dan(float(_brain.dan_drive()))
	return 1.0


func attach_wmn(node: Object) -> void:
	if _wmn != null and _wmn.has_signal("skill_record") \
			and _wmn.skill_record.is_connected(_on_wmn_skill_record):
		_wmn.skill_record.disconnect(_on_wmn_skill_record)
	_wmn = node
	if _wmn != null and _wmn.has_signal("skill_record") \
			and not _wmn.skill_record.is_connected(_on_wmn_skill_record):
		_wmn.skill_record.connect(_on_wmn_skill_record)


## How the mesh names this creature: the fabric id, the same string a peer sees
## as `who`. Empty when no mesh is attached -- a record made off-mesh is
## honestly anonymous rather than signed with an invented name.
func peer_id() -> String:
	if _wmn != null and _wmn.has_method("fabric_id"):
		return String(_wmn.fabric_id())
	return ""


## N8 step 4 -- the shippable skill: `mb.export_skill()` wrapped in who sent it
## and when. Returns `{ok, record, bytes}` or `{ok: false, reason}`. Over
## `SKILL_RECORD_MAX_BYTES` it REFUSES: nothing is dropped to make it fit.
func export_skill_record(for_skill_id: String = "") -> Dictionary:
	if for_skill_id == "":
		for_skill_id = skill_id
	if mb == null or not mb.ready():
		return {"ok": false, "reason": "no_pack"}
	var skill: Dictionary = mb.export_skill(for_skill_id)
	if skill.is_empty():
		return {"ok": false, "reason": "unknown_skill"}
	var record := {
		"version": SKILL_RECORD_VERSION,
		"skill_id": for_skill_id,
		"from_peer": peer_id(),
		"ts": int(Time.get_unix_time_from_system()),
		"skill": skill,
	}
	# N8 step 10: the human-confirmed name rides on the WRAPPER, never inside
	# mb's export -- a column is cells and weights, not a word.
	if _confirmed_name != "" and for_skill_id == skill_id:
		record["name"] = _confirmed_name
	# RESTORE: the window contract rides on the wrapper too, so a lesson can be
	# re-pinned from disk before it ever sees a window (`pin_from_record`).
	record["channels"] = _channels
	record["samples"] = _samples
	record["rate_hz"] = _rate_hz
	record["feature_manifest_hash"] = _feature_manifest_hash
	record["channel_ids"] = _channel_ids.duplicate()
	record["circular"] = _FlySkillMemory.circular_map_from_manifest(_channel_manifest)
	record["sd_floor"] = _FlySkillMemory.sd_floor_from_manifest(_channel_manifest)
	var bytes := JSON.stringify(record).to_utf8_buffer().size()
	if bytes > SKILL_RECORD_MAX_BYTES:
		return {"ok": false, "reason": "record_too_large", "bytes": bytes,
			"max_bytes": SKILL_RECORD_MAX_BYTES}
	assert(bytes <= SKILL_RECORD_MAX_BYTES)
	return {"ok": true, "record": record, "bytes": bytes}


## Export and put on the air in one move. `{ok, bytes}` or `{ok: false, reason}`.
func send_skill_record(for_skill_id: String = "") -> Dictionary:
	var made := export_skill_record(for_skill_id)
	if not bool(made.get("ok", false)):
		return made
	if _wmn == null or not _wmn.has_method("send_skill_record"):
		return {"ok": false, "reason": "no_mesh"}
	if not bool(_wmn.send_skill_record(made["record"])):
		return {"ok": false, "reason": "mesh_refused"}
	return {"ok": true, "bytes": int(made["bytes"])}


func _on_wmn_skill_record(who: String, record: Dictionary) -> void:
	import_peer_skill_record(who, record)


## X1 -- the mesh door. A record heard from `who` is trusted only as far as the
## transport vouches: a `from_peer` naming anyone else is refused (spoof), the
## column is filed under "peer/<who>/<skill_id>" so it can never replace a
## local lesson, and a peer's name is never auto-confirmed here.
func import_peer_skill_record(who: String, record: Dictionary) -> Dictionary:
	if who == "":
		return {"ok": false, "reason": "no_sender"}
	var claimed := String(record.get("from_peer", ""))
	if claimed != "" and claimed != who:
		return {"ok": false, "reason": "from_peer_mismatch"}
	var skill: Dictionary = (record.get("skill", {}) as Dictionary).duplicate(true)
	var raw_id := String(record.get("skill_id", skill.get("skill_id", "")))
	if raw_id == "" or skill.is_empty():
		return {"ok": false, "reason": "no_skill"}
	var ns_id := peer_skill_id(who, raw_id)
	skill["skill_id"] = ns_id
	var safe := record.duplicate(true)
	safe["skill"] = skill
	safe["skill_id"] = ns_id
	safe["from_peer"] = who
	safe.erase("name")
	return import_skill_record(safe)


static func peer_skill_id(who: String, raw_id: String) -> String:
	return "peer/%s/%s" % [who, raw_id]


## N8 step 4 -- absorb a column another creature taught. `{ok, reason}`.
##
## A pupil WITHOUT the pack refuses ("no_pack") and does not degrade to a
## lesser tier: the KC code space would not be the same space, so the weights
## would name cells that do not exist here. Everything else is
## `mb.import_skill()`'s own gate (engine, pack hash, seed, C/T, KC count).
##
## On success a provenance row goes into the observation log, the same log and
## the same way a score or a teach writes one, and the pupil's own "yes"/"no"
## keep moving the column afterwards -- a skill is refined by import, never
## frozen by it.
func import_skill_record(record: Dictionary) -> Dictionary:
	if String(record.get("version", "")) != SKILL_RECORD_VERSION:
		return {"ok": false, "reason": "version_mismatch"}
	var skill: Dictionary = record.get("skill", {}) as Dictionary
	if skill.is_empty():
		return {"ok": false, "reason": "no_skill"}
	if mb == null and _channels == 0:
		var pinned := pin_from_record(record)
		if pinned != "" and mb == null:
			return {"ok": false, "reason": pinned}
	if mb == null or not mb.ready():
		return {"ok": false, "reason": "no_pack"}
	var imported: Dictionary = mb.import_skill(skill)
	if not bool(imported.get("ok", false)):
		return {"ok": false, "reason": String(imported.get("error", "refused"))}
	var id := String(imported.get("skill_id", record.get("skill_id", "")))
	# RESTORE: the lesson's own column comes back with its counts, so the
	# studio's WATCH gate reads what was taught, not 0/3. A peer's skill under
	# another id leaves this lesson's counters alone.
	if id == skill_id and not id.begins_with("peer/"):
		_yes_count = maxi(_yes_count, int(skill.get("yes", 0)))
		_no_count = maxi(_no_count, int(skill.get("no", 0)))
		if _confirmed_name == "" and String(record.get("name", "")) != "":
			_confirmed_name = String(record.get("name", ""))
	_log_provenance(id, record, skill)
	_revision += 1
	_emit()
	return {"ok": true, "skill_id": id, "reason": "",
		"nonzero": int(imported.get("nonzero", 0))}


## The import's own row in `hexy/observation-log/1`: who this skill came from,
## over which pack, and what it had been taught before it left them. It carries
## no `user_label` and no verdict, because nobody was tested -- `rolling_play`
## therefore skips it (see rolling_play()).
func _log_provenance(id: String, record: Dictionary, skill: Dictionary) -> void:
	_seq += 1
	var observation := {
		"version": _SkillContracts.V_OBSERVATION_LOG,
		"observation_id": "obs-%s-%04d" % [skill_id, _seq],
		"kind": "import",
		"skill_id": id,
		"from_peer": String(record.get("from_peer", "")),
		"pack_hash": String(skill.get("pack_hash", "")),
		"yes": int(skill.get("yes", 0)),
		"no": int(skill.get("no", 0)),
		"ts": int(record.get("ts", 0)),
		"revision": _revision,
		"ts_mono": float(Time.get_ticks_msec()) / 1000.0,
	}
	_observations.append(observation)
	_observations = _SkillMemoryPolicy.trim_observation_log(_observations, OBSERVATION_RING)
	observation_logged.emit(observation.duplicate(true))


# --- rolling play (display only, never an acceptance gate) --------------

## Trailing `N = 20` first-contact observations with a Wilson 95% interval.
## `rolling_play` never activates anything (§4/§5).
func rolling_play() -> Dictionary:
	var recent: Array = _observations
	if recent.size() > ROLLING_N:
		recent = recent.slice(recent.size() - ROLLING_N)
	var yes_total := 0
	var yes_hits := 0
	var no_total := 0
	var no_false := 0
	for item in recent:
		var observation: Dictionary = item
		# N8 step 4: a provenance row is not a trial. Nobody was shown
		# anything, so it may never move a recall interval.
		if String(observation.get("kind", "")) == "import":
			continue
		var recognized := String(observation.get("verdict", "")) == "recognized"
		if String(observation.get("user_label", "")) == "yes":
			yes_total += 1
			if recognized:
				yes_hits += 1
		else:
			no_total += 1
			if recognized:
				no_false += 1
	var interval := _SkillContracts.wilson_interval(yes_hits, yes_total)
	# n counts TRIALS, which before N8 step 4 was every row in the window; a
	# provenance row is not one, hence the sum rather than the ring size.
	return {"mode": _SkillContracts.ROLLING_PLAY_MODE, "n": yes_total + no_total,
		"recall": float(interval["point"]), "recall_low": float(interval["low"]),
		"recall_high": float(interval["high"]),
		"false_rate": (float(no_false) / float(no_total)) if no_total > 0 else 0.0,
		"yes_n": yes_total, "no_n": no_total, "may_activate": false}


## The only expression this lesson authorizes: visual, never a Receipt (D6).
## The pose is the FLY's, and only the fly's: the base from its verdict, the
## intensity bucket ("-faint"/"-warm"/"-bright") from its liking `s`. With no
## pack there is no pose but `idle`.
func expression() -> String:
	var verdict := String(_last_score.get("verdict", ""))
	var base := "idle"
	match verdict:
		"recognized":
			base = "delight"
		"unsure":
			base = "hesitate"
		"no":
			base = "idle"
		_:
			base = "idle"
	if mb != null and mb.ready() and not _last_mb_score.is_empty():
		var s := float(_last_mb_score.get("s", 0.0))
		var bucket := "faint"
		if s >= 0.5:
			bucket = "bright"
		elif s >= 0.1:
			bucket = "warm"
		return "%s-%s" % [base, bucket]
	return base


func snapshot() -> Dictionary:
	var rolling := rolling_play()
	var phase := "consent"
	if _consent:
		if _yes_count < TARGET_EXEMPLARS:
			phase = "teaching"
		else:
			phase = "playing"
	return {"skill_id": skill_id, "skill_name": skill_name, "kind": KIND,
		"consent_key": CONSENT_KEY, "consent": _consent, "phase": phase,
		"revision": _revision, "exemplars": _yes_count,
		"target_exemplars": TARGET_EXEMPLARS, "max_exemplars": MAX_EXEMPLARS,
		"background": _no_count,
		"window_contract": {"C": _channels, "T": _samples, "rate_hz": _rate_hz,
			"channels": _channel_ids.duplicate()},
		"feature_manifest_hash": _feature_manifest_hash,
		"engine": _FlySkillMemory.ENGINE,
		"last_verdict": String(_last_score.get("verdict", "")),
		"expression": expression(), "rolling_play": rolling,
		"evaluation_mode": _SkillContracts.ROLLING_PLAY_MODE,
		"may_request_receipt": false, "error": _error.duplicate(true),
		"mb_status": mb_status,
		# N8 step 3 -- the counterexample request, or {} when there is nothing
		# honest to ask for. The panel renders it as one line.
		"ask": ask_counterexample(),
		"mb_s": float(_last_mb_score.get("s", 0.0)) if not _last_mb_score.is_empty() else 0.0,
		"mb_matched": int(_last_mb_score.get("matched", 0)) if not _last_mb_score.is_empty() else 0,
		"mb_bag": int((_last_mb_score.get("code", PackedInt32Array()) as PackedInt32Array).size()) if not _last_mb_score.is_empty() else 0,
		"mb_verdict": String(_last_mb_score.get("verdict", "")) if not _last_mb_score.is_empty() else ""}


func _emit() -> void:
	state_changed.emit(snapshot())
