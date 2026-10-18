class_name Senses
extends Node
const Spine = preload("res://scripts/logic/floor/spine.gd")
const MotionSeam = preload("res://scripts/logic/senses/motion_seam.gd")
const StepDetector = preload("res://scripts/logic/senses/steps.gd")
const IxMnnAdapter = preload("res://scripts/logic/senses/adapters/ixmnn_adapter.gd")

## THE SIXTEEN, AND THE TWO ELECTIONS THEY HOLD.
##
## Eight machine senses elect the lower trigram, eight human senses elect the
## upper, and together they are a figure. This node owns the sixteen, runs them
## on one clock, and writes the result through the store. It owns no sensors:
## everything arrives as one plain telemetry Dictionary, which is why the whole
## engine can be driven from a test with no device attached.
##
## THE DEBOUNCE IS NOT OPTIONAL. A raw argmax over sixteen noisy readings
## changes its mind constantly, and a figure that flickers is not a reading, it
## is a strobe. Each family has its own Debounce: a challenger must lead for two
## consecutive ticks before it may take the seat. So the one-tick spike that
## every real sensor produces never reaches the glass.
##
## THE TAP OUTRANKS THE SENSES, AND ONLY THE FIGURE. When a person has thrown
## coins in the last five minutes, that figure is theirs and the senses do not
## overwrite it -- but the machine and human lines keep updating underneath,
## because the room is still the room and the body is still the body. Silencing
## those too would be the senses sulking, and there is nothing to be gained by
## telling a person less than is true.
##
## NO PLUGIN LIVES HERE. `telemetry_from_input` reads only what Godot itself
## offers. A host with an Android plugin merges its readings into the same
## Dictionary before calling [tick]; this node cannot tell the difference and
## must not be able to.
##
## PORT (s3 senses). The frozen app kept two files named senses.gd: this one
## (class Senses, the sixteen) and scripts/core/senses.gd (HexySenses, the
## organ doors that publish on the bus). This is the one file. The doors stay
## unported until a ported test needs them (their tests load the mesh bus:
## HexyTopic, HexyMsg, Broker). What the frozen file loaded across the layer
## table is handed in instead, duck-typed, by the shell
## (scripts/integration/hand_ins.gd):
##   Senses.config          HexyConfig.peek()        (config; not ported)
##   Senses.debounce_script the election Debounce    (q6: Lattice, verbatim)
##   bind(store)            HexyStore                (journal; not ported)
##   bind_bus(topic)        HexyTopic                (mesh; not ported)
## With nothing handed in: the beat stays 3500 ms (as frozen with no config),
## nothing is written anywhere (as frozen with no store bound), no skill hop
## arrives (as frozen with no bus bound), and NO ELECTION IS HELD -- the
## frozen debounce was not optional, so with no judge handed in the seats stay
## empty (target_bits 0, margins 0) rather than an undebounced argmax standing
## in for one. The sixteen still read and speak.
##
## THE RING'S CALLS: [method tick] (the sixteen and their elections, on the
## ring's clock) and [method sample] (the clock and the six add-on signals;
## a signal slot is filled only by [method put_signal] from a named source,
## and stays absent (null) until one does -- see the s5 note above sample()).

## The topic a Sense is published on. HexyTopic.TOPIC_SENSE, spelled here so
## the bus is reached by its handed-in object and never by its class.
const TOPIC_SENSE: String = Spine.RADIO.topic_sense

## The frozen config drawer, HexyConfig.peek(), handed in. Read once per new
## Senses: `get_value("senses.period_ms")` and a `changed(key, value)` signal.
static var config: Object = null

## The election debounce, handed in: a Script whose instances answer
## `push(scores: Array[float]) -> int` and `reset(winner: int)`, built with
## `new(initial_winner)`. q6's Lattice is the frozen Debounce verbatim.
static var debounce_script: Script = null

## How long a tap's figure is protected from the senses.
const TAP_HOLD_MS: int = 300000

## N10 STEP 7 -- THE SKILL HOP. A recognised skill (SkillLesson._publish_skill)
## lands on the bus as one ordinary tarsi/skill Sense; it is evidence for a
## MOMENT, not a state, so it fades out of the telemetry after this long. Three
## seconds is long enough for the tick it arrived on and the couple after it
## (period_ms is usually under a second) and short enough that a hand that has
## gone quiet stops being "doing something it knows".
const SKILL_FADE_MS: int = 3000

## Announced whenever [member period_ms] changes, so the host's clock can
## follow the one number that decides it instead of keeping a copy.
signal period_changed(ms: int)

## How often the sixteen are read, when the host ticks faster than this. This
## is the ONLY place the period lives: the app reads it for its ticker and
## listens to [signal period_changed] to follow it.
@export var period_ms: int = 3500:
	set(value):
		var v: int = maxi(1, value)
		if v == period_ms:
			return
		period_ms = v
		period_changed.emit(v)

var machine: Array[Sense] = ([] as Array[Sense])
var human: Array[Sense] = ([] as Array[Sense])

## The member names are the old ones on purpose; only the type moved.
var machine_lattice: Object = null
var human_lattice: Object = null

var _store: Object = null
var _last_tick_ms: int = -1
var _prev_bits: int = -1

## N10 STEP 7 -- the last tarsi/skill Sense heard off the bus, and when. Empty
## name means nothing has arrived yet (or it has already faded and been
## cleared). Kept as {"name":String,"s":float} -- the same shape Sense.SKILL_KEY
## already reads in every human sense that cares (SenseGrip, SenseGaze).
var _skill_event: Dictionary = {}
var _skill_recv_ms: int = -1
var _topic: Object = null
var _skill_sub_id: int = -1

## The clock the fade timer reads. Real wall time by default (Time itself does
## not run on the host's own tick, so a skill still fades even while nothing
## calls [method tick]); a test may hand in its own Callable so a 3s fade does
## not cost the suite 3 real seconds.
var skill_clock_ms: Callable = Callable()

