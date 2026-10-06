extends Control
## THE APP (s6 screen): builds the ring, ticks it once per second, and hands
## each tick to the screen model (scripts/integration/screen_model.gd), which
## the screen (ui/screen.gd) draws: dials, the cube with the active face, the
## chat band. The ring and the model are the shell; ui/ sees only the model.
## Each tick is also printed as one plain-text readout of page 01 (render()
## below; logcat on a phone, the clean-exit test on desktop). An absent value
## is "absent", never a number.

const CreatureStage = preload("res://scripts/creature/stage.gd")
const Ring = preload("res://scripts/integration/ring.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
## (B1 slice 3) The brain pack inside the app: the export carries packs/, the
## shell's to read (the layer table), handed to the brain's first-launch copy.
const BUNDLED_PACK_DIR: String = "res://packs/" + FlyConnectomeScript.PACK_DIR_NAME
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const NEED_NAMES: Array[String] = ["body", "food", "breath", "rest", "focus", "connection"]
const KeepAdapterScript = preload("res://scripts/logic/senses/adapters/ixkeep_adapter.gd")
const HandIns = preload("res://scripts/integration/hand_ins.gd")
const MeshPeerScript = preload("res://scripts/logic/mesh/mesh_peer.gd")

var ring = null
var model = null
var screen: Control = null
var last: Dictionary = {}
var creature_stage: SubViewport = null
## (B13 slice 2) HEXY LIVES OFF SCREEN. The keep service's beat (once a second,
## delivered on the main thread while the engine's loop is stopped) ticks the
## ring off screen; the Timer below ticks it on screen. Who ticks is decided by
## the one clock in [Driver]; nothing is drawn off screen.
var keep: IxKeepAdapter = null
var driver: Driver = Driver.new()
## The acts sensed on off-screen ticks, handed to the model at the first
## on-screen tick (its chat says each, as it would have).
var _off_sensed: Array = []
## Ring ticks made off screen since launch (the debug probe reads it).
var off_ticks: int = 0


## WHO TICKS THE RING, by the one clock (no flag that can stick):
##   - a tick within SAME_INSTANT_MS of a beat's tick is refused, so the loop
##     and the beat never both tick one instant, and the loop's first frame
##     after a return does not double a tick the beat just made;
##   - a beat ticks only while the loop's last tick is older than
##     LOOP_ALIVE_MS: the loop is not running (off screen). On screen the loop
##     ticks every second, so a beat does nothing; on return the loop's first
##     tick takes over at once.
## It also holds the mesh's radios for a run (on at the run's first beat, off
## when the run stops; never asked when no beat came: the service did not
## start) and decides the one line said when the notification was refused.
class Driver:
	extends RefCounted
	const SAME_INSTANT_MS: int = 500
	const LOOP_ALIVE_MS: int = 1500
	## Android 13 (API 33) asks for the notification; earlier it is not asked.
	const NOTICE_API: int = 13
	const REFUSED_LINE: String = "Hexy kept running off screen without its notification: notifications are off for Hexy."
	## (on: bool) -> Variant: the mesh plugin's keep door (MeshPeer.keep_radios);
	## null back: no plugin, nothing held.
	var radios: Callable = Callable()
	var last_ms: int = -1
	var loop_ms: int = -1
	## The last tick a beat made (the loop yields to it within SAME_INSTANT_MS;
	## loop after loop always ticks: the Timer, or a test's own step()).
	var beat_ms: int = -1
	var kept: bool = false
	## A beat came since the last on-screen tick (the service ran off screen).
	var ran_off: bool = false
	var _said: bool = false

	## The loop's tick at `now_ms`: whether it ticks the ring.
	func admit_loop(now_ms: int) -> bool:
		loop_ms = now_ms
		if beat_ms >= 0 and now_ms - beat_ms < SAME_INSTANT_MS:
			return false
		last_ms = now_ms
		return true

	## A beat of the current run at `now_ms`: whether it ticks the ring.
	func admit_beat(now_ms: int) -> bool:
		ran_off = true
		if not kept and radios.is_valid():
			kept = radios.call(true) != null
		if loop_ms >= 0 and now_ms - loop_ms < LOOP_ALIVE_MS:
			return false
		if last_ms >= 0 and now_ms - last_ms < SAME_INSTANT_MS:
			return false
		last_ms = now_ms
		beat_ms = now_ms
		return true

	## The run stopped (return to the screen, or a stop): the radios go back.
	func stopped() -> void:
		if kept and radios.is_valid():
			radios.call(false)
		kept = false

	## At each on-screen tick: the notification's state ("granted", "denied",
	## ...; null when not asked on this Android) -> the line to say, or "". Said
	## once at the first return after a run with it refused, and again only
	## after the answer changed and was refused again.
	func notice(state: Variant) -> String:
		var ran: bool = ran_off
		ran_off = false
		if state != "denied":
			_said = false
			return ""
		if not ran or _said:
			return ""
		_said = true
		return REFUSED_LINE


func _ready() -> void:
	# (B1 slice 3) First launch: the brain pack inside the app is copied once to
	# the app's storage, before the ring builds the brain, so a fresh install
	# with no network runs the brain from it.
	var pack: Dictionary = FlyConnectomeScript.install_bundled_pack(BUNDLED_PACK_DIR)
	print("hexy pack: %s %s%s" % [FlyConnectomeScript.PACK_DIR_NAME,
		("installed at " if bool(pack.copied) else "at ") + String(pack.dir) if bool(pack.ok) else "not installed",
		"" if bool(pack.ok) else " (%s)" % String(pack.why)])
	ring = Ring.new()
	ring.match_completed.connect(_match_completed)
	model = ScreenModel.new()
	model.config = ring.config
	model.ring = ring
	model.settings["k"] = ring.actions.habit_days
	model.close_requested.connect(_on_close_requested)
	screen = ScreenScript.new()
	add_child(screen)
	creature_stage = CreatureStage.new()
	screen.cube.call("set_creature_stage", creature_stage)
	step()
	screen.call("bind", model)
	var timer := Timer.new()
	timer.wait_time = 1.0
	timer.autostart = true
	timer.timeout.connect(step)
	add_child(timer)
	keep = KeepAdapterScript.new()
	if keep.open():
		keep.beat.connect(_on_beat)
	else:
		keep = null
	driver.radios = Callable(MeshPeerScript, "keep_radios")
	if OS.has_feature("debug") and FileAccess.file_exists("user://keep_probe"): add_child(load("res://scripts/integration/keep_probe.gd").new())


## The activity leaves the screen: the readings come from the service's
## samples, the run starts (the plugin started it natively too: the same run).
## It returns: the engine's readings again, the run stops, the radios go back.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED:
		HandIns.screen(true)
		if keep != null:
			keep.start()
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		HandIns.screen(false)
		if keep != null:
			keep.stop()
		driver.stopped()
		step()


## A beat of the current run (the adapter drops a stopped or older run's).
func _on_beat(_count: int) -> void:
	if ring == null:
		return
	var now: int = ring.clock_ms()
	if driver.admit_beat(now):
		beat_step(now)


## THE OFF-SCREEN TICK: the ring only. Nothing is drawn and the model is not
## updated (its labels, faces and readout are the screen's); what the model
## must know on return it reads from the ring at its first on-screen tick (the
## stream's gate and the hourly marks live in the ring and the stream's own
## instants), and the acts sensed meanwhile are handed to it then.
func beat_step(now: int) -> void:
	if ring == null or (model != null and model.saving_now()):
		return
	var t: Dictionary = ring.tick(now)
	off_ticks += 1
	_off_sensed.append_array(t.get("sensed", []) as Array)


func _exit_tree() -> void:
	driver.stopped()
	if keep != null:
		keep.stop()
		keep.close()
	if model != null:
		model.finish_save()
	if ring != null:
		ring.close()
		ring = null
	if model != null:
		model.config = null
		model.ring = null


func step() -> void:
	if ring == null:
		return
	# 02's habit fractions read this threshold: it follows a runtime change of habit_days.
	if model != null:
		model.settings["k"] = ring.actions.habit_days
	# A 04 Save is encoding on its worker over the ring's skill state: the
	# ring waits (the screen keeps drawing "saving ...").
	if model != null and model.saving_now():
		return
	var now: int = ring.clock_ms()
	if not driver.admit_loop(now):
		return
	last = ring.tick(now)
	if not _off_sensed.is_empty():
		last = last.duplicate()
		last["sensed"] = _off_sensed + (last.get("sensed", []) as Array)
		_off_sensed = []
	model.update(last, now)
	var line: String = driver.notice(notice_state(last))
	if line != "":
		model.say(line, now)
	if creature_stage != null:
		creature_stage.set_growth(int((last.get("growth", {}) as Dictionary).get("phase", 1)) - 1)
		creature_stage.set_corners(last.get("corners", []) as Array)
		creature_stage.creature.body.brain.set_lines(creature_lines(last))
		var heading: Variant = last.get("heading")
		creature_stage.creature.body.brain.heading = deg_to_rad(float(heading)) if heading != null else null
	if screen != null and screen.get("model") != null:
		screen.call("refresh", now)
	print(render(last).replace("\n", " | "))

func _match_completed(result: Dictionary) -> void:
	if model != null:
		model.say("match %s: Sun figure %d of 6, Sun line %d of 5" % [String(result.peer),
			int(result.sun_figure_distance), int(result.sun_line_distance)], ring.clock_ms())


## The notification's state on this phone, from the tick's permissions (the
## door Allow all reads); null below Android 13, where it is never asked.
static func notice_state(tick: Dictionary) -> Variant:
	if not OS.has_feature("android") or int(OS.get_version().get_slice(".", 0)) < Driver.NOTICE_API:
		return null
	return (tick.get("permissions", {}) as Dictionary).get("notifications")


## 08 Leave · Close: the app closes; the ring is closed on exit.
func _on_close_requested() -> void:
	get_tree().quit()


static func render(r: Dictionary) -> String:
	return "\n".join(PackedStringArray([
		"01",
		"X: %s" % figure(r.get("X"), r.get("number_X"), r.get("name_X")),
		"H: %s" % (figure(r.get("H"), r.get("number_H"), r.get("name_H")) if r.get("H") != null
			else "absent (%d/6 lines sensed)" % _sensed(r.get("human_lines", []))),
		"d: %s" % fmt(r.get("d")),
		"k%s: %s" % [k_qualifier(r.get("k"), r.get("fed", [])), moving_line(r.get("k"))],
		"needs%s: %s" % [" (unfed since launch)" if _none_fed(r.get("fed", [])) and r.get("X") != null else "",
			needs_text(r.get("needs", []), r.get("fed", []))],
		String(r.get("line")) if r.get("line") != null else "voice: absent",
	]))


static func figure(bits: Variant, number: Variant, name: Variant) -> String:
	if bits == null:
		return "absent"
	return "%d · %s %s" % [int(bits), str(number), str(name)]


static func moving_line(k: Variant) -> String:
	if k == null:
		return "absent"
	if int(k) == 0:
		return "none"
	return "%d (%s)" % [int(k), NEED_NAMES[int(k) - 1]]


## Every need still at its seed: none fed or touched by an act since launch.
static func _none_fed(fed: Array) -> bool:
	for f in fed:
		if f == true:
			return false
	return true


## The moving line read from a need nothing has fed comes from the seed alone.
static func k_qualifier(k: Variant, fed: Array) -> String:
	if k == null or int(k) == 0 or fed.size() != 6:
		return ""
	return " (unfed since launch)" if fed[int(k) - 1] != true else ""


## When some needs were fed and some not, the unfed ones are marked one by one.
static func needs_text(needs: Array, fed: Array = []) -> String:
	if needs.size() != 6:
		return "absent"
	var mark_each: bool = fed.size() == 6 and not _none_fed(fed)
	var parts: PackedStringArray = PackedStringArray()
	for i in range(6):
		var v: String = "absent" if needs[i] == null else "%.2f" % float(needs[i])
		if mark_each and needs[i] != null and fed[i] != true:
			v += " (unfed)"
		parts.append("%s %s" % [NEED_NAMES[i], v])
	return " · ".join(parts)


static func _sensed(lines: Array) -> int:
	var n: int = 0
	for v in lines:
		if v != null:
			n += 1
	return n


static func fmt(v: Variant) -> String:
	return "absent" if v == null else str(v)



## Never expose the current port's seeded, unfed needs as known line lengths.
## B4 replaces these legacy need bits with the new six-line readings.
static func creature_lines(tick: Dictionary) -> Array:
	var out: Array = [null, null, null, null, null, null]
	var bits: Variant = tick.get("X")
	var fed: Array = tick.get("fed", [])
	var values: Array = tick.get("needs", [])
	if bool(tick.get("mock", false)) or bits == null:
		return out
	for i in range(6):
		if i < fed.size() and fed[i] == true and i < values.size() and values[i] != null:
			out[i] = ((int(bits) >> i) & 1) == 1
	return out
