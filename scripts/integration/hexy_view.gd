extends Control
const Spine = preload("res://scripts/logic/floor/spine.gd")
## THE APP (s6 screen): builds the ring, ticks it once per second, and hands
## each tick to the screen model (scripts/integration/screen_model.gd), which
## the screen (ui/screen.gd) draws: dials, the cube with the active face, the
## chat band. The ring and the model are the shell; ui/ sees only the model.
## Each tick is also printed as one plain-text readout of page 01 (render()
## below; logcat on a phone, the clean-exit test on desktop). An absent value
## is "absent", never a number.

## (cl2, build 533: first frame 8.9 s on the A22) the creature stage and its 3D chain (about 170 KB of
## script: ball, character, RD body) is loaded after the first frame, in _boot_step, not preloaded.
const CREATURE_STAGE: String = "res://scripts/creature/stage.gd"
## (fx1, g544: first frame 8.9 s on the A22) THE FIRST FRAME DRAWS THE SCREEN ONLY. The ring (about
## 0.5 MB of script with everything it wires), the screen model and the rest load by path in the
## boot stages after the first frame, one per frame (_boot_step), so this script's own parse stays
## small. Under a test (no main scene) _ready builds them at once, as before.
const RING_PATH: String = "res://scripts/integration/ring.gd"
const MODEL_PATH: String = "res://scripts/integration/screen_model.gd"
const FLY_PATH: String = "res://scripts/logic/brain/fly_connectome.gd"
const KEEP_PATH: String = "res://scripts/logic/senses/adapters/ixkeep_adapter.gd"
const HAND_INS_PATH: String = "res://scripts/integration/hand_ins.gd"
const MESH_PEER_PATH: String = "res://scripts/logic/mesh/mesh_peer.gd"
const MOTION_SEAM_PATH: String = "res://scripts/logic/senses/motion_seam.gd"
const CreatureDrive = preload("res://scripts/creature/drive.gd")
## (B1 slice 3) The brain pack inside the app: the export carries packs/, the
## shell's to read (the layer table), handed to the brain's first-launch copy.
const PACK_DIR_NAME: String = "ffbrain-flywire-v2"  # = _load(FLY_PATH).PACK_DIR_NAME (test_boot_weight checks)
const BUNDLED_PACK_DIR: String = "res://packs/" + PACK_DIR_NAME
const ScreenScript = preload("res://ui/screen.gd")
const NEED_NAMES: Array[String] = Spine.LINE_LABELS
## (st2) Boot timing: one "hexy boot:" line per start-up block (logcat on a
## phone), ms since the engine started. Off: no line.
const BOOT_TIMING: bool = true

## (cu1) The catch-up's summary at its end, {rows, first_ms, last_ms,
## gap_max_ms, mesh_in} (the debug probe logs it).
signal replayed(summary: Dictionary)

