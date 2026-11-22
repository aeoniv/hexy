extends RefCounted
## THE RING: one tick through the six techs, the tick the only clock.
##   sense    Senses.tick(now, telemetry)  the sixteen + their elections
##            Senses.sample(now)           clock + six add-on signals -> H
##   feel     Brain.step(sample)           Character.bus_tick: needs decay,
##                                         X = lines(), k, moving
##   judge    Q6.judge(H, X, k, moving)    d, geodesic, becoming, King Wen
##   speak    voice_status(mnn)       Mnn: no model -> NO_VOICE, no card
##   share    Mesh.share(judgement)        (b6w) the mesh starts by itself
##            (actions.gd _follow_mesh, no tap) and is pumped each tick with X
##   remember Journal.remember(...)        a tick mints nothing
##
## BUILD ORDER (wire before constructing -- tests/test_shell_wiring.gd):
##   1. HandIns.wire()                 every static hand-in
##   2. the config drawer              HexyConfig.instance(): reads
##                                     user://hexy.cfg and hands itself in
##                                     (HandIns.wire_config) to Pacing, Qwen,
##                                     Senses, Wmn -- before they are built
##   3. Senses                         reads senses.period_ms from the drawer
##   4. HexyStore -> its Character     (character_script handed in in 1.)
##   5. Brain(character), Q6
##   6. Mnn -> voice_status
##   7. Mesh (the facade, not started), ActionReceipts -> Journal(receipts)
##   8. HourlyHistory                  scoped by receipts, shared by Actions/Time
##   9. Actions(self)                  (s7) the seam act(id, args) and the
##                                     live add-ons; it reads the
##                                     techs above and starts nothing; the
##                                     first tick starts the mesh once its
##                                     permissions are on record (b6w)
##  10. AddonHost, Packs, TickTime      time receives the shared history
##
## OWNERSHIP. The ring is a RefCounted that builds Nodes (HexyConfig, Senses,
## HexyStore, Mnn). Nodes are not reference counted, so the ring frees what it
## built in close(), and close() also runs when the ring itself is released
## (NOTIFICATION_PREDELETE). A drawer that already existed (someone else's
## instance) is used and left alone.
##
## DESKTOP ZEROS. Input.get_accelerometer/gravity/gyroscope/magnetometer read
## zero on a platform without the sensor. The ring hands the sixteen
## gate_telemetry(telemetry_from_input(), has_motion_sensors): with no motion
## sensor (anything but Android/iOS) the accel, gravity, gyro, magnet and
## heading_deg keys are dropped, so an absent sensor stays absent rather than
## reading "perfectly still". H never reads telemetry at all: it is built only
## from Senses.put_signal readings with a named source. The learning sources
## (motion/magnetic/tilt_source) and SensorOracle are not built by the ring.

## (s7 actions) Each tick, before the sample, the actions poll the live
## add-ons and Senses.feed_addons(actions.readings(now)) fills or empties the
## six slots (a reading with its named source, or absent with its reason);
## the tick carries human_why (per line) and frame {place, time, body} (the
## gauge). ring.act(id, args) is the seam a person's actions go through.

## (B3) MOTION AND COMPASS INTO THE BRAIN, EVERY TICK (D32), as the original
## wires them at start (its scripts/glass/app.gd lines 455 to 475): after the
## sample, actions.halteres(now) is every motion frame since the last beat,
## each with its compass bearing, handed to Brain.step as sample.halteres; the
## brain lives each over its own interval. The tick carries the bearing
## (compass: the needle) and the brain's heading (heading: the bump), degrees
## clockwise from north, the heading only while a bearing reaches the brain --
## with no compass it reads absent (heading_why), never a made-up north. The
## tick also carries permissions (each sense's state), allow_all (01's card)
## and place (a place never visited or not; no coordinates). The Senses node
## joins the scene tree so it hears the app's focus (the Allow all round is a
## blink: Senses.open_dialog_round).

## (b6w) THE RING OF HEXYS: the tick carries nodes (mesh.nodes(): the Hexys
## linked now, mine among them; mine alone while the mesh is not running, so
## my own node is always there and no node is drawn for a Hexy that is not
## linked) and links (mesh.links(): only a link both ends sign), and mesh
## (actions.mesh_view(): on, waiting or absent with why).