## The figure the senses are asking for: (human << 3) | machine.
var _target: int = 0
## Smoothed body motion, kept from tick to tick. An ABSENT telemetry key means
## no change, never an invented zero: a phone with no gyroscope is not a phone
## lying perfectly still.
var _filtered_jerk: float = 0.0
var _gyro_len: float = 0.0
## How far each family's seated winner leads its nearest rival, 0..1. A wide
## margin is an election nobody is arguing about.
var _machine_margin: float = 0.0
var _human_margin: float = 0.0
## Kinetic excitation, 0..1: it rises while the flux is above 0.25 and decays
## otherwise. Ported from SensorOracle._update_habit_line_strains.
var _excitation: float = 0.0

## Whether the app has the screen. THE ONLY HONEST ANSWER GODOT HAS: there is
## no engine API for "is the display lit", and DisplayServer.window_get_mode
## answers MODE_FULLSCREEN on Android whether the phone is on a desk face down
## or in a hand -- which is how a face-up A22 came to be called deep work.
## Focus is the thing the engine really knows: the window loses it when the
## screen goes off, when the app is backgrounded, and when another app comes
## forward, and all three mean the same thing to a sense. It starts true
## because an app that is running has just been looked at.
var _focused: bool = true

## (B3) THE ALLOW ALL ROUND IS A BLINK, NOT LEAVING. Android's permission
## dialogs come up over the app, back to back, and take its focus; the first
## prototype's mesh fell over on every dialog until it had a pause grace
## (ix64-hexy docs/ROADMAP.md lines 4775 to 4781). So while the round Allow
## all opened is on (open_dialog_round), a focus-out is the dialog: not screen
## off, no hold breaks, nothing is torn down -- for as long as the dialog is
## up, never on a timer.
## THE ROUND ENDS AT ITS REAL END: every permission it asked has its answer
## (MainLoop.on_request_permissions_result, which Godot emits from Android's
## onRequestPermissionsResult; answer_dialog_round), or the focus is back
## after the dialogs took it (the app resumed: they are gone), or no dialog
## took the focus and no answer came within ROUND_NO_DIALOG_MS (Android had
## nothing to show; settle_dialog_round, each tick).
## A SCREEN-OFF IS NOT A DIALOG. On Godot 4.7.1 a dialog and a screen-off both
## pause the activity, and the pause brings FOCUS_OUT and APPLICATION_PAUSED
## together (godot-lib: GodotGLRenderView.onActivityPaused), so neither tells
## them apart. The stop does: a dialog leaves the app visible and its frames
## running; a screen going off, or another app taking the whole screen, stops
## the activity, and the engine's frames stop with it (onActivityStopped
## pauses the GL thread) while the clock runs on. So a frame gap of
## STOP_GAP_MS or more while the focus is out (engine_frame) is the app
## stopped: the screen reads off, round or not, until the focus is back.
const STOP_GAP_MS: int = 2000
const ROUND_NO_DIALOG_MS: int = 10000
## The engine's own word on focus, round or not.
var _focus_raw: bool = true
var _round_open: bool = false
var _round_ms: int = -1
## Focus went out while the round was open (a dialog came up).
var _round_out: bool = false
## The permissions the round still waits an answer for.
var _round_wait: PackedStringArray = PackedStringArray()
## The engine's frames stopped while the focus was out: the app was stopped.
var _stopped: bool = false
## The last engine frame, on the one clock; -1 none yet.
var _frame_ms: int = -1


func _init() -> void:
	# THE BEAT, from the drawer when there is one. `peek` and not `instance`:
	# a Senses built in a test that never asked for a config keeps its 3500.
	# A freed drawer is no drawer (frozen HexyConfig.peek() checked validity).
	var cfg: Object = config if is_instance_valid(config) else null
	if cfg != null:
		period_ms = int(cfg.call("get_value", "senses.period_ms"))
		if not cfg.is_connected("changed", _on_config_changed):
			cfg.connect("changed", _on_config_changed)
	machine = ([
		SenseSanctuary.new(),
		SenseThermal.new(),
		SenseBattery.new(),
		SenseAcoustic.new(),
		SenseDeskRest.new(),
		SenseLight.new(),
		SenseGeomagnetic.new(),
		SenseCircadian.new(),
	] as Array[Sense])
	human = ([
		SenseSleep.new(),
		SenseLocomotion.new(),
		SenseHydration.new(),
		SenseGrip.new(),
		SenseDeepWork.new(),
		SenseGaze.new(),
		SenseBreath.new(),
		SensePosture.new(),
	] as Array[Sense])
	if debounce_script != null:
		machine_lattice = debounce_script.new(0)
		human_lattice = debounce_script.new(0)


## The screen, tracked rather than guessed. These two notifications reach every
## Node in the tree, so a Senses that was added to the tree is told; one built
## bare in a test is not, and reads as focused, which is what a test wants.
## The one key Senses owns. Everything else in the drawer is somebody else's.
func _on_config_changed(key: String, value: Variant) -> void:
	if key == "senses.period_ms":
		period_ms = int(value)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_focus_raw = true
		_stopped = false
		_focused = true
		if _round_open and _round_out:
			_close_round()  # the app resumed after its dialogs: they are gone
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_focus_raw = false
		if _round_open:
			_round_out = true  # a dialog of the round: a blink
		else:
			_focused = false


## The engine's frames, on the one clock (a Senses outside the tree is told
## nothing, and a test calls engine_frame with its own clock).
func _process(_delta: float) -> void:
	engine_frame(Clock.now_ms())