var ring = null
var model = null
var screen: Control = null
var last: Dictionary = {}
var creature_stage: SubViewport = null
## (B13 slice 2) HEXY LIVES OFF SCREEN. The keep service's beat (once a second,
## delivered on the main thread while the engine's loop is stopped) ticks the
## ring off screen; the Timer below ticks it on screen. Who ticks is decided by
## the one clock in [Driver]; nothing is drawn off screen.
var keep = null  # an IxKeepAdapter (loaded by path)
var driver: Driver = Driver.new()
## The acts sensed on off-screen ticks, handed to the model at the first
## on-screen tick (its chat says each, as it would have).
var _off_sensed: Array = []
## Ring ticks made off screen since launch (the debug probe reads it).
var off_ticks: int = 0
## (sf1) The cadence last said in a proof line (spm, -1 none) and when (ms).
var _proof_spm: float = -1.0
var _proof_ms: int = -1
## (sf2) The step feed's proof line: the last one's instant, how many were said.
const FEED_PROOF_MS: int = 2000
var _feed_proof_ms: int = -1
var feed_proofs: int = 0
## (cu1) Where a kept mesh payload goes on replay; invalid: [hand_mesh]
## (a test hands its own).
var mesh_hand: Callable = Callable()
## (cu1) A return is under way: at the replay's end the screen takes over;
## and a replay started by a queued beat is followed by one more drain.
var _resuming: bool = false
var _drain_again: bool = false
## (st2) THE BOOT AFTER THE FIRST FRAME. _ready draws the ring on the sketch
## brain with the voice held; the frames below run the rest, one stage at a
## time: "wait" (the first frame is drawn), "pack" (the brain pack installed),
## "brain" (the connectome takes over), "voice" (the voice let go), "done".
## A test that builds the view by hand never boots (""); boot_now() runs it all.
var boot_stage: String = ""
var _boot_frames: int = 0
var _boot_us: int = 0
## The install's answer ({ok, copied, dir, why, recovered}); {} until it ran.
var boot_pack: Dictionary = {}
## (st2) The install runs on its own thread (a first copy is seconds of disk);
## the frames go on, the ring on the sketch tier.
var _pack_thread: Thread = null
## (st2) The connectome's native load runs on the plugin's ffbrain thread;
## the brain stage waits for it by frames.
var _brain_loading: bool = false
const BOOT_WAIT_FRAMES: int = 2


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
	## (cu1) THE CATCH-UP. Rows of beats the service kept while the engine's loop
	## was stopped, replayed on return, CHUNK per frame so the first frame is not
	## blocked. Each item {ms, sensors} (sensors null: a slice without senses).
	const CHUNK: int = 600
	## The brain's own cap on one step (character.gd); a gap wider than this
	## between two instants is stepped in slices of it, without senses.
	const SLICE_MS: int = 1000  # = int(Character.MAX_STEP_SEC * 1000.0) (test_boot_weight checks)
	## At most this many slices fill one gap (an hour of seconds).
	const MAX_SLICES: int = 3600
	var _queue: Array = []
	var _at: int = 0
	var _inbox: Array = []
	var _in: int = 0
	var summary: Dictionary = {}

	## Whether a replay is under way (beats and the loop yield to it).
	func replaying() -> bool:
		return _at < _queue.size()

	## (cu1) Set up the replay of `rows` (the adapter's drain, oldest first) and
	## the mesh's kept `inbox` (by instant), up to `now_ms`. Rows outside
	## (last tick, now] (the engine's clock and the boot clock part in deep
	## sleep) are CLAMPED in, order and spacing kept where they fit, counted,
	## never dropped. Between the last tick and the first row, and between
	## rows, a gap wider than SLICE_MS (rows dropped at the native cap, the
	## service stopped) is stepped in slices without senses.
	func replay(rows: Array, inbox: Array, now_ms: int) -> void:
		_queue = []
		_at = 0
		_inbox = inbox
		_in = 0
		var ts: Array = []
		for r: Dictionary in rows:
			ts.append(int(r["ms"]))
		var clamped: int = _clamp(ts, last_ms, now_ms)
		var prev: int = last_ms
		var gap_max: int = 0
		var first: int = -1
		var kept: int = 0
		for i in rows.size():
			var t: int = int(ts[i])
			if prev >= 0 and t <= prev:
				continue
			if first >= 0:
				gap_max = maxi(gap_max, t - prev)
			if prev >= 0:
				_slices(prev, t)
			_queue.append({"ms": t, "sensors": (rows[i] as Dictionary).get("sensors", {})})
			if first < 0:
				first = t
			prev = t
			kept += 1
		summary = {"rows": kept, "first_ms": first, "last_ms": prev if kept > 0 else -1,
			"gap_max_ms": gap_max, "mesh_in": inbox.size(), "clamped": clamped}

	## (cu1) Moves the instants `ts` (in order) into (lo, hi]: the whole run is
	## shifted up past `lo` and down under `hi` (spacing kept); if it does not
	## fit, it is spread evenly over the span. Returns how many moved.
	static func _clamp(ts: Array, lo: int, hi: int) -> int:
		var n: int = ts.size()
		if n == 0:
			return 0
		var was: Array = ts.duplicate()
		var floor_ms: int = lo if lo >= 0 else mini(int(ts[0]), hi) - 1
		if int(ts[0]) <= floor_ms:
			var up: int = floor_ms + SLICE_MS - int(ts[0])
			for i in n:
				ts[i] = int(ts[i]) + up
		if int(ts[n - 1]) > hi:
			var down: int = mini(int(ts[n - 1]) - hi, int(ts[0]) - floor_ms - 1)
			for i in n:
				ts[i] = int(ts[i]) - down
		if int(ts[n - 1]) > hi:
			for i in n:
				ts[i] = floor_ms + int(float(hi - floor_ms) * float(i + 1) / float(n))
		var moved: int = 0
		for i in n:
			if int(ts[i]) != int(was[i]):
				moved += 1
		return moved

	## (cu1) The slices between two instants `a` < `b`, without senses: one per
	## SLICE_MS while that makes at most MAX_SLICES (an hour); a wider span is
	## spread evenly over MAX_SLICES, so a week away replays an hour's ticks
	## plus the buffered rows (the brain caps each step at SLICE_MS anyway).
	func _slices(a: int, b: int) -> void:
		var n: int = 0
		var s: int = a + SLICE_MS
		while 2 * (b - s) > SLICE_MS:
			n += 1
			s += SLICE_MS
		if n <= MAX_SLICES:
			for i in n:
				_queue.append({"ms": a + SLICE_MS * (i + 1), "sensors": null})
			return
		for i in MAX_SLICES:
			_queue.append({"ms": a + int(float(b - a) * float(i + 1) / float(MAX_SLICES + 1)), "sensors": null})

	## (cu1) The next chunk: up to CHUNK items, each `step.call(ms)` after the
	## mesh items due by that instant went to `hand.call(item)` and the row's
	## sample to the motion seam. Returns whether the replay is done; at its end
	## the rest of the inbox is handed over and the live door is back.
	func replay_chunk(step: Callable, hand: Callable) -> bool:
		var end: int = mini(_at + CHUNK, _queue.size())
		while _at < end:
			var item: Dictionary = _queue[_at]
			_at += 1
			var t: int = int(item["ms"])
			while _in < _inbox.size() and int((_inbox[_in] as Dictionary)["ms"]) <= t:
				hand.call(_inbox[_in])
				_in += 1
			load(MOTION_SEAM_PATH).replay_sample(item["sensors"] if item["sensors"] is Dictionary else {})
			last_ms = t
			step.call(t)
		if replaying():
			return false
		while _in < _inbox.size():
			hand.call(_inbox[_in])
			_in += 1
		load(MOTION_SEAM_PATH).end_replay()
		_queue = []
		_at = 0
		_inbox = []
		_in = 0
		return true

	## The loop's tick at `now_ms`: whether it ticks the ring.
	func admit_loop(now_ms: int) -> bool:
		if replaying():
			return false
		loop_ms = now_ms
		if beat_ms >= 0 and now_ms - beat_ms < SAME_INSTANT_MS:
			return false
		last_ms = now_ms
		return true

	## (cu1) A beat with the catch-up wired: whether it starts a catch-up (the
	## rows tick the ring, the beat itself never does). Dropped during a replay
	## and while the loop is alive, as [admit_beat].
	func admit_catch_up(now_ms: int) -> bool:
		if replaying():
			return false
		ran_off = true
		if not kept and radios.is_valid():
			kept = radios.call(true) != null
		return not (loop_ms >= 0 and now_ms - loop_ms < LOOP_ALIVE_MS)

	## A beat of the current run at `now_ms`: whether it ticks the ring.
	func admit_beat(now_ms: int) -> bool:
		# (cu1) A beat queued while the loop was stopped, delivered during the
		# replay of its own rows: those rows tick it, so it ticks nothing.
		if replaying():
			return false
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