## (s6 screen) The tick also carries what the screen draws and the ring
## already holds: human_signals + human_theta (the six add-on readings vs θ,
## for 02's tiles and the human dial's hold), voice_tier (Mnn.tier) and
## receipts_count (the journal's receipts, for 01's phase caption). Read only;
## nothing new is computed.

## CONTRACT GAPS (s5 ring) -- the facades against sdlc/hexy/design/
## contracts.json and sequences.mmd (Loop). Recorded, not built; also in
## tests/parity/parity.json notes["scripts/integration/ring.gd"].
##   where                 record says                      facade does / missing
##   Brain.step            out {heading, needs[6], moving[6]} no heading; moving is
##                                                          one int mask, not [6]
##   Brain.tick/lines/     Character methods as Brain API    not on the facade (read
##     changing_line                                        through Brain.step);
##                                                          Brain.feed CLOSED (s7)
##   Q6.becoming           contracts: (X, moving mask);      mask (contracts); the
##                         sequences.mmd: becoming(X, k)     two records disagree
##   Q6.complement/inverse/ contract methods                 not on the facade
##     nuclear/name/number                                  (name/number via KingWen)
##   Journal.path          vertex list on Q6                 not built
##   Journal.sign          receipt                           CLOSED (s7): commits a
##                                                          SENSED act only (stable
##                                                          completion_id, parents,
##                                                          dedupe); remember()
##                                                          still mints nothing
##   Loop Journal->Brain   character.feed(k, strength)       CLOSED (s7): commit, then
##                                                          Brain.feed once, then
##                                                          mark_applied (actions.gd)
##   Skill.record/match    Memory corner (NEW)               CLOSED (s7): brain
##                                                          skills.gd over
##                                                          FlySkillMemory; Learn /
##                                                          Teach in practice.gd
##   Cards.word            the per-tick card entry (NEW)     not built: no card raised
##   Mesh.peers/send       NEW                               CLOSED (s7, b6w): mesh.gd
##                                                          over Wmn and Nearby, started
##                                                          with the app, no tap;
##                                                          bearing null (no ecoloc)
##   add-on -> line i      "human line i: add-on i signal"   CLOSED (s7): the map is
##                                                          interface.json
##                                                          synthesis.user.lines;
##                                                          Senses.feed_addons each
##                                                          tick (actions.gd header:
##                                                          sight and place have no
##                                                          source, so H stays absent)

const DriveScript = preload("res://scripts/creature/drive.gd")
const Senses = preload("res://scripts/logic/senses/senses.gd")
const Brain = preload("res://scripts/logic/brain/brain.gd")
const Q6 = preload("res://scripts/logic/q6/q6.gd")
const MeshLogic = preload("res://scripts/logic/mesh/mesh.gd")
const Journal = preload("res://scripts/logic/journal/journal.gd")
const HandIns = preload("res://scripts/integration/hand_ins.gd")
const ConfigScript = preload("res://scripts/integration/config.gd")
const StoreScript = preload("res://scripts/logic/journal/store.gd")
const MnnScript = preload("res://scripts/logic/voice/mnn.gd")
const ReceiptsScript = preload("res://scripts/logic/journal/receipts.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")
const QwenScript = preload("res://scripts/logic/voice/qwen.gd")
# (wire-b)
## (W-b) Built after the actions, closed with the ring: the add-ons on a bus
## of their own (addon_host.gd, tick key addons), the model downloads (packs.gd:
## download, only by the act), the hour, the day, tomorrow, the cast and the
## birth on this ring's clock (tick_time.gd: hour, periods, forecast,
## forecast_score, cast, birth, dial_figures); actions.gd adds sound_skill.
const AddonHostScript = preload("res://scripts/integration/addon_host.gd")
const PacksScript = preload("res://scripts/integration/packs.gd")
const TickTimeScript = preload("res://scripts/integration/tick_time.gd")
const MatchWishScript = preload("res://scripts/logic/mesh/match_wish.gd")
const HabitsScript = preload("res://scripts/logic/journal/habits.gd")
const GrowthGatesScript = preload("res://scripts/logic/q6/growth_gates.gd")
const RhythmLinesScript = preload("res://scripts/logic/rhythm/rhythm_lines.gd")
const RhythmNudgeScript = preload("res://scripts/logic/rhythm/rhythm_nudge.gd")
## (rhythm) The six lines of the person's real rhythm (rhythm_lines.gd): fed
## every tick, the hour's levels feed the hourly history (replacing the brain's
## cell levels there), the DTW nudge and the growth by rhythm.
var rhythm = RhythmLinesScript.new()
var _rhythm_steady: Dictionary = {}
var _rhythm_nudge: Dictionary = {}
var _rhythm_phase_logged: int = -1
## (rhythm) A dip forecast from the person's own history (RhythmNudge.nudge).
signal rhythm_dip(nudge: Dictionary)
## (ws) The acts together: one holder (scripts/integration/together.gd), built
## with the mesh's parts, ticked once per tick into the key `together`.
const TogetherScript = preload("res://scripts/integration/together.gd")
var together = null
var addon_host = null
var pack_fetch = null
var tick_time = null
var match_wish = null
var history = null
# (wire-b end)