## One engine frame at `now_ms`. A gap of STOP_GAP_MS or more since the last
## one while the focus is out means the frames stopped: the app was stopped
## (screen off, or another app over the whole screen), not covered by a
## dialog. The screen reads off until the focus is back.
func engine_frame(now_ms: int) -> void:
	if _frame_ms >= 0 and not _focus_raw and now_ms - _frame_ms >= STOP_GAP_MS:
		_stopped = true
	_frame_ms = now_ms


## Whether the host believes the glass is lit. Tests may set this by hand.
## During the Allow all round a focus-out is a blink; a stop never is.
func screen_on() -> bool:
	return _focused and not _stopped


## (B3) Allow all asked the OS for `asking` (full Android names): until each
## has its answer its dialogs are a blink (see above).
func open_dialog_round(now_ms: int, asking: PackedStringArray = PackedStringArray()) -> void:
	_round_open = true
	_round_ms = now_ms
	_round_out = false
	_round_wait = asking.duplicate()
	var loop: MainLoop = Engine.get_main_loop()
	if loop != null and not loop.on_request_permissions_result.is_connected(answer_dialog_round):
		loop.on_request_permissions_result.connect(answer_dialog_round)


func dialog_round_open() -> bool:
	return _round_open


## One answer of the round (MainLoop.on_request_permissions_result). The round
## ends when every permission it asked has its answer; with none named, at the
## first answer.
func answer_dialog_round(permission: String, _granted: bool) -> void:
	if not _round_open:
		return
	var i: int = _round_wait.find(permission)
	if i >= 0:
		_round_wait.remove_at(i)
	if _round_wait.is_empty():
		_close_round()


## Each tick: a round that no dialog took the focus from and no answer reached
## within ROUND_NO_DIALOG_MS closes (Android had nothing to show). A focus
## loss is never timed. True when it closed now.
func settle_dialog_round(now_ms: int) -> bool:
	if not _round_open or _round_out or now_ms - _round_ms < ROUND_NO_DIALOG_MS:
		return false
	_close_round()
	return true


## After the round a focus-out is what it is: the screen follows the focus.
## The answers and the focus-in Godot queues back to back on its own thread,
## so no tick falls between them.
func _close_round() -> void:
	_round_open = false
	_round_out = false
	_round_wait = PackedStringArray()
	_focused = _focus_raw
	var loop: MainLoop = Engine.get_main_loop()
	if loop != null and loop.on_request_permissions_result.is_connected(answer_dialog_round):
		loop.on_request_permissions_result.disconnect(answer_dialog_round)


func set_screen_on(on: bool) -> void:
	_focused = on


func bind(store: Object) -> void:
	_store = store


## N10 STEP 7 -- THE HOP ITSELF. Subscribes to the one sense topic so a
## recognised skill (tarsi/skill, published by SkillLesson._publish_skill)
## reaches the sixteen the same way a finger on the glass does: folded into
## the telemetry dict [method tick] already runs every sense over, never a
## side channel only SenseGrip/SenseGaze know about. Safe to call twice --
## the old subscription is dropped first -- and safe to call with the same
## topic a caller already bound elsewhere.
func bind_bus(topic: Object) -> void:
	if _topic != null and _skill_sub_id >= 0:
		_topic.call("unsubscribe", _skill_sub_id)
		_skill_sub_id = -1
	_topic = topic
	if _topic != null:
		_skill_sub_id = int(_topic.call("subscribe", TOPIC_SENSE, Callable(self, "_on_bus_sense")))


func _now_ms() -> int:
	if skill_clock_ms.is_valid():
		return int(skill_clock_ms.call())
	return Clock.now_ms()


## THE ONE MESSAGE THIS FILE LISTENS FOR. Everything else on /sense (ocelli,
## halteres, camera, antenna...) already reaches the sixteen through
## telemetry_from_input()/the host's own merge; tarsi/skill is the one door
## with no other path in, because it names an act, not a device.
func _on_bus_sense(msg: Dictionary) -> void:
	if String(msg.get("organ", "")) != "tarsi" or String(msg.get("door", "")) != "skill":
		return
	var meta: Dictionary = msg.get("meta", {}) as Dictionary
	# W10a: the same message is also the dopamine. Only a RECOGNISED skill is
	# evidence for grip and gaze; a taught YES rewards the brain and nothing else.
	if String(meta.get("event", "recognized")) != "recognized":
		return
	_skill_event = {"name": String(meta.get("name", "")), "s": float(msg.get("value", 0.0))}
	_skill_recv_ms = _now_ms()