## (st2) One boot timing line: the block's name, its own ms, ms since start.
static func _load(path: String) -> GDScript:
	return load(path) as GDScript


static func boot_mark(block: String, since_us: int) -> void:
	if BOOT_TIMING:
		print("hexy boot: %s %d ms (at %d ms)" % [block, (Clock.the().ticks_us() - since_us) / 1000, Clock.the().ticks_ms()])


func _ready() -> void:
	# (fx1) THE FIRST FRAME DRAWS THE SCREEN ONLY (disc, radar rings, chat bar). As the app's main
	# scene the ring, the model, the first tick and the timer come in the boot stages after it, one
	# per frame (_boot_step: ring, model, tick). A test (the view added under the root) gets them all
	# here at once, as before.
	if get_tree().current_scene == self:
		_add_screen()
		boot_stage = "wait"
		_boot_frames = 0
		return
	_build_ring()
	_build_model()
	_add_screen()
	_first_tick()
	boot_stage = "wait"
	_boot_frames = 0


## (st2) The ring comes up on the sketch brain (the hold: nothing of the pack is read) with the
## voice held; the pack install, the connectome and the voice load run after the first frame is
## drawn (_boot_step), and the ring ticks on the sketch tier until each is ready.
func _build_ring() -> void:
	var t0: int = Clock.the().ticks_us()
	var fly: GDScript = _load(FLY_PATH)
	fly.held = "start-up"
	ring = _load(RING_PATH).new()
	fly.held = ""
	ring.actions.voice_held = true
	ring.match_completed.connect(_match_completed)
	boot_mark("ring", t0)


func _build_model() -> void:
	var t0: int = Clock.the().ticks_us()
	model = _load(MODEL_PATH).new()
	model.config = ring.config
	model.ring = ring
	model.settings["k"] = ring.actions.habit_days
	model.close_requested.connect(_on_close_requested)
	ring.actions.chat_changed.connect(_chat_changed)
	# (gd6, build 756) a link up, proven or gone redraws now (the blip within a frame)
	if ring.mesh != null and ring.mesh.has_signal("found_changed"):
		ring.mesh.found_changed.connect(func() -> void: call_deferred("step"))
	boot_mark("model", t0)


## (f5) Radio delivery goes straight to the same chat store the tick reads.
func _chat_changed(lines: Array) -> void:
	model.receive_chat(lines, ring.clock_ms())


func _add_screen() -> void:
	var t0: int = Clock.the().ticks_us()
	screen = ScreenScript.new()
	add_child(screen)
	# (cl2, gate h0: first frame 10-24 s on the A22) the creature's 3D stage (its materials
	# and shaders, the RD shell) is built after the first frame, in _boot_step.
	boot_mark("screen", t0)


func _first_tick() -> void:
	var t0: int = Clock.the().ticks_us()
	step()
	# (cl1, gate 1) the app always wakes on Connect, whatever the first tick left.
	model.wake(Clock.now_ms())
	screen.call("bind", model)
	boot_mark("first tick", t0)
	var timer := Timer.new()
	timer.wait_time = 1.0
	timer.autostart = true
	timer.timeout.connect(step_spread)
	add_child(timer)
	keep = _load(KEEP_PATH).new()
	if keep.open():
		keep.beat.connect(_on_beat)
	else:
		keep = null
	driver.radios = Callable(_load(MESH_PEER_PATH), "keep_radios")
	if OS.has_feature("debug") and FileAccess.file_exists("user://keep_probe"): add_child(load("res://scripts/integration/keep_probe.gd").new())


