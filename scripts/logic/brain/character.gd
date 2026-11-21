class_name Character
extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
## B4: the figure and levels read cells. No stored fills or independent decay.
const LinesScript = preload("res://scripts/logic/brain/lines.gd")
const FlyBrainScript = preload("res://scripts/logic/brain/fly_brain.gd")
const FlyStageScript = preload("res://scripts/logic/brain/fly_stage.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const FlyConductanceScript = preload("res://scripts/logic/brain/fly_conductance.gd")
signal line_opened(line: int)
signal line_closed(line: int)
signal refused(why: String)
signal spoke(text: String)
const NEED_COUNT: int = 6
const OPEN_THRESHOLD: float = 0.5
const CHANGING_BAND: float = 0.15
# Old callers' seat names; these are read-only aliases, not needs.
const LINE_BODY: int = 0
const LINE_FOOD: int = 1
const LINE_BREATH: int = 2
const LINE_REST: int = 3
const LINE_FOCUS: int = 4
const LINE_CONNECTION: int = 5
const NEED_NAMES: Array[String] = Spine.LINE_IDS
const ATTESTED: String = "attested"
var fly_brain: RefCounted = null
var fly_stage: RefCounted = null
var _ffbrain_why: String = ""
var _last_tick_ms: int = -1
var _was_open: Array = [null, null, null, null, null, null]
var _fed: Array[bool] = [false, false, false, false, false, false]
var _absent: RefCounted = LinesScript.new()
var mushroom_body: RefCounted:
	get: return fly_brain.mushroom_body if fly_brain != null else null
var giant_fiber: RefCounted:
	get: return fly_brain.giant_fiber if fly_brain != null else null
var circadian_clock: RefCounted:
	get: return fly_brain.circadian_clock if fly_brain != null else null
var central_complex: RefCounted:
	get: return fly_brain.central_complex if fly_brain != null else null
var optic_lobe: RefCounted:
	get: return fly_brain.optic_lobe if fly_brain != null else null

func _init() -> void:
	# THE TIER IS CHOSEN HERE AND NOWHERE ELSE. A pack on disk means the real
	# connectome; no pack means the five sketch circuits, which are the
	# fallback and not a lesser brain. Nothing above this line learns which ran:
	# both answer feed(), bus_tick(), state() and startled identically.
	_ffbrain_why = FlyConnectomeScript.why_unavailable()
	if _ffbrain_why == "":
		var real: RefCounted = FlyConnectomeScript.new()
		# A pack on disk is not a loaded network: a corrupt weights.csr fails
		# both the native and the reference loader. Only n>0 keeps the tier.
		if real.is_loaded():
			fly_brain = real
		else:
			_ffbrain_why = "load-failed:%s" % real.load_error()
			fly_brain = FlyBrainScript.new()
	else:
		fly_brain = FlyBrainScript.new()
	fly_stage = FlyStageScript.new()
	fly_brain.startled.connect(_on_giant_fiber_startled)


## (bg1) The catch-up on return begins (on) or ends (off): the connectome tier
## settles the time away it could not live; the sketch tier owes nothing.
func catch_up(on: bool) -> void:
	if fly_brain is FlyConnectomeScript:
		(fly_brain as FlyConnectomeScript).catch_up(on)


## "real" when the connectome tier is live, "sketch" when the five circuits are.
func ffbrain_tier() -> String:
	return "real" if _ffbrain_why == "" else "sketch"


## Why the connectome tier is not live. "" when it is.
func ffbrain_why() -> String:
	return _ffbrain_why


## One sensory sample, one step of the whole fly brain.
func feed_senses(sample: Dictionary, dt_sec: float) -> void:
	if fly_brain != null:
		fly_brain.feed(sample, dt_sec)
		_brain_steps += 1


## How many times the fly brain has been stepped (feed_senses or bus_tick).
## Read-only; a counter, never a control.
var _brain_steps: int = 0

func brain_steps() -> int:
	return _brain_steps


## Something happened that the mushroom body should learn from. See
## FlyBrain.REWARDS for the names. Returns the valence that was applied.
func reward_event(kind: String) -> float:
	if fly_brain == null:
		return 0.0
	var valence: float = float(fly_brain.reward_event(kind))
	if fly_stage != null:
		fly_stage.note_reward(valence)
	return valence


func readout() -> RefCounted:
	return fly_brain.line_readout if fly_brain != null and fly_brain.get("line_readout") != null else _absent

func get_neuromodulators() -> Dictionary:
	var out: Dictionary = {}
	for i in range(6):
		if get_fullness(i) != null:
			var row: Dictionary = readout().table[i]
			out[String(row.get("chemistry", row.get("chemical", ""))).to_lower()] = get_fullness(i)
	return out

func get_fly_state() -> Dictionary:
	var out: Dictionary = fly_brain.state() if fly_brain != null else {}
	out.merge(get_neuromodulators(), true)
	# The heading read and sent is the fused bearing (gyro at once, compass 2 s pull).
	var bearing: Variant = fly_brain.get("bearing_rad") if fly_brain != null else null
	if bearing is float: out["heading_rad"] = null if is_nan(bearing) else bearing
	return out

func _on_giant_fiber_startled(_intensity: float, _reason: String) -> void:
	if fly_stage != null:
		fly_stage.note_startle()

func tick(now_ms: int) -> void:
	_last_tick_ms = now_ms

func rebase_clock() -> void:
	_last_tick_ms = -1

func _sync_open_state() -> void:
	var current: Array = readout().opened()
	for i in range(6):
		if current[i] != null and current[i] != _was_open[i]:
			if current[i]: line_opened.emit(i + 1)
			else: line_closed.emit(i + 1)
	_was_open = current

func stimulate(line: int, source: String) -> Dictionary:
	if line < 1 or line > 6:
		return {"ok": false, "reason": "no such line"}
	if fly_brain == null or fly_brain.get("line_input") == null or get_fullness(line - 1) == null:
		return {"ok": false, "reason": "no cells for this line"}
	if source.is_empty():
		return {"ok": false, "reason": "no sensed source"}
	var key: String = String(readout().table[line - 1].key)
	fly_brain.line_input[key] = 6.0
	_fed[line - 1] = true
	return {"ok": true, "reason": "cell input queued"}

func fed(line0: int) -> bool:
	return line0 >= 0 and line0 < 6 and _fed[line0]

func get_fullness(line0: int) -> Variant:
	return readout().levels[line0] if line0 >= 0 and line0 < 6 else null

func is_open(line: int) -> Variant:
	return readout().opened()[line - 1] if line >= 1 and line <= 6 else null

func lines() -> Variant:
	return readout().figure()

func hexagram_text_key() -> String:
	var out: String = ""
	for opened: Variant in readout().opened():
		out += "?" if opened == null else ("1" if opened else "0")
	return out

func changing_line(_now_ms: int) -> Variant:
	var best: int = -1
	var distance: float = CHANGING_BAND
	for i in range(6):
		var level: Variant = get_fullness(i)
		if level == null: continue
		var d: float = absf(float(level) - OPEN_THRESHOLD)
		if d < distance or (d == distance and best >= 0 and String(readout().table[i].key) < String(readout().table[best].key)):
			distance = d
			best = i
	if best >= 0:
		return best + 1
	for level: Variant in readout().levels:
		if level != null:
			return 0
	return null

func vitality() -> Variant:
	var total: float = 0.0
	for level: Variant in readout().levels:
		if level == null:
			return null
		total += float(level)
	return total / 6.0

func mood() -> Variant:
	var known: Variant = vitality()
	if known == null:
		return null
	var v: float = float(known)
	return "radiant" if v >= 0.75 else ("steady" if v >= 0.5 else ("quiet" if v >= 0.25 else "sluggish"))

func to_q6_bias(incorporate_habits: bool = true, coupling_dt_sec: float = 0.0) -> PackedFloat64Array:
	# (lg1) the retired character 358: the base bias is FlyConductance's, over
	# the levels as they stand (dt 0) or one coupling step ahead (dt > 0).
	var levels: Array = coupled_levels(coupling_dt_sec) if coupling_dt_sec > 0.0 else readout().levels
	var out: PackedFloat64Array = FlyConductanceScript.to_q6_bias(levels)
	if incorporate_habits and fly_brain != null:
		var habits: Array[float] = fly_brain.predict_habit_bias() if fly_brain.has_method("predict_habit_bias") else mushroom_body.predict_habit_bias()
		for i in range(mini(out.size(), habits.size())):
			if is_finite(out[i]):
				out[i] = clampf(out[i] * 0.85 + habits[i] * 0.15, -1.0, 1.0)
	return out

## (lg1) THE CONDUCTANCE COUPLING, the retired character 234. There it wrote
## the six fills; here the levels are the cells' (B4) and nothing writes them,
## so the coupling is read, not stored: the six levels one coupling step of
## `dt_sec` ahead, null where a line has no cells. The Q6 bias (the habits
## edge Pacing.habit_bias takes) reads it through to_q6_bias(.., dt_sec).
func coupled_levels(dt_sec: float) -> Array:
	return FlyConductanceScript.step_coupling(readout().levels, dt_sec)


func fly_neuromodulator(line0: int) -> Dictionary:
	return readout().table[line0].duplicate(true) if line0 >= 0 and line0 < 6 else {}

func to_dict() -> Dictionary:
	return {"schema": 3, "levels": readout().levels.duplicate(), "restart": "cells at rest"}

func from_dict(_d: Dictionary) -> void:
	# Old need snapshots cannot write cell rates. A launch starts with its cells.
	pass

const BUS_TOPIC_SENSE: String = Spine.RADIO.topic_sense
const BUS_TOPIC_BODY: String = Spine.RADIO.topic_body
const BUS_TOPIC_PHASE: String = Spine.RADIO.topic_phase
var bus: RefCounted = null
var _bus_sub: int = -1

func attach_bus(topic: RefCounted) -> void:
	detach_bus()
	bus = topic
	if bus != null:
		_bus_sub = int(bus.subscribe(BUS_TOPIC_SENSE, Callable(self, "_on_sense")))

func detach_bus() -> void:
	if bus != null and _bus_sub >= 0: bus.unsubscribe(_bus_sub)
	bus = null
	_bus_sub = -1

func _on_sense(msg: Dictionary) -> void:
	route_sense(msg)

func route_sense(msg: Dictionary) -> String:
	if String(msg.get("kind", "")) != "sense" or fly_brain == null:
		return ""
	var organ: String = String(msg.get("organ", ""))
	var skill_kind: String = FlyBrainScript.skill_reward_kind(msg)
	if skill_kind != "":
		reward_event(skill_kind)
		return organ
	if organ == "tarsi":
		return "" # A touch is not a sensed act and cannot write a line.
	return String(fly_brain.route_sense(msg))

## The longest step the physical consumers (the brain's decays, smoothing and
## integrators) take from one beat: the beat's own period. A phone asleep for
## minutes then beats once: the creature moves one second, the clock (fly_stage,
## the hour history, the stream's hour gate, the habit measures: all read the
## instants themselves, not this step) moves the whole gap.
const MAX_STEP_SEC: float = 1.0

## (b180, A22: the brain stepped once per motion row inside the ring tick, 0.7-1.3 s a beat)
## THE BRAIN'S QUEUE: every step, every routed sense and the beat's closing work are queued in
## their order and run by pump() within a per-frame budget. Nothing is dropped or merged:
## the same steps, with the same dt, in the same order; only the wall time they run at
## moves off the ring tick. defer_brain false (tests, the desktop) runs the queue at once.
var defer_brain: bool = false
var _queue: Array = []
var _queue_head: int = 0
## Total queued work done and the longest single item (us), for the cost line.
var pumped: int = 0
var pump_worst_us: int = 0


func bus_tick(now_ms: int, dt_sec: float = -1.0, halteres: Array = []) -> void:
	# B1: the time handed to the brain is the time that passed on the one
	# clock since the last beat -- none on the first beat, when nothing has
	# passed yet (it was one invented 16.6 ms frame).
	var prev_ms: int = _last_tick_ms
	var dt: float = dt_sec
	if dt <= 0.0:
		dt = minf(maxf(float(now_ms - _last_tick_ms) / 1000.0, 0.0), MAX_STEP_SEC) if _last_tick_ms >= 0 else 0.0
	tick(now_ms)
	brain_lock.lock()
	if fly_brain != null:
		if halteres.is_empty() or dt_sec > 0.0 or prev_ms < 0:
			for f in halteres:
				_queue.append([0, f])
			_queue.append([1, dt])
		else:
			var at: int = maxi(prev_ms, now_ms - int(MAX_STEP_SEC * 1000.0))
			for f in halteres:
				var t: int = clampi(int((f as Dictionary).get("t_ms", now_ms)), at, now_ms)
				if t > at:
					_queue.append([1, float(t - at) / 1000.0])
					at = t
				_queue.append([0, f])
			_queue.append([1, float(now_ms - at) / 1000.0])
	_queue.append([2, [now_ms, dt]])
	brain_lock.unlock()
	if not defer_brain:
		pump(-1)


## Runs queued brain work in order until `budget_us` is spent (-1: all of it).
## With the brain thread on, the steps and routed senses run there; this (the main thread)
## runs only a beat's closing work, once every step before it is done.
## Returns how many items are still waiting.
func pump(budget_us: int) -> int:
	var t0: int = Time.get_ticks_usec()
	while true:
		# (b181) the main thread never waits on the brain: busy, it tries next frame
		if not brain_lock.try_lock():
			main_wants = true
			break
		if _queue_head >= _queue.size():
			brain_lock.unlock()
			break
		var it: Array = _queue[_queue_head]
		if _thread != null and int(it[0]) != 2:
			brain_lock.unlock()
			break
		_queue_head += 1
		_run_item(it)
		_trim_queue()
		brain_lock.unlock()
		if budget_us >= 0 and Time.get_ticks_usec() - t0 >= budget_us:
			break
	return brain_waiting()


func _run_item(it: Array) -> void:
	var a: int = Time.get_ticks_usec()
	match int(it[0]):
		0:
			route_sense(it[1] as Dictionary)
		1:
			fly_brain.bus_tick(float(it[1]))
			_brain_steps += 1
		2:
			_close_beat(int(it[1][0]), float(it[1][1]))
	pumped += 1
	pump_worst_us = maxi(pump_worst_us, Time.get_ticks_usec() - a)


func _trim_queue() -> void:
	if _queue_head >= _queue.size():
		_queue.clear()
		_queue_head = 0
	elif _queue_head > 256:
		_queue = _queue.slice(_queue_head)
		_queue_head = 0


func brain_waiting() -> int:
	return _queue.size() - _queue_head


## (b180) THE BRAIN THREAD: the fly brain's steps on a core of their own. It takes one queued
## step or routed sense at a time under brain_lock (the main thread holds the same lock while
## the ring tick reads the brain), stops at a beat's close (the main thread's), and never
## skips or merges an item. stop_thread() joins it.
var brain_lock: Mutex = Mutex.new()
## (b181) set by the main thread when it found the lock busy: the brain thread steps aside
## for a moment after its current item so the main thread gets it next.
var main_wants: bool = false
var _thread: Thread = null
var _thread_run: bool = false


func start_thread() -> void:
	if _thread != null:
		return
	defer_brain = true
	_thread_run = true
	_thread = Thread.new()
	_thread.start(_thread_loop)


func stop_thread() -> void:
	if _thread == null:
		return
	brain_lock.lock()
	_thread_run = false
	brain_lock.unlock()
	_thread.wait_to_finish()
	_thread = null


func _thread_loop() -> void:
	while true:
		brain_lock.lock()
		if not _thread_run:
			brain_lock.unlock()
			return
		var did: bool = false
		if _queue_head < _queue.size() and int(_queue[_queue_head][0]) != 2:
			var it: Array = _queue[_queue_head]
			_queue_head += 1
			_run_item(it)
			_trim_queue()
			did = true
		brain_lock.unlock()
		if main_wants:
			main_wants = false
			OS.delay_msec(6)
		elif not did:
			OS.delay_msec(4)


## The beat's closing work, after its brain steps (was the tail of bus_tick).
func _close_beat(now_ms: int, dt: float) -> void:
	if fly_stage != null:
		var company: Variant = get_fullness(5)
		fly_stage.step(now_ms, float(company) if company != null else NAN)
	_sync_open_state()
	if dt > 0.0 and fly_brain != null and fly_brain.get("line_input") != null:
		fly_brain.line_input.clear()
	publish_body(now_ms)
	publish_phase(now_ms)


static var msg_schema: Object = null


## THE BODY, AS A MESSAGE. `bits` is the threshold readout of the six fills,
## computed here and stored nowhere.
func body_msg(now_ms: int = 0) -> Dictionary:
	if msg_schema == null:
		return {}
	var fs: Dictionary = get_fly_state()
	var heading: Variant = fs.get("heading_rad")
	if lines() == null:
		return {"kind": Spine.RADIO.body, "t_ns": now_ms * 1_000_000, "bits": null,
			"lines": readout().levels.duplicate(), "heading_rad": heading,
			"activity": fs.get("cx_activity", []), "glow": fs.get("coherence"),
			"phase": fs.get("phase"), "stage": stage()}
	return msg_schema.call("body", now_ms * 1_000_000, int(lines()), readout().levels,
		float(heading) if heading != null else NAN, fs.get("cx_activity", []), float(fs.get("coherence", 0.0)), String(fs.get("phase", "")), stage())


## THE STAGE THE ORGANISM SAYS IT IS IN. "" until something pulls at it.
func stage() -> String:
	return String(fly_stage.stage()) if fly_stage != null else ""


func phase_msg(now_ms: int = 0) -> Dictionary:
	if msg_schema == null:
		return {}
	var f: Dictionary = fly_brain.phase_fields() if fly_brain != null else {}
	return msg_schema.call("phase", now_ms * 1_000_000,
		float(f.get("seconds", 0.0)), float(f.get("day", 0.0)),
		float(f.get("weeks", 0.0)), String(f.get("life", "")), [])


func publish_body(now_ms: int = 0) -> bool:
	if bus == null or msg_schema == null:
		return false
	var message: Dictionary = body_msg(now_ms)
	return bool(bus.publish(BUS_TOPIC_BODY, message)) if not message.is_empty() else false


func publish_phase(now_ms: int = 0) -> bool:
	if bus == null or msg_schema == null:
		return false
	return bool(bus.publish(BUS_TOPIC_PHASE, phase_msg(now_ms)))


## A number out of a Sense value that may be a bare number or a dictionary.
static func _field(value: Variant, key: String, fallback: float) -> float:
	if typeof(value) == TYPE_DICTIONARY and (value as Dictionary).has(key):
		return float((value as Dictionary)[key])
	if typeof(value) in [TYPE_INT, TYPE_FLOAT]:
		return float(value)
	return fallback