## One reading of everything. Returns true when the sixteen actually ran; a
## call that arrives before `period_ms` has passed is a no-op, so a host may
## call this every frame without thinking about it.
func tick(now_ms: int, telemetry: Dictionary) -> bool:
	_clock_ms = maxi(_clock_ms, now_ms)
	var delta_s: float = 0.0
	if _last_tick_ms >= 0:
		if (now_ms - _last_tick_ms) < period_ms:
			return false
		delta_s = minf(1.0, float(now_ms - _last_tick_ms) / 1000.0)
	_last_tick_ms = now_ms
	_update_motion(delta_s, telemetry)
	if telemetry.has("accel"):
		_motion_at_ms = now_ms

	# N10 STEP 7 -- fold in the skill hop, unless the caller already carries
	# its own "skill" key (a caller's own telemetry always wins) or nothing
	# has arrived, or what arrived has faded. A stale event is FORGOTTEN, not
	# just skipped, so it does not linger past its 3s and does not need to be
	# re-checked next tick once it is gone.
	if not telemetry.has("skill"):
		if not _skill_event.is_empty():
			if _now_ms() - _skill_recv_ms < SKILL_FADE_MS:
				telemetry["skill"] = _skill_event.duplicate()
			else:
				_skill_event = {}
				_skill_recv_ms = -1

	for s in machine:
		s.tick(now_ms, telemetry)
	for s in human:
		s.tick(now_ms, telemetry)

	var m_scores: Array[float] = _scores_of(machine)
	var h_scores: Array[float] = _scores_of(human)

	if machine_lattice == null and debounce_script != null:
		machine_lattice = debounce_script.new(0)  # handed in after this Senses was built
	if human_lattice == null and debounce_script != null:
		human_lattice = debounce_script.new(0)
	if machine_lattice == null or human_lattice == null:
		return true  # no judge handed in: the sixteen read, nobody is seated
	var m_win: int = int(machine_lattice.call("push", m_scores)) if m_scores.max() > 0.0 else -1
	var h_win: int = int(human_lattice.call("push", h_scores)) if h_scores.max() > 0.0 else -1
	_machine_seat = _vote(machine, m_scores, m_win)
	_human_seat = _vote(human, h_scores, h_win)
	if m_win >= 0 and h_win >= 0:
		_target = ((h_win << 3) | m_win) & 63
	_machine_margin = _margin_of(m_scores, m_win)
	_human_margin = _margin_of(h_scores, h_win)

	if _store == null or m_win < 0 or h_win < 0:
		return true

	_store.call("set_machine", {
		"trigram": m_win,
		"score": machine[m_win].score(),
		"sentence": machine[m_win].sentence(),
	})
	_store.call("set_human", {
		"trigram": h_win,
		"score": human[h_win].score(),
		"sentence": human[h_win].sentence(),
	})

	# THE SENSES NO LONGER WRITE THE FIGURE. They elect two trigrams and stop;
	# Alchemy alone turns the body's lines, one at a time, at the pace the fire
	# allows. A sense that wrote the whole figure would jump six lines at once.
	_prev_bits = _target
	return true


# -- what the body is doing, for the fire ------------------------------------

## The figure the two elections are asking for: (human << 3) | machine.
func target_bits() -> int:
	return _target & 63


## How far the machine's seated trigram leads the runner-up, 0..1.
func machine_margin() -> float:
	return _machine_margin


## How far the human's seated trigram leads the runner-up, 0..1.
func human_margin() -> float:
	return _human_margin


## The lead of the seat-holder over the best of the rest, clamped to 0..1. The
## seat-holder is not always the leader -- the debounce may still be holding a
## challenger off -- and a seat being out-scored is a margin of nothing.
static func _margin_of(scores: Array[float], seat: int) -> float:
	if scores.is_empty() or seat < 0 or seat >= scores.size():
		return 0.0
	var rival: float = -1.0
	for i in range(scores.size()):
		if i != seat and scores[i] > rival:
			rival = scores[i]
	return clampf(scores[seat] - rival, 0.0, 1.0)


## How still the body is, 0..1. One is a phone on a table; zero is a walk.
func stillness() -> float:
	return clampf(1.0 - (_filtered_jerk / 1.6 + _gyro_len / 1.2), 0.0, 1.0)


## How shaken the body is, 0..1. At MARTIAL_THRESHOLD the martial fire takes a
## line whether the stillness ever came or not.
func excitation() -> float:
	return clampf(_excitation, 0.0, 1.0)


## The motion filter. Jerk is the accelerometer minus gravity -- what is left
## after the planet has been subtracted is what the person did.
func _update_motion(delta_s: float, telemetry: Dictionary) -> void:
	if telemetry.has("accel"):
		var acc: Vector3 = telemetry["accel"]
		var grav: Vector3 = telemetry.get("gravity", Vector3.ZERO)
		var jerk: float = (acc - grav).length()
		_filtered_jerk = lerpf(_filtered_jerk, jerk, clampf(delta_s * 3.0, 0.05, 1.0))
	if telemetry.has("gyro"):
		var gyro: Vector3 = telemetry["gyro"]
		_gyro_len = lerpf(_gyro_len, gyro.length(), clampf(delta_s * 4.0, 0.05, 1.0))
	var flux: float = (clampf(_filtered_jerk / 6.0, 0.0, 1.0)
		+ clampf(_gyro_len / 2.0, 0.0, 1.0)) * 0.4
	if flux > 0.25:
		_excitation = minf(1.0, _excitation + flux * delta_s * 0.45)
	else:
		_excitation = maxf(0.0, _excitation - delta_s * 0.40)


## Whether a person's own cast still holds the figure.
func _tap_is_fresh(now_ms: int) -> bool:
	if _store == null:
		return false
	var h: Dictionary = _store.get("hexagram")
	if String(h.get("source", "")) != "tap":
		return false
	var when: int = int(h.get("when", 0))
	if when <= 0:
		return false
	return (now_ms - when) < TAP_HOLD_MS


# -- reading the sixteen -----------------------------------------------------

func scores() -> Dictionary:
	return {"machine": _scores_of(machine), "human": _scores_of(human)}


func sentences() -> Dictionary:
	var m: Array[String] = ([] as Array[String])
	var h: Array[String] = ([] as Array[String])
	for s in machine:
		m.append(s.sentence())
	for s in human:
		h.append(s.sentence())
	return {"machine": m, "human": h}


## Every tool the sixteen offer, each id once, in family then index order.
func tools() -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	for s in machine + human:
		for tool in s.tools():
			var id: String = String((tool as Dictionary).get("id", ""))
			if id == "" or seen.has(id):
				continue
			seen[id] = true
			out.append(tool)
	return out


func sense(p_family: int, p_index: int) -> Sense:
	var row: Array[Sense] = human if p_family == Sense.HUMAN else machine
	return row[clampi(p_index, 0, 7)]


func reset() -> void:
	for s in machine + human:
		s.reset()
	if machine_lattice != null:
		machine_lattice.call("reset", 0)
	if human_lattice != null:
		human_lattice.call("reset", 0)
	_last_tick_ms = -1
	_prev_bits = -1
	_target = 0
	_machine_seat = {"seat": null, "margin": 0.0, "present": false}
	_human_seat = {"seat": null, "margin": 0.0, "present": false}
	_filtered_jerk = 0.0
	_gyro_len = 0.0
	_excitation = 0.0
	_machine_margin = 0.0
	_human_margin = 0.0
	_skill_event = {}
	_skill_recv_ms = -1
	_motion_at_ms = -1