## (st2) One stage of the boot per call; false when there is nothing left.
func _boot_step() -> bool:
	match boot_stage:
		"wait":
			_boot_frames += 1
			if _boot_frames < BOOT_WAIT_FRAMES:
				return true
			_boot_us = Clock.the().ticks_us()
			boot_stage = "ring" if ring == null else "creature"
		"ring":
			_build_ring()
			boot_stage = "model"
		"model":
			_build_model()
			boot_stage = "tick"
		"tick":
			_first_tick()
			boot_stage = "creature"
		"creature":
			boot_stage = "pack"
			_boot_us = Clock.the().ticks_us()
			# (cl2) the first frame is drawn: now the creature's 3D stage.
			var tc: int = Clock.the().ticks_us()
			creature_stage = (load(CREATURE_STAGE) as GDScript).new()
			screen.cube.call("set_creature_stage", creature_stage)
			if not last.is_empty():
				creature_stage.drive(CreatureDrive.of(last, Clock.now_ms()))
			screen.call("refresh")
			boot_mark("creature", tc)
		"pack":
			# (B1 slice 3) First launch: the brain pack inside the app is copied
			# once to the app's storage, so a fresh install with no network runs
			# the brain from it.
			if _pack_thread == null:
				_pack_thread = Thread.new()
				_pack_thread.start(func() -> Dictionary: return _load(FLY_PATH).install_bundled_pack(BUNDLED_PACK_DIR))
				return true
			if _pack_thread.is_alive():
				return true
			var pack: Variant = _pack_thread.wait_to_finish()
			_pack_thread = null
			_pack_done(pack if pack is Dictionary else {"ok": false, "copied": false, "dir": "", "why": "the install thread answered nothing"})
		"brain":
			if not _brain_loading:
				_brain_loading = _load(FLY_PATH).native_load_begin()
				if _brain_loading:
					return true
			elif _load(FLY_PATH).native_load_pending():
				return true
			_brain_loading = false
			_brain_in()
		"voice":
			if ring != null:
				ring.actions.voice_held = false
			boot_stage = "done"
			boot_mark("voice let go", _boot_us)
		_:
			return false
	return true


## (st2) The whole boot now, in order (a test's way; the app runs it by frames).
func boot_now() -> void:
	if boot_stage == "" or boot_stage == "wait":
		boot_stage = "ring" if ring == null else "pack"
		_boot_us = Clock.the().ticks_us()
	while _boot_step():
		if _pack_thread != null or _brain_loading:
			OS.delay_msec(1)


func _pack_done(pack: Dictionary) -> void:
	boot_pack = pack
	print("hexy pack: %s %s%s" % [_load(FLY_PATH).PACK_DIR_NAME,
		("installed at " if bool(pack.get("copied", false)) else "at ") + String(pack.get("dir", "")) if bool(pack.get("ok", false)) else "not installed",
		"" if bool(pack.get("ok", false)) else " (%s)" % String(pack.get("why", ""))])
	boot_mark("pack", _boot_us)
	_boot_us = Clock.the().ticks_us()
	boot_stage = "brain"


## The connectome takes over the sketch brain the ring ticked on.
func _brain_in() -> void:
	var ch: Variant = ring.brain.character if ring != null and ring.get("brain") != null else null
	var why_not: String = _load(FLY_PATH).adopt(ch) if ch != null else "no ring"
	print("hexy boot: brain %s" % ("real" if why_not == "" else "sketch (%s)" % why_not))
	boot_mark("brain", _boot_us)
	_boot_us = Clock.the().ticks_us()
	boot_stage = "voice"


## The activity leaves the screen: the readings come from the service's
## samples, the run starts (the plugin started it natively too: the same run).
## It returns: the engine's readings again, the run stops, the radios go back.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED:
		_load(HAND_INS_PATH).screen(true)
		if keep != null:
			keep.start(ring.clock_ms() if ring != null else -1)
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		if ring != null:
			ring.actions.forget_grants()  # (bg1) an answer given in Settings is read now
		if keep != null:
			keep.stop()
		driver.stopped()
		# (cu1) THE CATCH-UP: the rows the service kept while the loop was
		# stopped are replayed first, off screen (the seam reads each row's own
		# sample, the trace is not fed), then the screen takes over. A replay a
		# queued beat already started goes on; the rest is drained after it.
		_resuming = true
		if driver.replaying():
			_drain_again = true
			return
		if _catch_up():
			return
		_resuming = false
		_back_on_screen()


## (cu1) Drains the kept rows and the mesh's payloads and starts their replay
## (its first chunk now). False: nothing to replay, or no catch-up door.
func _catch_up() -> bool:
	if ring == null or keep == null or not _load(KEEP_PATH).drain_source.is_valid():
		return false
	var now: int = ring.clock_ms()
	driver.replay(keep.drain(now), _load(KEEP_PATH).inbox(now), now)
	if not driver.replaying():
		return false
	_brain_catch_up(true)
	replay_frame()
	return true


## (bg1) Tells the brain a replay of the time away runs (on) or ended (off):
## at the end what it could not live is settled, not carried as owed.
func _brain_catch_up(on: bool) -> void:
	var b: Variant = ring.get("brain") if ring != null else null
	if b == null:
		return
	var c: Variant = (b as Object).get("character")
	if c != null and (c as Object).has_method("catch_up"):
		(c as Object).call("catch_up", on)


## The screen takes over: the engine's readings again, and the loop ticks.
func _back_on_screen() -> void:
	_load(HAND_INS_PATH).screen(false)
	step()


## (cu1) One frame of the catch-up: a chunk of rows through the off-screen
## tick, the mesh's kept payloads handed over by instant. At its end the
## summary goes out and the screen shows the live state after the last row.
func replay_frame() -> void:
	if not driver.replaying():
		return
	if driver.replay_chunk(beat_step, mesh_hand if mesh_hand.is_valid() else hand_mesh):
		_brain_catch_up(false)
		replayed.emit(driver.summary)
		if not _resuming:
			return
		if _drain_again:
			_drain_again = false
			if _catch_up():
				return
		_resuming = false
		_back_on_screen()