## Telemetry keys only a motion/magnetic sensor can fill.
const MOTION_KEYS: PackedStringArray = ["accel", "gravity", "gyro", "magnet", "heading_deg"]

## (B1) THE ONE CLOCK (scripts/logic/senses/clock.gd), base engine_ticks. The
## ring is handed one (a test's fake) or takes the clock in use, and installs
## it with Clock.use BEFORE it builds anything, so every part it builds reads
## time from this clock and no other. tick(now) is stamped on it: the app
## ticks with ring.now_ms().
var clock: Clock = null

## The techs and the parts the ring built. Set in _init, AFTER the wiring: a
## field initializer runs before _init.
var config: Object = null
var senses = null
var store = null
var brain = null
var q6 = null
var mnn = null
## (ch1) Qwen, the language layer, bound to the store and mnn as app.gd binds it.
var qwen = null
var mesh = null
var receipts = null
var journal = null
var actions = null
## (s7) The last tick returned, for what leaving saves.
var last_tick: Dictionary = {}

## Whether this platform has motion sensors to read at all.
var has_motion_sensors: bool = OS.has_feature("android") or OS.has_feature("ios")

var _owns_config: bool = false
var _closed: bool = false
## (lg1) The ring clock at the last beat whose habits reached Pacing, -1 none.
var _habit_ms: int = -1


func _init(receipts_path: String = ReceiptsScript.DEFAULT_PATH, p_clock: Clock = null) -> void:
	clock = p_clock if p_clock != null else Clock.the()
	Clock.use(clock)
	HandIns.wire()
	var had: Object = ConfigScript.peek()
	if had != null:
		config = had
	else:
		config = ConfigScript.instance()
		_owns_config = true
	senses = Senses.new()
	store = StoreScript.new()
	brain = Brain.new(store.get_character())
	q6 = Q6.new()
	mnn = MnnScript.new()
	mesh = MeshLogic.new()
	receipts = ReceiptsScript.new(receipts_path)
	receipts.load_records()
	journal = Journal.new(receipts)
	history = TickTimeScript.HourlyHistory.new(receipts_path + ".lines_history.json")
	actions = ActionsScript.new(self)
	ActionsScript._adopt(senses)
	# (wire-b)
	addon_host = AddonHostScript.new()
	# (h2h) ONE LOCK for camera and mic: the add-on host's broker owns it; the original lanes
	# (net_shell) ask this same object, handed to the mesh before it starts them.
	mesh.lock = addon_host.broker
	# (h2h) the engine switch, read once at boot (user://engine.cfg; defaults native)
	(load("res://scripts/integration/engine_switch.gd") as GDScript).the()
	pack_fetch = PacksScript.new()
	tick_time = TickTimeScript.new(clock, history, receipts_path + ".birth.json")
	actions.ensure_match()
	# (wire-b end)
	# (ch1) The voice: Qwen made and bound as app.gd does (qwen.bind(store,
	# mnn)); the actions hear the raw reply first, so they connect before it.
	qwen = QwenScript.new()
	actions.voice_wire(qwen, mnn)
	qwen.bind(store, mnn)
	together = TogetherScript.new(mesh, receipts_path + ".allies.json", actions)
	# (h2h fix) while a native song moves, the mesh's other talkers (geo, the original lanes) wait.
	if mesh != null and mesh.get("hush") != null:
		# A weak hold: together holds the mesh, so a strong capture here is a cycle that leaks both at exit.
		var tg_ref: WeakRef = weakref(together)
		mesh.hush = func() -> bool:
			var tg: Object = tg_ref.get_ref()
			return tg != null and tg.has_method("song_moving") and bool(tg.song_moving())