static func _scores_of(row: Array[Sense]) -> Array[float]:
	var out: Array[float] = ([] as Array[float])
	for s in row:
		out.append(s.score())
	return out


static func _one_hot(index: int) -> Array[float]:
	var out: Array[float] = ([] as Array[float])
	for i in range(8):
		out.append(1.0 if i == index else 0.0)
	return out


## (st1) The step detector and its reading at the last telemetry.
var _step_detector: Object = StepDetector.new()
var _steps_reading: Dictionary = {"cadence": null, "last": null}


## {cadence, last, today, usual} as of the last telemetry_from_input(): steps a
## minute over 10 s, the instant of the last step, today's count of steps read
## and the median of the last 7 full days (rk1, steps.gd day_reading), each null
## when absent. The tick's `steps`.
func steps_reading() -> Dictionary:
	return _steps_reading.duplicate()


## (sf3) How long the last cadence read is held for the acts together, ms
## (sf4: 30 s, was 15: the r6a tap came 16 s after the last cadence).
const CADENCE_HOLD_MS: int = 30000
## (sf3) The last cadence read (steps a minute, null none) and its instant.
var _held_cadence: Variant = null
var _held_ms: int = -1


## (sf3) THE HELD CADENCE, for a rhythm started with a tap: the last cadence a
## tick read, while it is at most CADENCE_HOLD_MS old at `now_ms`; else null.
## A pause of a few steps (a turn, a door, the tap itself) does not take the
## walk's rhythm away. The step stream the acts judge stays the live one
## (step_instants_since); only the period is held.
func held_cadence(now_ms: int) -> Variant:
	if _held_cadence == null or _held_ms < 0 or now_ms - _held_ms > CADENCE_HOLD_MS or now_ms < _held_ms:
		return null
	return _held_cadence


## (rk1) THE DAYS' COUNTS ON DISK, JSON under user://, written whole to a
## .tmp then renamed over (its own small write: senses may not load the journal's
## SafeWrite, tests/test_layers.gd); read back from the .tmp when the main
## file is missing (a kill between the remove and the rename). "" keeps them in memory only (a test). Read once, on the
## first count; written when a count moved, at most once each STEPS_SAVE_MS or
## at once when the day turns (a kill loses at most that minute's steps).
var steps_days_path: String = "user://journal/steps_days.json"
const STEPS_SAVE_MS: int = 60_000
var _days_loaded: bool = false
var _days_dirty: bool = false
var _days_saved_ms: int = -1
var _days_day: String = ""


func _count_day(now_ms: int) -> Dictionary:
	if not _days_loaded:
		_days_loaded = true
		# a kill between the remove and the rename leaves only the .tmp: read it then
		var src: String = steps_days_path if FileAccess.file_exists(steps_days_path) else steps_days_path + ".tmp"
		if steps_days_path != "" and FileAccess.file_exists(src):
			var f: FileAccess = FileAccess.open(src, FileAccess.READ)
			var parsed: Variant = JSON.parse_string(f.get_as_text()) if f != null else null
			_step_detector.load_days((parsed as Dictionary).get("days") if parsed is Dictionary else null)
	var day: String = Clock.the().local_date()
	if _step_detector.count_into(day) > 0:
		_days_dirty = true
	var turned: bool = _days_day != "" and day != _days_day
	_days_day = day
	if _days_dirty and steps_days_path != "" and (turned or _days_saved_ms < 0 or now_ms - _days_saved_ms >= STEPS_SAVE_MS):
		if _write_days():
			_days_dirty = false
			_days_saved_ms = now_ms
	return _step_detector.day_reading(day)


func _write_days() -> bool:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(steps_days_path.get_base_dir()))
	var tmp: String = steps_days_path + ".tmp"
	var f: FileAccess = FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify({"days": _step_detector.days()}))
	f.close()
	var dst: String = ProjectSettings.globalize_path(steps_days_path)
	if FileAccess.file_exists(steps_days_path):
		DirAccess.remove_absolute(dst)
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), dst) == OK


## (rk1) The phone's light and battery (adapters/ixmnn_adapter.gd).
var ixmnn: Object = IxMnnAdapter.new()


## {lux, battery_pct, charging}: each null when the phone does not hold it
## (no light sensor, off Android, before the first read).
func machine_reading(now_ms: int) -> Dictionary:
	var b: Dictionary = ixmnn.battery(now_ms) if ixmnn != null else {}
	return {"lux": ixmnn.lux() if ixmnn != null else null,
		"battery_pct": b.get("pct"), "charging": b.get("charging")}


## (sf1) How long after a frame feed the poll still counts it as running, ms.
const FRAME_FED_MS: int = 500
## The instant of the last frame feed (the one clock); -1 before any.
var _frame_fed_ms: int = -1
## (sf2) The proof line's window (step_feed_window).
var _feed_since_ms: int = -1
var _feed_n: int = 0
var _feed_mag_sum: float = 0.0
var _feed_mag_n: int = 0
var _feed_amp: float = 0.0


## (sf1) THE STEP FEED ON SCREEN: one accelerometer sample per frame, read
## through the motion seam and stamped `now_ms` on the one clock, handed to the
## step detector (a step is read only between samples at most MAX_GAP_MS apart:
## the tick's one sample a second can never show one). Off screen nothing is
## fed here: the keep service's 1 Hz sample is the tick's, and reads no step.
## One vector read and a few float operations per call.
func feed_steps(now_ms: int) -> void:
	if MotionSeam.off_screen:
		return
	var acc_v: Variant = MotionSeam.accelerometer()
	var has: bool = acc_v is Vector3 and (acc_v as Vector3).length_squared() > 0.01
	_step_detector.feed(now_ms, acc_v if has else null)
	_frame_fed_ms = now_ms
	_poll_step_sensor(now_ms)
	# (sf2) the proof line's window: samples, their mean |a|, the largest filtered value
	if _feed_since_ms < 0:
		_feed_since_ms = now_ms
	_feed_n += 1
	if has:
		_feed_mag_sum += (acc_v as Vector3).length()
		_feed_mag_n += 1
	_feed_amp = maxf(_feed_amp, float(_step_detector.probe()["filtered"]))