var _hitch_said_ms: int = -1
## (b180) the brain's queued steps run here, BRAIN_BUDGET_US a frame (scripts/logic/brain/character.gd).
const BRAIN_BUDGET_US: int = 6000
var _pump_said_ms: int = -1


func _pump_brain() -> void:
	var ch: Variant = ring.brain.character if ring != null and ring.get("brain") != null else null
	if ch == null or not (ch is Object and (ch as Object).has_method("pump")):
		return
	# (b180) the fly brain's steps on their own thread; the beats' closes here
	# (b186) only a view in the tree runs the thread: _exit_tree joins it (a view built off the
	# tree, as a test's, pumps here; a thread nobody joins outlives its brain at exit)
	if is_inside_tree() and (ch as Object).has_method("start_thread"):
		ch.call("start_thread")
	var left: int = int(ch.call("pump", BRAIN_BUDGET_US))
	var now: int = Clock.now_ms()
	if now - _pump_said_ms > 5000:
		_pump_said_ms = now
		print("hexy brain pump: waiting=%d done=%d worst=%d us fps=%d" % [left, int(ch.get("pumped")), int(ch.get("pump_worst_us")), Engine.get_frames_per_second()])
		ch.set("pump_worst_us", 0)
func _process(_delta: float) -> void:
	# (b176) a frame past 100 ms is said once per 5 s (logcat: hexy hitch).
	if _delta > 0.1 and boot_stage == "done" and Clock.now_ms() - _hitch_said_ms > 5000:
		_hitch_said_ms = Clock.now_ms()
		print("hexy hitch: frame %d ms" % int(_delta * 1000.0))
	_spread_frame()
	_pump_brain()
	if boot_stage != "" and boot_stage != "done":
		_boot_step()
	_attach_live_deck()
	_attach_net_shell()
	_attach_live_glass()
	_attach_teach_find()
	_attach_reflect_oracle()
	_attach_game()
	_attach_learn_pipes()
	_attach_share_pipes()
	_attach_agent_chat()
	if driver.replaying():
		replay_frame()
	elif ring != null and ring.senses != null:
		# (sf1) The step detector reads about 16 samples a second or more; the
		# 1 s tick alone cannot show a step. Off screen this does nothing.
		ring.senses.feed_steps(ring.clock_ms())
	_proof_feed()
	# The room's first rhythm beat cannot wait for the one-second shell tick.
	# On a successful frame buzz, put its mark into the current Share reading.
	if ring != null and ring.together != null and model != null and screen != null and not driver.replaying():
		var together_view: Variant = model.tick.get("together")
		if together_view is Dictionary and (together_view as Dictionary).get("kind") == Spine.DOOR_RHYTHM:
			if ring.together.pulse_rhythm():
				(together_view as Dictionary)["buzz"] = true
				if int(model.state) == 6:
					screen.call("refresh", ring.clock_ms())
			# (ck2) the countdown's marks between ticks: a late joiner draws the ones left
			var count: Variant = ring.together.pulse_count()
			if count != (together_view as Dictionary).get("count"):
				(together_view as Dictionary)["count"] = count
				if int(model.state) == 6:
					screen.call("refresh", ring.clock_ms())
		elif together_view is Dictionary and (together_view as Dictionary).get("kind") == Spine.DOOR_SONG:
			var before: String = str((together_view as Dictionary).get("song_state", "")) if (together_view as Dictionary).get("song_state") is String else ""
			var after: String = ring.together.pulse_song()
			if after != before:
				(together_view as Dictionary)["song_state"] = after
				if int(model.state) == 6:
					screen.call("refresh", ring.clock_ms())


## (port batch 1) R5 - the one generator of the live wire (ix64-hexy scripts/voice/live_deck.gd),
## attached as its net_wiring.setup_live does, once the mesh has opened its live stream.
const LIVE_DECK_PATH: String = "res://scripts/integration/live_deck.gd"
var live_deck: Node = null
func _attach_live_deck() -> void:
	if live_deck != null or ring == null or ring.mesh == null or ring.mesh.get("live_stream") == null:
		return
	live_deck = (load(LIVE_DECK_PATH) as GDScript).new()
	live_deck.name = "LiveDeck"
	live_deck.now_ns = func(): return Clock.the().ticks_ns()
	add_child(live_deck)
	live_deck.attach(ring.mesh.live_stream)
	live_deck.noted.connect(func(line: String): print("live: ", line))


## (port batch 3) 02 Live's body on the glass and driving Hexy (scripts/integration/live_glass.gd):
## the original's picture surface and skeleton overlay, fed by the original body and pose seams
## that ring.actions.body (body_live.gd) opens; bound again when the ring's BodyLive changes.
const LIVE_GLASS_PATH: String = "res://scripts/integration/live_glass.gd"
var live_glass: Node = null
func _attach_live_glass() -> void:
	if ring == null or ring.get("actions") == null or (boot_stage != "" and boot_stage != "done"):
		return
	if live_glass == null:
		live_glass = (load(LIVE_GLASS_PATH) as GDScript).new()
		live_glass.name = "LiveGlass"
		live_glass.model_of = func() -> Object: return model
		live_glass.screen_of = func() -> Object: return screen
		live_glass.stage_of = func() -> Object: return creature_stage
		live_glass.ring_of = func() -> Object: return ring
		live_glass.shell_of = func() -> Object: return net_shell
		add_child(live_glass)
	live_glass.bind(ring.actions.get("body"))