## THE SEAM (s7): one action a person took. See scripts/integration/actions.gd.
func act(id: String, args: Dictionary = {}) -> Dictionary:
	if _closed or actions == null:
		return {"ok": false, "reason": "the ring is closed"}
	return actions.act(id, args)

signal match_completed(result: Dictionary)


## (gd3) A short buzz through the one haptic door the acts together use
## (together.gd buzz: HexyActs' haptic door, Input.vibrate_handheld). -> performed.
func buzz(ms: int) -> bool:
	if _closed or together == null:
		return false
	return bool(together.buzz.call(ms))

func card_offered(id: String = "") -> void:
	if not _closed and actions != null:
		actions.card_offered(id)

func card_answered(id: String = "") -> void:
	if not _closed and actions != null:
		actions.card_answered(id)


## Now on the ring's clock, ms on its base (engine_ticks).
func clock_ms() -> int:
	return clock.ticks_ms()


## (b179) the A22 stall: each tick's sections over PROF_US are said (logcat: hexy ring cost).
const PROF_US: int = 150_000
var _prof_t: int = 0
var _prof_t0: int = 0
var _prof_s: String = ""


func _lap(nm: String) -> void:
	var t: int = Clock.now_us()
	if t - _prof_t > 20_000:
		_prof_s += " %s=%d" % [nm, (t - _prof_t) / 1000]
	_prof_t = t


## (b187, A22 at 13.6 fps: one ring tick ~150 ms in one frame) the tick in three parts, each
## its own frame in the app (hexy_view's spread): tick_a (the senses, the brain, the reading),
## tick_mesh (the mesh pump), tick_b (rhythm, wire, together, the rest). tick() runs all three.
var _pend: Dictionary = {}


func tick(now_ms: int) -> Dictionary:
	var a: Dictionary = tick_a(now_ms)
	if _pend.is_empty():
		return a
	tick_mesh()
	return tick_b()


func tick_mesh() -> void:
	if _pend.is_empty():
		return
	var t: int = Clock.now_us()
	(_pend.sensed as Array).append_array(actions.after_step(_pend.state, int(_pend.now_ms)))
	_pend["mesh_us"] = Clock.now_us() - t