## (sf5) How often the phone's own step sensor is read on screen, ms.
const STEP_SENSOR_POLL_MS: int = 250
var _step_polled_ms: int = -1
## (sf5) The step sensor's last answer: {present, permission, registered}.
var step_sensor: Dictionary = {}


## (sf5) THE PHONE'S OWN STEPS, read at most once each STEP_SENSOR_POLL_MS on
## screen (ixmnn step_events): while the sensor exists, its grant is held and
## it is registered, the step stream and the cadence are its (steps.gd
## use_hardware); else the accelerometer's, as before. Each step's instant is
## now minus its age (the sensor's own clock never meets the engine's).
func _poll_step_sensor(now_ms: int) -> void:
	if _step_polled_ms >= 0 and now_ms - _step_polled_ms < STEP_SENSOR_POLL_MS and now_ms >= _step_polled_ms:
		return
	_step_polled_ms = now_ms
	var d: Dictionary = ixmnn.step_events() if ixmnn != null and ixmnn.has_method("step_events") else {}
	var perm: String = String(d.get("permission", ""))
	var live: bool = bool(d.get("present", false)) and (perm == "granted" or perm == "not_needed") and bool(d.get("registered", false))
	step_sensor = {"present": bool(d.get("present", false)), "permission": perm if perm != "" else "unknown",
		"registered": bool(d.get("registered", false))}
	_step_detector.use_hardware(live)
	if not live:
		return
	var ages: Variant = d.get("steps", [])
	if ages is Array:
		for age: Variant in ages:
			if (age is int or age is float) and is_finite(float(age)) and float(age) >= 0.0:
				_step_detector.add_step(now_ms - int(roundf(float(age))))


## Where the steps come from now: "hw" (the phone's step sensor) or "acc".
func step_source() -> String:
	return "hw" if _step_detector.hardware() else "acc"


## (sf2) The frame feed's window since the last call (then a new one starts):
## {hz, mag, amp, thr, steps}: samples a second, mean |a| (m/s^2, null with no
## sample), largest filtered value and the threshold now (m/s^2), the steps
## read in the last CADENCE_WINDOW_MS. hz 0 when nothing was fed.
func step_feed_window(now_ms: int) -> Dictionary:
	var span: int = now_ms - _feed_since_ms if _feed_since_ms >= 0 else 0
	var out: Dictionary = {
		"hz": float(_feed_n) * 1000.0 / float(span) if span > 0 else 0.0,
		"mag": _feed_mag_sum / float(_feed_mag_n) if _feed_mag_n > 0 else null,
		"amp": _feed_amp,
		"thr": float(_step_detector.probe()["threshold"]),
		"steps": _step_detector.steps_since(now_ms - StepDetector.CADENCE_WINDOW_MS).size(),
		"src": step_source()}
	_feed_since_ms = now_ms
	_feed_n = 0
	_feed_mag_sum = 0.0
	_feed_mag_n = 0
	_feed_amp = 0.0
	return out


## FOR THE ACTS TOGETHER: the instants (ms, the one clock) of the steps after
## `since_ms`, the last 60 s at most, oldest first; [] when none is read.
func step_instants_since(since_ms: int) -> Array[int]:
	return _step_detector.steps_since(since_ms)


# -- what Godot alone can tell us --------------------------------------------

## Everything the engine itself offers, and nothing it does not. A key that
## would be a guess is LEFT OUT: an absent sensor and a zero reading are
## different facts, and only the absence is honest here.
func telemetry_from_input() -> Dictionary:
	var t: Dictionary = {}

	# (B13 slice 2) Through the one seam: off screen the keep service's sample,
	# null when it is absent or stale (the key is then left out, as a zero is).
	var acc_v: Variant = MotionSeam.accelerometer()
	var acc: Vector3 = acc_v if acc_v is Vector3 else Vector3.ZERO
	if acc.length_squared() > 0.01:
		t["accel"] = acc
	# (st1) The one cadence on the phone: the step detector reads the same
	# sample on the one clock; no cadence (too few steps, a slow rate off screen,
	# a stale sample) leaves the key out.
	# The sample's own instant: the poll instant minus the seam's age for it.
	var poll_now: int = Clock.the().ticks_ms()
	# (sf1) While the frame feed is running (feed_steps, about 60 a second on
	# screen) the poll adds no sample: one sample a second between frames would
	# be a gap that restarts the filter and loses a step.
	if _frame_fed_ms < 0 or poll_now - _frame_fed_ms > FRAME_FED_MS:
		var step_now: int = poll_now - MotionSeam.accelerometer_age_ms()
		_step_detector.feed(step_now, acc if acc.length_squared() > 0.01 else null)
	_steps_reading = _step_detector.reading(poll_now)
	_steps_reading.merge(_count_day(poll_now), true)
	if _steps_reading["cadence"] != null:
		_held_cadence = float(_steps_reading["cadence"])
		_held_ms = poll_now
	if _steps_reading["cadence"] != null:
		t["steps_per_min"] = float(_steps_reading["cadence"])
	var grav_v: Variant = MotionSeam.gravity()
	var grav: Vector3 = grav_v if grav_v is Vector3 else Vector3.ZERO
	if grav.length_squared() > 0.01:
		t["gravity"] = grav
	var gyro_v: Variant = MotionSeam.gyroscope()
	if gyro_v is Vector3 and (gyro_v as Vector3).length_squared() > 0.000001:
		t["gyro"] = gyro_v
	var mag_v: Variant = MotionSeam.magnetometer()
	var mag: Vector3 = mag_v if mag_v is Vector3 else Vector3.ZERO
	if mag.length_squared() > 0.01:
		t["magnet"] = mag
		## B2 -- ONE HEADING FORMULA: Geo's tilt-compensated azimuth, the same
		## one HexySenses.sample_imu and Heading use. With no gravity reading
		## the phone is taken as lying flat, face up.
		var hd: float = SenseGeomagnetic.heading_of(mag, grav)
		if hd >= 0.0:
			t["heading_deg"] = hd

	var clock: Dictionary = Clock.the().local_time()
	t["local_hour"] = float(clock.get("hour", 12)) + float(clock.get("minute", 0)) / 60.0
	t["offset_ms"] = 0.0

	# BATTERY IS NOT IN THE ENGINE. Godot 4 removed OS.get_power_percent_left
	# and offers nothing in its place, so the key is LEFT OUT and the battery
	# and thermal senses say "needs android battery" rather than inventing a
	# hundred per cent. The guard stays in case a host patches one in.
	if OS.has_method("get_power_percent_left"):
		var pct: int = int(OS.call("get_power_percent_left"))
		if pct >= 0:
			t["battery_pct"] = float(pct)

	# The effective screen: the focus, the dialog round and the stop.
	t["screen_on"] = screen_on()

	return t