## (port batch 4) 03 Teach's find (scripts/integration/teach_find.gd): the original's see
## screen (chips), back-camera picture, find pulse and guidance over net_shell's WorldSense
## (the LOOK lane's seam, batch 2); bound again when the shell's seam changes.
const TEACH_FIND_PATH: String = "res://scripts/integration/teach_find.gd"
var teach_find: Node = null
func _attach_teach_find() -> void:
	# (build 149: no teach_pipes on the A22) attached after boot even without the mesh's shell;
	# the camera seam is bound once the shell has one.
	if boot_stage != "" and boot_stage != "done":
		return
	if teach_find == null:
		teach_find = (load(TEACH_FIND_PATH) as GDScript).new()
		teach_find.name = "TeachFind"
		teach_find.model_of = func() -> Object: return model
		teach_find.screen_of = func() -> Object: return screen
		teach_find.stage_of = func() -> Object: return creature_stage
		teach_find.ring_of = func() -> Object: return ring
		teach_find.say = func(line: String) -> void:
			if model != null and ring != null:
				model.say(line, ring.clock_ms())
		add_child(teach_find)
	if net_shell != null and net_shell.get("world") != null:
		teach_find.bind(net_shell.world)


## (port batch 5) 07 Reflect's oracle (scripts/integration/reflect_oracle.gd): the original's
## oracle glass (now / mandala / becomes), its six-tap coin cast and its reading cards, up
## while Reflect is the face in front.
const REFLECT_ORACLE_PATH: String = "res://scripts/integration/reflect_oracle.gd"
var reflect_oracle: Node = null
func _attach_reflect_oracle() -> void:
	if reflect_oracle != null or screen == null or (boot_stage != "" and boot_stage != "done"):
		return
	# (gd6 Reflect redesign) the model's one controller, the one its taps already reach
	reflect_oracle = (load(REFLECT_ORACLE_PATH) as GDScript).call("of", model)
	reflect_oracle.name = "ReflectOracle"
	reflect_oracle.model_of = func() -> Object: return model
	reflect_oracle.screen_of = func() -> Object: return screen
	add_child(reflect_oracle)


## (game, owner GO 2026-11-21) The game on the 64-hexagram board: one cast from shakes, quests,
## explore (scripts/integration/hexy_game.gd), bound to the model the chat and taps reach.
const HEXY_GAME_PATH: String = "res://scripts/integration/hexy_game.gd"
var hexy_game: Node = null
func _attach_game() -> void:
	if hexy_game != null or model == null or ring == null or (boot_stage != "" and boot_stage != "done"):
		return
	hexy_game = (load(HEXY_GAME_PATH) as GDScript).new()
	hexy_game.name = "HexyGame"
	hexy_game.ring_of = func() -> Object: return ring
	hexy_game.stage_of = func() -> Object: return creature_stage
	hexy_game.call("bind", model)
	add_child(hexy_game)


## (gd6, owner-approved Learn redesign: "remove the rectangle inside dashboard; six skill slots
## only") 04 Learn is six skill slots on the face (ui/faces/face_learn.gd); the inside dashboard
## (learn_inside.gd) is no longer mounted. Its one-pipe controller is created at startup.
const SHARE_PIPES_PATH: String = "res://scripts/integration/share_pipes.gd"
var share_pipes: Node = null
func _attach_share_pipes() -> void:
	if share_pipes != null or (boot_stage != "" and boot_stage != "done"):
		return
	share_pipes = (load(SHARE_PIPES_PATH) as GDScript).new()
	share_pipes.name = "SharePipes"
	share_pipes.model_of = func() -> Object: return model
	share_pipes.clock_ms = func() -> int: return ring.clock_ms() if ring != null else Clock.now_ms()
	share_pipes.screen_of = func() -> Object: return screen
	share_pipes.shell_of = func() -> Object: return net_shell
	add_child(share_pipes)


const LEARN_PIPES_PATH: String = "res://scripts/integration/learn_pipes.gd"
var learn_pipes: Node = null
func _attach_learn_pipes() -> void:
	if learn_pipes != null or (boot_stage != "" and boot_stage != "done"):
		return
	learn_pipes = (load(LEARN_PIPES_PATH) as GDScript).new()
	learn_pipes.name = "LearnPipes"
	learn_pipes.model_of = func() -> Object: return model
	learn_pipes.clock_ms = func() -> int: return ring.clock_ms() if ring != null else Clock.now_ms()
	add_child(learn_pipes)