func tick_a(now_ms: int) -> Dictionary:
	_pend = {}
	_prof_t = Clock.now_us()
	_prof_t0 = _prof_t
	_prof_s = ""
	if _closed:
		return {"time_ms": now_ms, "closed": true, "X": null, "H": null, "d": null}
	var telemetry: Dictionary = gate_telemetry(senses.telemetry_from_input(), has_motion_sensors)
	# (lb1) Live's body sense, while it is on: posture (human 7) and a face (human 5).
	telemetry.merge(actions.body_telemetry(), true)
	var ran: bool = bool(senses.tick(now_ms, telemetry))
	_lap("senses_tick")
	actions.before_sample(now_ms)
	senses.feed_addons(actions.readings(now_ms), now_ms)
	var sample: Dictionary = senses.sample(now_ms)
	_lap("sample")
	sample["halteres"] = actions.halteres(now_ms)
	sample["compass_present"] = actions.compass(now_ms).has("value")
	var sensed: Array = actions.after_sample(sample, now_ms)
	_lap("after_sample")
	brain.character.readout().last_feed_times = journal.last_feed_times()
	var state: Dictionary = brain.step(sample)
	_lap("brain_step")
	# (lg1) THE HABITS EDGE (B9): the body's lean, the cells' levels one
	# conductance step of this beat's dt ahead blended with the mushroom
	# body's habits, reaches Pacing before it chooses the moving line. A line
	# with no cells leans nowhere (0), never NAN into the cube.
	if brain.character != null and q6 != null:
		var dt: float = clampf(float(now_ms - _habit_ms) / 1000.0, 0.0, 1.0) if _habit_ms >= 0 else 0.0
		_habit_ms = now_ms
		var lean: PackedFloat64Array = brain.character.to_q6_bias(true, dt)
		for i in range(lean.size()):
			if not is_finite(lean[i]):
				lean[i] = 0.0
		q6.pacing.habit_bias = lean
	var judgement: Dictionary = q6.judge(sample.human, state.X, state.k, state.moving)
	_lap("judge")
	var spoken: Dictionary = voice_status(mnn)
	brain.character.readout().last_feed_times = journal.last_feed_times()
	var ask: Dictionary = brain.ask(actions.line_senses(sample, now_ms), sample.frame)
	_lap("ask")
	state["lowest_line"] = ask.line
	var sharing: Dictionary = mesh.share(judgement)
	var receipt: Dictionary = journal.remember(sample, judgement, spoken, sharing)
	_lap("remember")
	var skill_rows: Array = actions.skill_rows()
	var machine: Dictionary = senses.machine_reading(now_ms)
	_lap("machine")
	last_tick = {
		"time_ms": now_ms,
		"X": judgement.X, "H": judgement.H, "d": judgement.d,
		"k": judgement.k, "moving": judgement.moving, "becoming": judgement.becoming,
		"geodesic": judgement.geodesic,
		"name_X": judgement.name_X, "number_X": judgement.number_X,
		"name_H": judgement.name_H, "number_H": judgement.number_H,
		"needs": state.needs, "levels": state.levels, "open": state.open, "figure": state.X, "lowest_line": state.lowest_line, "ask": ask, "line_tiles": state.line_tiles,
		"last_feeds": journal.feeds_since(Clock.wall_now_ms() - 86_400_000), "me_today": journal.today_figure(Clock.wall_now_ms()), "feeds_why": journal.history_error(), "fed": state.fed, "tier": state.tier,
		"human_lines": sample.lines,
		"human_signals": sample.signals, "human_theta": Senses.LINE_THETA,
		"human_why": sample.why, "frame": sample.frame,
		"grants": actions.grants(), "sensed": sensed, "steps": senses.steps_reading(),
		# (bg1) whether the cast would cast now: the live senses' motion rows of
		# the last second (the same rows and window tick_time.cast_tapped reads).
		"cast_noise": is_instance_valid(actions.live) and not tick_time.noise_of(actions.live.rows_between(now_ms - tick_time.NOISE_MS, now_ms)).is_empty(),
		# (rk1) the phone's light and battery; "sleep" has no real reading: left out.
		"lux": machine.lux, "battery_pct": machine.battery_pct, "charging": machine.charging,
		"permissions": actions.permissions(), "allow_all": actions.allow_all_card(),
		"place": actions.place_state(now_ms), "mic_open": actions.live != null and bool(actions.live.mic_open()),
		"learn": actions.practice.learn_state(now_ms), "teach": actions.practice.teach_state(now_ms),
		# (lb1) Live's body reading: the switch, posture and mood, the near Hexy's.
		"body": actions.body_view(now_ms),
		# (t9) Teach: the practice log's dots, and the recorded movement beside the person's own while practising.
		"teach_dots": actions.teach_dots(), "teach_view": actions.teach_view(now_ms),
		# (gd2) the live senses' last row in units (a sense card's value)
		"sense_now": actions.sense_now(now_ms),
		# (gd3) the bound skills Hexy recognised (the watcher): the screen asks or fires each once
		"skill_seen": actions.skill_seen(),
		# (gd6) the together coin's and the daily coach's words, [{n, text}] each
		"together_notes": actions.together_notes(), "coach_notes": actions.coach_notes(),
		"skills": skill_rows, "records": skill_rows.duplicate(true),
		"packs": actions.packs(),
		"peers": mesh.peers(), "events": mesh.events() if mesh.started else [],
		"mesh": actions.mesh_view(),
		"nodes": _nodes(judgement.X), "links": mesh.links(),
		"sixteen_ran": ran,
		# "line" is the VOICE's line (voice_status: NO_VOICE while no model is on
		# the device); the lowest line's ask, which the screen reads, is "ask".
		"line": spoken.line, "card": spoken.card, "voice_available": spoken.available,
		"voice_why": spoken.get("why"), "voice_tier": String(mnn.tier()) if mnn != null else null,
		"mesh_available": sharing.available,
		"receipt": receipt, "receipts_count": receipts.records.size(),
	}
	_heading(last_tick, state, now_ms)
	_lap("last_tick_dict")
	# (cr1) The creature's drive (scripts/creature/drive.gd): the gated gravity
	# (absent with no motion sensor) and the giant fibre's curl (absent with no
	# fly brain), as the original's creature read its accel and fly state.
	last_tick["gravity"] = telemetry.get("gravity")
	var fly: Dictionary = brain.character.get_fly_state() if brain.character != null else {}
	last_tick["curl"] = float(fly["curl"]) if fly.get("curl") is float else null
	# (b180, owner: the brain drives Hexy) the fly brain's own outputs for the lóng's head:
	# the central complex's bump (8 sectors) and coherence, the giant fibre's startle, looming
	last_tick["fly_drive"] = {"cx": fly.get("cx_activity"), "coherence": fly.get("coherence"),
		"startle": fly.get("startle"), "is_startled": fly.get("is_startled"), "curl": fly.get("curl"),
		"looming": fly.get("looming"), "heading": fly.get("heading_rad")}
	_pend = {"now_ms": now_ms, "state": state, "sensed": sensed, "machine": machine, "X": judgement.X, "a_us": Clock.now_us() - _prof_t0}
	return last_tick