# -- the ring ------------------------------------------------------------------

## (s5 ring) THE SIX ADD-ON SIGNALS, contract Senses.sample() (NEW in
## sdlc/hexy/design/contracts.json; glossary H: "six add-on lines, s_i >=
## theta_i"). One slot per human line. A slot is written ONLY by
## [method put_signal]; the sixteen, Input and the clock never write one. An
## empty slot, or one older than the freshness window, is ABSENT (null) --
## never a zero -- and H exists only when all six are present.
## A reading is refused when: the line is outside 1..6; the source is blank;
## the value is not finite or outside [0, 1] (the unit theta is given in: the
## glossary's s_i against theta 0.5); or it is stamped after the latest clock
## this Senses has seen (tick/sample) -- a reading from the future would
## never go stale. A slot stamped after the sampled `now` is absent too.
## OPEN: any non-blank string passes as a source today; binding a source to
## a real add-on identity (HexyAddons' attached names, its door) is not done.
## No add-on calls put_signal yet (no add-on -> line mapping exists in the
## records), so on every build today H is absent until one is wired.

## Per-line threshold, glossary theta (default 0.5).
const LINE_THETA: float = 0.5
## How long a reading stays a reading (the source went quiet after it).
## NOT FROM THE RECORDS -- owner to confirm. The live value is the drawer's
## `senses.signal_fresh_ms` when one is handed in; this is its default.
const SIGNAL_FRESH_MS: int = 10000
const SIGNAL_COUNT: int = 6

## line - 1 -> {value: float, source: String, at_ms: int} or null.
var _signals: Array = [null, null, null, null, null, null]
## The latest clock this Senses was handed (tick or sample); -1 before any.
var _clock_ms: int = -1


## The freshness window: the drawer's `senses.signal_fresh_ms`, else the const.
func signal_fresh_ms() -> int:
	var cfg: Object = config if is_instance_valid(config) else null
	if cfg != null:
		var v: Variant = cfg.call("get_value", "senses.signal_fresh_ms")
		if v != null:
			return int(v)
	return SIGNAL_FRESH_MS


## One reading of human line `line` (1..6), value in [0, 1], from a named
## source, stamped `at_ms` on the ring's clock. False when refused (see above).
func put_signal(line: int, value: float, source: String, at_ms: int) -> bool:
	if line < 1 or line > SIGNAL_COUNT or source.strip_edges() == "":
		return false
	if is_nan(value) or is_inf(value) or value < 0.0 or value > 1.0:
		return false
	if _clock_ms >= 0 and at_ms > _clock_ms:
		return false
	_signals[line - 1] = {"value": value, "source": source, "at_ms": at_ms}
	return true


## The source of line `line` went away (an add-on detached): its slot is absent.
func forget_signal(line: int) -> void:
	if line >= 1 and line <= SIGNAL_COUNT:
		_signals[line - 1] = null


## ONE TICK OF THE RING. The clock, the six add-on signals (each a reading or
## null), the six human lines they make (1 / 0 / null) and H, the human
## hexagram, which is null unless all six lines were sensed.
func sample(now_ms: int) -> Dictionary:
	_clock_ms = maxi(_clock_ms, now_ms)
	var fresh_ms: int = signal_fresh_ms()
	var signals: Array = []
	var lines: Array = []
	var bits: int = 0
	var complete: bool = true
	for i in range(SIGNAL_COUNT):
		var sig: Variant = _signals[i]
		if sig != null:
			var age: int = now_ms - int((sig as Dictionary)["at_ms"])
			if age < 0 or age > fresh_ms:
				sig = null
		if sig == null:
			signals.append(null)
			lines.append(null)
			complete = false
			continue
		signals.append((sig as Dictionary).duplicate())
		var yang: bool = float((sig as Dictionary)["value"]) >= LINE_THETA
		lines.append(1 if yang else 0)
		if yang:
			bits |= 1 << i
	var why: Array = []
	for i in range(SIGNAL_COUNT):
		if signals[i] != null:
			why.append(null)
		elif _why[i] != null:
			why.append(String(_why[i]))
		elif _signals[i] != null:
			why.append("the reading went stale")
		else:
			why.append("no reading yet")
	return {
		"time_ms": now_ms,
		"clock": {"source": Clock.the().source(), "base": Clock.BASE, "time_ms": now_ms},
		"signals": signals,
		"lines": lines,
		"human": bits if complete else null,
		"why": why,
		"frame": frame(now_ms),
	}