## (port batch 7) The agent behind the chat on every page (scripts/integration/agent_chat.gd): the
## original's agent loop, tools, notes and turn machine (mind_wiring setup_agent / setup_turn),
## the ask sheet, over the port's Mnn lane, WorldSense, P2P chat lane and wallet.
const AGENT_CHAT_PATH: String = "res://scripts/integration/agent_chat.gd"
var agent_chat: Node = null
func _attach_agent_chat() -> void:
	if ring == null or ring.get("actions") == null or net_shell == null or net_shell.get("world") == null 			or (boot_stage != "" and boot_stage != "done"):
		return
	if agent_chat == null:
		agent_chat = (load(AGENT_CHAT_PATH) as GDScript).new()
		agent_chat.name = "AgentChat"
		agent_chat.model_of = func() -> Object: return model
		agent_chat.ring_of = func() -> Object: return ring
		add_child(agent_chat)
	agent_chat.bind(ring, net_shell.world)


## (port batch 2) The original's net lanes (scripts/integration/net_shell.gd) live in the tree
## as main.gd's members do (their decks are Nodes that run on _process); a line one of them
## speaks (main.gd _speak) is said on the screen.
var net_shell: Node = null
func _attach_net_shell() -> void:
	if ring == null or ring.mesh == null or ring.mesh.get("net_shell") == null:
		return
	if net_shell == ring.mesh.net_shell:
		return
	net_shell = ring.mesh.net_shell
	if not net_shell.is_inside_tree():
		add_child(net_shell)
	# (b176) Share's share: the newest camera picture (teach_find keeps it on the model)
	net_shell.set("peek_source", func() -> PackedByteArray:
		return model.get_meta("teach_look_jpeg", PackedByteArray()) if model != null else PackedByteArray())
	net_shell.spoke.connect(func(line: String):
		if model != null:
			model.say(line, ring.clock_ms()))


## (cu1) A payload the mesh kept off screen, handed over as it would have
## arrived: through the plugin's own signal to whatever listens (MeshPeer).
## No plugin: nothing listens, it is dropped.
static func hand_mesh(item: Dictionary) -> void:
	var p: Object = _load(MESH_PEER_PATH).plugin
	if p != null and p.has_signal("event_received"):
		p.emit_signal("event_received", String(item["endpoint"]), String(item["text"]))


## A beat of the current run (the adapter drops a stopped or older run's).
func _on_beat(_count: int) -> void:
	if ring == null:
		return
	var now: int = ring.clock_ms()
	# (cu1) With the catch-up wired every off-screen tick comes from the kept
	# rows (this beat's own row among them), replayed whole off screen; a beat
	# queued before the return drains first, so no row is passed over.
	if keep != null and _load(KEEP_PATH).drain_source.is_valid():
		if driver.admit_catch_up(now) and _catch_up():
			while driver.replaying():
				replay_frame()
		return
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
	var bch: Variant = ring.brain.character if ring != null and ring.get("brain") != null else null
	if bch != null:
		bch.call("stop_thread")
	if _pack_thread != null:
		_pack_thread.wait_to_finish()
		_pack_thread = null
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
	if not _step_ring(now):
		return
	if ring.has_method("tick_mesh"):
		ring.call("tick_mesh")
	_ring_b()
	_step_model(now)
	_step_creature(now)
	_step_screen(now)


## (b176 freeze) THE TICK SPREAD OVER FRAMES. The one-second tick ran the ring, the model,
## the creature and the screen in one frame: a periodic main-thread stall that froze Hexy
## about every second. The Timer now runs one stage per frame (ring, model, creature,
## screen); step() above keeps the whole tick at once for the tests and the catch-up.
var _spread: int = -1
var _spread_now: int = 0
const SPREAD_STAGES: int = 6
## The longest stage of the last spread tick (us) and its name: the hitch line reads it.
var spread_worst: Array = [0, ""]


func step_spread() -> void:
	if ring == null or _spread >= 0:
		return
	if model != null:
		model.settings["k"] = ring.actions.habit_days
	if model != null and model.saving_now():
		return
	var now: int = ring.clock_ms()
	if not driver.admit_loop(now):
		return
	_spread_now = now
	_spread = 0
	spread_worst = [0, ""]
	_spread_frame()


## One stage of the spread tick; called from _process each frame until done.
func _spread_frame() -> void:
	if _spread < 0:
		return
	var t0: int = Clock.now_us()
	var nm: String = ["ring", "ring_mesh", "ring_b", "model", "creature", "screen"][_spread]
	match _spread:
		0:
			if not _step_ring(_spread_now):
				return
		# (b187) the ring's mesh pump and its second half, each on its own frame
		1: ring.call("tick_mesh") if ring.has_method("tick_mesh") else null
		2: _ring_b()
		3: _step_model(_spread_now)
		4: _step_creature(_spread_now)
		5: _step_screen(_spread_now)
	var us: int = Clock.now_us() - t0
	if us > int(spread_worst[0]):
		spread_worst = [us, nm]
	_spread += 1
	if _spread >= SPREAD_STAGES:
		_spread = -1
		if int(spread_worst[0]) > 50_000:
			print("hexy hitch: tick stage %s %d ms" % [spread_worst[1], int(spread_worst[0]) / 1000])


func _step_ring(now: int) -> bool:
	# (b180) the brain thread waits while the tick reads the brain
	var ch: Variant = ring.brain.character if ring.get("brain") != null else null
	var lk: Mutex = ch.get("brain_lock") if ch != null else null
	if lk != null and not lk.try_lock():
		# (b181) the brain thread is mid-step: never wait on the main thread; next frame
		ch.set("main_wants", true)
		return false
	last = ring.tick_a(now) if ring.has_method("tick_a") else ring.tick(now)
	if lk != null:
		lk.unlock()
	return true