func tick_b() -> Dictionary:
	if _pend.is_empty():
		return last_tick
	var now_ms: int = int(_pend.now_ms)
	var state: Dictionary = _pend.state
	var machine: Dictionary = _pend.machine
	var judgement: Dictionary = {"X": _pend.X}
	if int(_pend.get("mesh_us", 0)) > 20_000:
		_prof_s += " after_step=%d" % (int(_pend.mesh_us) / 1000)
	var spent: int = int(_pend.a_us) + int(_pend.get("mesh_us", 0))
	_pend = {}
	_prof_t = Clock.now_us()
	_prof_t0 = _prof_t - spent  # the cost line sums the three parts, not the frames between
	# Record the hour before constructing the wallet's history count.
	_rhythm_feed(now_ms, machine)
	_lap("rhythm_feed")
	last_tick.merge(tick_time.tick(rhythm.levels(), judgement.X), true)
	_lap("rhythm")
	_rhythm_after()
	_lap("rhythm_after")
	last_tick["match"] = actions.match_view(now_ms)
	_lap("match_view")
	last_tick["habits"] = actions.habits_view()
	# (wire-a)
	actions.wire_tick(last_tick, state, now_ms)
	_lap("wire")
	# (hx1) The linked Hexys' received histories: count and latest figure each.
	last_tick["peer_histories"] = actions.peer_histories_view()
	last_tick["together"] = together.tick(now_ms)
	_lap("together")
	# (one tap per feature) after a native shot, the original cam_haul swaps the takes (net_shell).
	if mesh != null and mesh.get("net_shell") != null and together.has_method("shot_moment"):
		mesh.net_shell.haul_moment(together.shot_moment())
	# (gd6) the moment's photos and clips into the gallery (MediaStore), once each.
	if together.has_method("shot_export_tick"):
		together.shot_export_tick()
	_brain_goal(last_tick)
	last_tick["together_seams"] = together.seams()
	# (mc1) The meeting and the chat together with a Hexy near (actions.gd).
	last_tick["together_chat"] = actions.together_chat_tick(last_tick, now_ms)
	last_tick["corners"] = actions.corners.duplicate()
	var growth_evidence: Dictionary = actions.growth_evidence(last_tick)
	last_tick["reply_rate"] = growth_evidence.get("reply_rate")
	last_tick["tendency_days"] = growth_evidence.get("tendency_days")
	last_tick["surprise_falling_weeks"] = growth_evidence.get("surprise_falling_weeks")
	last_tick["growth"] = GrowthGatesScript.with_rhythm(growth_evidence, int(_rhythm_steady.get("phase", 0)), int(_rhythm_steady.get("steady_days", 0)))
	# (wire-a end)
	# (wire-b)
	last_tick["addons"] = addon_host.entries(last_tick["permissions"])
	last_tick["download"] = pack_fetch.view()
	last_tick["sound_skill"] = actions.sound_skill_view()
	# (wire-b end)
	# (ch1) The chat: the model's state, answering, Hexy's lines (actions.gd).
	last_tick["chat"] = actions.voice_tick(now_ms)
	_lap("rest")
	if Clock.now_us() - _prof_t0 > PROF_US:
		print("hexy ring cost: %d ms |%s" % [(Clock.now_us() - _prof_t0) / 1000, _prof_s])
	return last_tick