# -- (s7 actions) the add-ons, line by line ------------------------------------

## THE ADD-ON -> LINE MAP, from the records: interface.json synthesis.user.lines
## ("1 sight: motion in view, 2 sound: level or speech, 3 body: movement,
## 4 place: distance moved, 5 people: peers nearby, 6 prompt: typing or
## speaking") and interface.json config.remap (the same six, in line order).
## Line i is ADDON_LINES[i - 1]. The remap select of 08 is not built: the
## order is the record's default.
const ADDON_LINES: PackedStringArray = Spine.SENSE_KEYS

## Why each line is absent, set by feed_addons (null = it has a reading).
var _why: Array = [null, null, null, null, null, null]
## When the sixteen last read a motion sensor (the "accel" key); -1 never.
var _motion_at_ms: int = -1
## The body reading line 3 was fed this sample (the frame's body is the same
## reading); {} when feed_addons has not run.
var _body_fed: Dictionary = {}
var _body_fed_ms: int = -1


## Line 3, body: movement, read from the motion filter the sixteen already
## run (stillness(): "one is a phone on a table; zero is a walk"), so the
## reading is 1 - stillness(). Present only while a motion sensor has been
## read within the freshness window -- a desktop has none, and a phone that
## stopped reporting is not a phone lying still.
func body_reading(now_ms: int) -> Dictionary:
	if _motion_at_ms < 0:
		return {"absent": "no motion sensor read on this device"}
	if now_ms - _motion_at_ms > signal_fresh_ms():
		return {"absent": "the motion sensor went quiet"}
	return {"value": clampf(1.0 - stillness(), 0.0, 1.0), "source": "accelerometer+gyroscope"}


## THE SIX ADD-ONS, FED. `readings` maps an add-on name (ADDON_LINES) to
## {value: float 0..1, source: String} or {absent: String reason}; a name
## left out reads absent with "no add-on for this line". "body" is read here
## (body_reading) unless the caller hands one. A reading becomes
## put_signal(line, value, source, now_ms); an absent one empties the slot
## (forget_signal) and keeps its reason, so a line never keeps a stale value
## from a source that went away. Returns line -> "ok" | the reason.
func feed_addons(readings: Dictionary, now_ms: int) -> Dictionary:
	_clock_ms = maxi(_clock_ms, now_ms)
	var out: Dictionary = {}
	for i in range(SIGNAL_COUNT):
		var addon: String = ADDON_LINES[i]
		var r: Dictionary = {}
		if readings.has(addon) and readings[addon] is Dictionary:
			r = readings[addon] as Dictionary
		elif addon == "body":
			r = body_reading(now_ms)
		else:
			r = {"absent": "no add-on for this line"}
		if addon == "body":
			_body_fed = r.duplicate()
			_body_fed_ms = now_ms
		if r.has("value") and r.get("value") != null:
			var v: float = float(r["value"])
			var src: String = String(r.get("source", ""))
			if put_signal(i + 1, v, src, now_ms):
				_why[i] = null
				out[addon] = "ok"
				continue
			forget_signal(i + 1)
			_why[i] = "refused reading from '%s'" % src
		else:
			forget_signal(i + 1)
			_why[i] = String(r.get("absent", "no reading"))
		out[addon] = String(_why[i])
	return out


## THE GAUGE (contracts invariants.laws.sixG.gauge: "every value carries its
## local frame (place, time, body)"). One frame per sample, each part a
## reading with its source or null with the reason beside it -- never a
## default place, never "still" for a body nobody sensed.
##   place  null: no location source in this build (ixloc is a native plugin
##          that is not in it)
##   time   the one clock's local-time frame: t_ms on the ring's clock (base
##          engine_ticks), the local hour, the zone (B1, AC-SIXG6)
##   day    the one clock's local-day frame: the local day and date, the zone
##          (habits, coins and the hourly history count days on it)
##   body   line 3's reading: moving (>= theta) or still, its level, its source
func frame(now_ms: int) -> Dictionary:
	var clock: Dictionary = Clock.the().local_time(now_ms)
	var body: Variant = null
	var body_why: Variant = null
	var b: Dictionary = _body_fed if _body_fed_ms == now_ms else body_reading(now_ms)
	if b.has("value"):
		# held: the grip sense (human 3) says YES -- not flat, a hand's jitter or touch.
		var grip: Sense = sense(Sense.HUMAN, 3) if human.size() > 3 else null
		var held: bool = grip != null and grip.present() and grip.score() >= Sense.LOW_SCORE
		body = {"moving": float(b["value"]) >= LINE_THETA, "level": float(b["value"]), "source": String(b["source"]), "held": held}
	else:
		body_why = String(b["absent"])
	return {
		"place": null,
		"time": {"frame": "local_time", "base": String(clock.base), "t_ms": now_ms,
			"local_hour": float(clock.get("hour", 0)) + float(clock.get("minute", 0)) / 60.0,
			"zone_minutes": int(clock.zone_minutes), "source": String(clock.source)},
		"day": Clock.the().local_day(),
		"body": body,
		"why": {"place": "no location source: the ixloc plugin is not in this build", "body": body_why},
	}


var _machine_seat: Dictionary = {"seat": null, "margin": 0.0, "present": false}
var _human_seat: Dictionary = {"seat": null, "margin": 0.0, "present": false}

func seats() -> Dictionary:
	return {"human": _human_seat.duplicate(), "hexy": _machine_seat.duplicate()}

static func _vote(row: Array[Sense], values: Array[float], winner: int) -> Dictionary:
	var present: bool = winner >= 0 and winner < row.size() and row[winner].present() and values[winner] > 0.0
	return {"seat": winner if present else null, "margin": _margin_of(values, winner) if present else 0.0, "present": present}