func _ring_b() -> void:
	if ring.has_method("tick_b"):
		last = ring.tick_b()
	if not _off_sensed.is_empty():
		last = last.duplicate()
		last["sensed"] = _off_sensed + (last.get("sensed", []) as Array)
		_off_sensed = []


func _step_model(now: int) -> void:
	model.update(last, now)
	var line: String = driver.notice(notice_state(last))
	if line != "":
		model.say(line, now)


func _step_creature(now: int) -> void:
	if creature_stage != null:
		var steady: int = int((last.get("growth", {}) as Dictionary).get("phase", 1)) - 1
		# (game step 7) the higher of the quests' xp level and the steady-days growth (size only)
		creature_stage.set_growth(int(hexy_game.call("growth_phase", steady)) if hexy_game != null else steady)
		creature_stage.set_corners(last.get("corners", []) as Array)
		# (mascot) the states Hexy shows: the agent's turn, the chat, Teach's find, a friend near, the night
		var turn_state: String = "idle"
		if agent_chat != null and agent_chat.get("turn") != null:
			turn_state = String(agent_chat.turn.call("state"))
		var hour: int = Clock.the().local_seconds_of_day() / 3600
		creature_stage.wire_tick(last)
		creature_stage.mascot_tick({"turn": turn_state,
			"chat_open": screen != null and bool(screen.call("chat_open")),
			"find": model != null and String(model.get_meta("teach_active", "")) == "find",
			"peers": last.get("peers"), "night": hour >= 22 or hour < 6,
			"hex": _hexy_hex(now)})
		# (cr1) The original's tensegrity, driven by this tick (drive.gd's map).
		creature_stage.drive(CreatureDrive.of(last, now))


func _step_screen(now: int) -> void:
	if screen != null and screen.get("model") != null:
		screen.call("refresh", now)
	print(render(last).replace("\n", " | "))
	_proof_cadence(now)


## (sf1) "hexy proof: step_cadence <spm> steps=<n>": when the cadence first
## appears or moves 5 steps a minute or more, at most once in 2 s. steps=n:
## the steps read in the last 60 s.
func _proof_cadence(now: int) -> void:
	if ring == null or ring.senses == null:
		return  # (as _proof_feed) no senses wired: no cadence to say
	var c: Variant = ring.senses.steps_reading().get("cadence")
	if c == null:
		_proof_spm = -1.0
		return
	var spm: float = float(c)
	if (_proof_spm < 0.0 or absf(spm - _proof_spm) >= 5.0) and (_proof_ms < 0 or now - _proof_ms >= 2000):
		_proof_spm = spm
		_proof_ms = now
		print("hexy proof: step_cadence %d steps=%d" % [int(roundf(spm)), ring.senses.step_instants_since(-1).size()])

## (sf2) "hexy proof: step_feed src=hw|acc hz=.. mag=.. amp=.. thr=.. steps=.. off=.. rep=.. sensor=.. perm=..":
## what the step detector saw on screen since the last line, at most once in
## FEED_PROOF_MS (frames run only on screen; a debug build only).
func _proof_feed() -> void:
	if ring == null or ring.senses == null or not OS.is_debug_build():
		return
	var now: int = ring.clock_ms()
	if _feed_proof_ms >= 0 and now - _feed_proof_ms < FEED_PROOF_MS:
		return
	var first: bool = _feed_proof_ms < 0
	_feed_proof_ms = now
	var w: Dictionary = ring.senses.step_feed_window(now)
	if first:
		return
	# (sf5) src: hw (the phone's step sensor) or acc; perm: the sensor's grant
	var ss: Dictionary = ring.senses.step_sensor
	print("hexy proof: step_feed src=%s hz=%.0f mag=%s amp=%.2f thr=%.2f steps=%d off=%s rep=%s sensor=%s perm=%s" % [
		String(w.get("src", "acc")), float(w["hz"]), ("%.2f" % float(w["mag"])) if w["mag"] != null else "none", float(w["amp"]),
		float(w["thr"]), int(w["steps"]), str(_load(MOTION_SEAM_PATH).off_screen).to_lower(),
		str(driver.replaying()).to_lower(), str(bool(ss.get("present", false))).to_lower(), String(ss.get("permission", "unknown"))])
	feed_proofs += 1


func _match_completed(result: Dictionary) -> void:
	if model != null:
		model.match_result(result, ring.clock_ms())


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
	return CreatureDrive.lines(tick)


## (b205 A2 / A4) Hexy's six lines: the rhythm's hexagram now; the birth hexagram when there is
## no rhythm yet, and for BIRTH_SHOW_MS after the birth was kept (first contact's reward).
const BIRTH_SHOW_MS: int = 120000
func _hexy_hex(now: int) -> Variant:
	var rh: Variant = (last.get("rhythm") as Dictionary).get("hex") if last.get("rhythm") is Dictionary else null
	var bf: Variant = (last.get("birth") as Dictionary).get("figure") if last.get("birth") is Dictionary else null
	var kept: int = int(model.get_meta("birth_kept_ms", -BIRTH_SHOW_MS - 1)) if model != null else -BIRTH_SHOW_MS - 1
	if (bf is int or bf is float) and (rh == null or now - kept <= BIRTH_SHOW_MS):
		return int(bf)
	return rh