## (rhythm) One tick's real readings into the six lines; a closed hour logs
## its proof and reads the history again (nudge, steadiness).
func _rhythm_feed(now_ms: int, machine: Dictionary) -> void:
	var cad: Variant = (last_tick.get("steps", {}) as Dictionary).get("cadence") if last_tick.get("steps") is Dictionary else null
	var pl: Variant = last_tick.get("place")
	var pe: Variant = mesh.peers() if mesh != null else null
	var sleep_sense: Object = senses.human[0] if senses != null and not senses.human.is_empty() else null
	var r: Dictionary = {
		"moving": cad != null if last_tick.get("steps") is Dictionary else null,
		"lux": machine.get("lux"),
		"sound": (last_tick.get("sense_now", {}) as Dictionary).get("sound") if last_tick.get("sense_now") is Dictionary else null,
		"away": bool((pl as Dictionary).get("new")) if pl is Dictionary else null,
		"people": (pe as Array).size() if pe is Array else null,
		"sleep": sleep_sense.score() if sleep_sense != null and sleep_sense.present() else null,
	}
	var closed: Dictionary = rhythm.feed(clock.local_day_index(), clock.local_seconds_of_day() / 3600, r)
	if not closed.is_empty():
		var l: String = RhythmLinesScript.proof(closed)
		var miss: PackedStringArray = rhythm.missing()
		print("hexy proof: %s missing=%s" % [l, ",".join(miss) if not miss.is_empty() else "none"])
		_rhythm_steady = {}
		_rhythm_nudge = {"pending": true}


func _rhythm_after() -> void:
	var mine: Array = tick_time.history.mine() if tick_time != null and tick_time.history != null else []
	if _rhythm_steady.is_empty():
		_rhythm_steady = RhythmNudgeScript.steadiness(mine)
		var p: int = int(_rhythm_steady.phase)
		if p != _rhythm_phase_logged:
			print("hexy proof: rhythm_phase %d steady_days=%d broke=%s" % [p, int(_rhythm_steady.steady_days), str(_rhythm_steady.broke)])
			_rhythm_phase_logged = p
	if bool(_rhythm_nudge.get("pending", false)):
		_rhythm_nudge = RhythmNudgeScript.nudge(mine)
		if not _rhythm_nudge.is_empty():
			_rhythm_nudge["at_ms"] = Clock.now_ms()  # (b175) the Moon's dip ring brightens from here
		if not _rhythm_nudge.is_empty():
			print("hexy proof: rhythm_nudge dip=%s line=%d rise=%.2f end=%d" % [str(_rhythm_nudge.dip), int(_rhythm_nudge.line) + 1, float(_rhythm_nudge.rise), int(_rhythm_nudge.end)])
			if bool(_rhythm_nudge.dip):
				rhythm_dip.emit(_rhythm_nudge.duplicate())
				if String(_rhythm_nudge.text) != "" and actions != null:
					actions._coach_note(String(_rhythm_nudge.text))
	var rd: Dictionary = RhythmLinesScript.reading_of(rhythm.levels())
	rd["missing"] = rhythm.missing()
	rd["closed"] = rhythm.has_closed()
	rd["nudge"] = _rhythm_nudge.duplicate() if not _rhythm_nudge.has("pending") else {}
	rd["steady"] = _rhythm_steady.duplicate()
	last_tick["rhythm"] = rd


## The ring's nodes: the mesh's while it runs, else my own node alone.
func _nodes(x: Variant) -> Array:
	var rows: Array = mesh.nodes()
	if not rows.is_empty():
		return rows
	return [{"id": String(mesh.my_id()), "me": true, "name": "", "figure": int(x) if x is int else -1,
		"wedge": -1, "skills": [], "hops": 0, "direct": false, "via": "", "band": "here"}]


## The needle and the bump: the compass bearing now, and the brain's heading
## while that bearing reaches it (degrees clockwise from north); else each
## reads absent with why.
func _heading(out: Dictionary, state: Dictionary, now_ms: int) -> void:
	var c: Dictionary = actions.compass(now_ms)
	out["compass"] = float(c["value"]) if c.has("value") else null
	var hr: Variant = state.get("heading_rad")
	if c.has("value") and hr != null:
		out["heading"] = fposmod(rad_to_deg(float(hr)), 360.0)
		out["heading_why"] = null
	else:
		out["heading"] = null
		out["heading_why"] = String(c.get("absent", "no brain"))


## The telemetry the sixteen may read on this platform: with no motion sensor
## the keys only such a sensor fills are dropped (see DESKTOP ZEROS above).
static func gate_telemetry(telemetry: Dictionary, motion_sensors: bool) -> Dictionary:
	if motion_sensors:
		return telemetry
	var out: Dictionary = telemetry.duplicate()
	for key in MOTION_KEYS:
		out.erase(key)
	return out


## Free every Node the ring built. Idempotent; also run on release.
func close() -> void:
	if _closed:
		return
	_closed = true
	if brain != null:
		brain.character = null
	if together != null:
		together.close()
	if actions != null:
		actions.close()
	if mesh != null:
		mesh.stop()
	# (wire-b)
	if addon_host != null:
		addon_host.close()
	if pack_fetch != null:
		pack_fetch.close()
	# (wire-b end)
	_free_built([senses, store, qwen, mnn], config if _owns_config else null)
	config = null


## The freeing itself, static: on NOTIFICATION_PREDELETE a RefCounted's own
## methods can no longer be called through self, so release goes through here.
static func _free_built(nodes: Array, owned_config: Variant) -> void:
	for n in nodes:
		if is_instance_valid(n):
			# (B3) The Senses node is in the tree (it hears the app's focus):
			# its parent may be busy (the app quitting), so it goes deferred.
			if (n as Node).get_parent() != null:
				(n as Node).queue_free()
			else:
				(n as Node).free()
	if is_instance_valid(owned_config):
		ConfigScript.forget()
		(owned_config as Node).free()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and not _closed:
		_closed = true
		if together != null:
			together.close()
		if actions != null:
			actions.close()
		if mesh != null:
			mesh.stop()
		# (wire-b)
		if addon_host != null:
			addon_host.close()
		if pack_fetch != null:
			pack_fetch.close()
		# (wire-b end)
		_free_built([senses, store, qwen, mnn], config if _owns_config else null)


## The runtime's availability is the only voice gate at a tick.
static func voice_status(runtime: Object) -> Dictionary:
	if runtime == null or not is_instance_valid(runtime):
		return {"available": false, "card": null, "line": Mnn.NO_VOICE, "why": "no runtime"}
	if not runtime.available():
		return {"available": false, "card": null, "line": Mnn.NO_VOICE, "why": runtime.why_unavailable()}
	return {"available": true, "card": null, "line": null, "why": "Cards.word not built"}


## (gd6 connect, owner 2026-11-17) THE BRAIN'S GOAL: the linked friend's REAL direction
## (scripts/integration/goal_bearing.gd: GPS when both phones hold a fix far enough apart, else
## the meeting chirp's ears) is fed to the fly brain's central complex as its steering goal
## (fly_central_complex.gd set_target_heading, allocentric degrees from north). No measurable
## direction: the goal is cleared and nothing pretends. The tick carries what was set and the
## brain's own steering output: tick.goal {id, deg, src, m, steer, err_deg}.
const GoalBearingScript = preload("res://scripts/integration/goal_bearing.gd")
var _goal_said: String = ""
## (game: explore) the walk Hexy guides you on, {id, deg, src, m}; {} none. A friend's measured
## bearing goes first; with none, the explore goal is the ring's goal (the radar's heading ring).
var explore_goal: Dictionary = {}


func _brain_goal(tick: Dictionary) -> void:
	var g: Dictionary = GoalBearingScript.goal(tick)
	if g.get("deg") == null and not explore_goal.is_empty():
		g = explore_goal.duplicate()
	g["steer"] = null
	g["err_deg"] = null
	tick["goal"] = g
	var cc: Variant = brain.character.central_complex if brain != null and brain.get("character") != null else null
	if cc == null or not cc.has_method("set_target_heading"):
		return
	if g.get("deg") == null:
		if bool(cc.get("has_target")):
			cc.clear_target()
		if _goal_said != "none":
			_goal_said = "none"
			print("hexy proof: brain_goal none src=none")
		return
	cc.set_target_heading(deg_to_rad(float(g["deg"])))
	g["steer"] = float((cc.compute_steering_vector() as Vector2).y)
	g["err_deg"] = rad_to_deg(float(cc.steering_error()))
	var said: String = "%d %s %s" % [int(roundf(float(g["deg"]))), String(g["src"]), String(g["id"]).left(8)]
	if said != _goal_said:
		_goal_said = said
		print("hexy proof: brain_goal %d src=%s to=%s" % [int(roundf(float(g["deg"]))), String(g["src"]), String(g["id"]).left(8)])
