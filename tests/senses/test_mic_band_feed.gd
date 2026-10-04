extends SceneTree

## N9 — THE MIC IS WIRED FOR REAL, and says so honestly when it is not.
##
## The feed drives the app's existing native band-energy path
## (`audio_capture_start` + the `audio_observation` signal). This test stands a
## script plugin in for the aar, so every branch — no plugin, no consent, no
## permission, a busy mic door, and a working capture — is exercised without a
## phone.
##
## (D34, B3) THE SESSION: the feed opens only for a holder that is a sound
## skill or a shared act, and the native capture starts only on the session it
## opened for that holder (IxMnn.mic_session_open); disarm closes it. The
## stand-in refuses a capture for any other session, as IxMnn's MicGate does.
##
## EVERY STAMP ON THE ONE CLOCK (B1, AC-P5h): the session's anchor is the one
## clock's pin of the plugin's elapsed_realtime clock, and each observation's
## `source_elapsed_ns` goes through Clock.to_base_ns -- a stamp it refuses
## (another clock's, the future, too old, none) is refused aloud and its bands
## are dropped.

const FeedScript := preload("res://scripts/logic/senses/learning/mic_band_feed.gd")
const MicSourceScript := preload("res://scripts/logic/senses/learning/sources/mic_source.gd")
const BrokerScript := preload("res://scripts/logic/mesh/broker.gd")
const AnchorScript := preload("res://scripts/logic/senses/watcher/session_anchor.gd")

const RATE := 32.0
const T := 64
const MS := 1_000_000
## This phone: up 42 h; the app started 3 min ago.
const UP_NS := 42 * 3_600_000 * MS
const ENGINE_MS := 180_000

var _failures := 0


class FakePlugin extends Node:
	signal audio_observation(raw: String)
	signal audio_state(name_of: String)

	var permission := true
	var started := ""
	var stopped := 0
	var refuse := false
	var refuse_session := false
	## The one native session open (IxMnn's MicGate), "" none; and the calls.
	var session := ""
	var log: Array = []
	## The plugin's own elapsed_realtime clock now, ns (the test moves it).
	var elapsed_ns := UP_NS
	var anchor_ns := -1

	func has_mic_permission() -> bool:
		return permission

	func mic_session_open(session_id: String, purpose: String) -> bool:
		if refuse_session or not purpose in ["sound_skill", "shared_act"]:
			return false
		session = session_id
		log.append("open %s %s" % [session_id, purpose])
		return true

	func mic_session_close(session_id: String) -> bool:
		if session_id != session:
			return false
		session = ""
		log.append("close %s" % session_id)
		return true

	## As IxMnn: only the open session may start the capture.
	func audio_capture_start(session_id: String, _mono: float, ns: int) -> bool:
		if refuse or session_id != session:
			return false
		started = session_id
		anchor_ns = ns
		log.append("start %s" % session_id)
		return true

	func audio_capture_stop() -> void:
		stopped += 1

	## One window, stamped `stamp_ns` on the plugin's clock (now when -1;
	## null sends no stamp at all).
	func emit(features: Array, stamp_ns: Variant = -1) -> void:
		var obs := {
			"session_id": started, "features": features, "missing": false,
			"feature_schema": "watcher/features/band_energy/1"}
		if stamp_ns != null:
			obs["source_elapsed_ns"] = elapsed_ns if int(stamp_ns) < 0 else int(stamp_ns)
		audio_observation.emit(JSON.stringify(obs))


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_reasons()
	_test_capture_and_bands()
	_test_stamps_on_the_one_clock()
	_test_anchor_pin()
	await _test_source_builds_a_part()
	quit(1 if _failures > 0 else 0)


func _test_reasons() -> void:
	var bare := FeedScript.new()
	_check(bare.why_unavailable() == "plugin_unavailable",
		"no plugin is `plugin_unavailable`, never a silent zero")
	_check(not bare.arm(), "arming without a plugin is refused")
	bare.free()

	var plugin := FakePlugin.new()
	root.add_child(plugin)

	var no_consent := FeedScript.new(plugin)
	no_consent.bind_deps(null, func(_key: String) -> bool: return false)
	_check(no_consent.why_unavailable() == "consent_missing",
		"voice consent off is `consent_missing`")
	no_consent.free()

	plugin.permission = false
	var no_permission := FeedScript.new(plugin)
	no_permission.bind_deps(null, func(_key: String) -> bool: return true)
	_check(no_permission.why_unavailable() == "permission_denied",
		"RECORD_AUDIO not granted is `permission_denied`")
	no_permission.free()
	plugin.permission = true

	# (D34, B3) Granted, consented, and no sound skill or shared act running:
	# the microphone stays closed, whatever else is open.
	var no_session := FeedScript.new(plugin)
	no_session.bind_deps(null, func(_key: String) -> bool: return true)
	_check(no_session.why_unavailable() == "closed_outside_session",
		"no sound skill and no shared act: `closed_outside_session`")
	_check(not no_session.arm() and plugin.started == "",
		"and arm() opens nothing")
	_check(not no_session.has_method("request_permission"),
		"the feed has no permission request of its own (the one requester is Allow all)")
	no_session.session = func() -> String: return "studio"
	_check(no_session.why_unavailable() == "closed_outside_session",
		"a holder that is neither a sound skill nor a shared act opens nothing")
	no_session.session = func() -> String: return "sound_skill"
	_check(no_session.why_unavailable() == "", "a sound skill holding the mic opens the gate")
	no_session.session = func() -> String: return "shared_act"
	_check(no_session.why_unavailable() == "", "so does a shared act")
	no_session.free()

	var broker := BrokerScript.new()
	root.add_child(broker)
	broker.take(BrokerScript.MIC, BrokerScript.HOLDER_EAR, "watcher")
	var busy := FeedScript.new(plugin)
	busy.bind_deps(broker, func(_key: String) -> bool: return true)
	busy.session = func() -> String: return "sound_skill"
	_check(busy.why_unavailable() == "plugin_busy",
		"another holder on the mic door is `plugin_busy`, not a steal")
	_check(not busy.arm(), "and the busy door refuses to arm")
	busy.free()
	broker.release(BrokerScript.MIC, BrokerScript.HOLDER_EAR)
	root.remove_child(broker)
	broker.free()

	root.remove_child(plugin)
	plugin.free()


func _test_capture_and_bands() -> void:
	var plugin := FakePlugin.new()
	root.add_child(plugin)
	var feed := FeedScript.new(plugin)
	root.add_child(feed)
	feed.bind_deps(null, func(_key: String) -> bool: return true)
	feed.session = func() -> String: return "sound_skill"  # (D34) a sound skill holds the mic
	feed.set_anchor_for_test(UP_NS, Clock.fake(ENGINE_MS))

	_check(feed.why_unavailable() == "", "every gate open: the mic really is available")
	_check(feed.arm(), "arm() starts the native capture")
	_check(plugin.started != "", "the plugin was asked for a real capture session")
	# (D34, B3) The plugin listens only for a session a sound skill or a shared
	# act opened: the feed opens it, with its holder, before the capture.
	_check(plugin.log.size() >= 2 and plugin.log[0] == "open %s sound_skill" % plugin.started
		and plugin.log[1] == "start %s" % plugin.started,
		"the native session is opened for the sound skill, then the capture starts on it (%s)" % str(plugin.log))
	_check(feed.bands().is_empty(), "no observation yet means NO bands, never zeros")

	plugin.emit([0.8, 0.6, 0.3, 0.2])
	_check(feed.bands() == [0.8, 0.6, 0.3, 0.2], "one observation becomes the live band vector")
	_check(feed.observations() == 1, "and is counted")

	plugin.emit([0.1, 0.2])
	_check(feed.bands() == [0.8, 0.6, 0.3, 0.2] and feed.observations() == 1,
		"a wrong-width observation is dropped, not padded")

	var sid: String = plugin.started
	feed.disarm()
	_check(plugin.stopped == 1 and feed.bands().is_empty(),
		"disarm stops the capture and forgets the last vector")
	_check(plugin.log[-1] == "close %s" % sid and plugin.session == "",
		"and closes the native session (%s)" % str(plugin.log))

	plugin.refuse = true
	_check(not feed.arm() and feed.last_error() == "capture_refused",
		"a refused capture is reported, not pretended")
	_check(plugin.session == "", "and its native session is closed again")
	plugin.refuse = false
	plugin.refuse_session = true
	_check(not feed.arm() and feed.last_error() == "session_refused" and plugin.started == sid,
		"a native session the plugin refuses starts no capture")
	plugin.refuse_session = false

	root.remove_child(feed)
	feed.free()
	root.remove_child(plugin)
	plugin.free()


## The whole point of the wiring: with the feed armed, the mic source produces
## an `ok` part on the one 32 Hz / T=64 grid.
func _test_source_builds_a_part() -> void:
	var plugin := FakePlugin.new()
	root.add_child(plugin)
	var feed := FeedScript.new(plugin)
	root.add_child(feed)
	feed.bind_deps(null, func(_key: String) -> bool: return true)
	feed.session = func() -> String: return "sound_skill"  # (D34) a sound skill holds the mic
	var clock := Clock.fake(ENGINE_MS)
	feed.set_anchor_for_test(UP_NS, clock)

	var source = MicSourceScript.new()
	source.bind({"consent": func(_key: String) -> bool: return true})
	source.set_feed(feed)
	_check(String(source.availability()["reason"]) == "ok",
		"the mic chip is available once the feed can open")

	source.arm()
	_check(feed.is_armed(), "selecting the chip arms the feed (not pressing START)")

	source.start(0.0)
	var t := 0.0
	while t <= 3.0:
		plugin.emit([0.5 + 0.4 * sin(t * 6.0), 0.4, 0.3, 0.2])
		source.poll(t)
		t += 1.0 / 50.0
		clock.advance_ms(20)
		plugin.elapsed_ns += 20 * MS
	_check(feed.refused_count() == 0, "three seconds of true stamps: none refused")
	var part: Dictionary = source.part(RATE, T)
	_check(String(part.get("status", "")) == "ok",
		"the part is ok on the 32 Hz / 64 grid (%s)" % String(part.get("status_reason", "")))
	_check(int(part.get("channels", []).size()) == 4, "four band channels")
	_check(source.level() > 0.0, "the chip meter really moves")
	source.stop()
	source.disarm()
	_check(not feed.is_armed(), "dropping the chip disarms the feed")

	root.remove_child(feed)
	feed.free()
	root.remove_child(plugin)
	plugin.free()


## The live path's stamps go through the one clock: kept on its base, or
## refused aloud and dropped.
func _test_stamps_on_the_one_clock() -> void:
	var plugin := FakePlugin.new()
	root.add_child(plugin)
	var feed := FeedScript.new(plugin)
	root.add_child(feed)
	feed.bind_deps(null, func(_key: String) -> bool: return true)
	feed.session = func() -> String: return "sound_skill"  # (D34) a sound skill holds the mic
	var clock := Clock.fake(ENGINE_MS)
	var heard: Array = []
	clock.refused.connect(func(why: String) -> void: heard.append(why))
	feed.set_anchor_for_test(UP_NS, clock)
	_check(feed.arm(), "armed on the one clock's pin")
	_check(clock.pinned(AnchorScript.BASE) and plugin.anchor_ns == UP_NS,
		"the capture's anchor is the clock's pin of '%s'" % AnchorScript.BASE)

	clock.advance_ms(250)
	plugin.elapsed_ns += 250 * MS
	plugin.emit([0.8, 0.6, 0.3, 0.2], plugin.elapsed_ns - 100 * MS)
	_check(feed.observations() == 1 and is_equal_approx(feed.last_stamp_s(), float(ENGINE_MS + 150) / 1000.0),
		"a window stamped 100 ms ago lands on engine_ticks at %.3f s" % feed.last_stamp_s())

	plugin.emit([0.1, 0.1, 0.1, 0.1], plugin.elapsed_ns + 2_000 * MS)
	_check(feed.observations() == 1 and feed.bands() == [0.8, 0.6, 0.3, 0.2] and feed.refused_count() == 1,
		"a window stamped 2 s in the future is refused and dropped")
	_check(heard.size() == 1 and String(heard[0]).contains("future"),
		"refused aloud by the clock (%s)" % (String(heard[0]) if heard.size() > 0 else "nothing heard"))

	plugin.emit([0.1, 0.1, 0.1, 0.1], 8 * 60_000 * MS)
	_check(feed.observations() == 1 and feed.refused_count() == 2 and heard.size() == 2
		and String(heard[1]).contains("before the engine started"),
		"another phone's boot stamp (up 8 min) is refused aloud")

	plugin.emit([0.1, 0.1, 0.1, 0.1], plugin.elapsed_ns - 30_000 * MS)
	_check(feed.refused_count() == 3 and heard.size() == 3 and String(heard[2]).contains("past"),
		"a window 30 s old (window %d ms + slack) is refused aloud" % FeedScript.WINDOW_MS)

	plugin.emit([0.1, 0.1, 0.1, 0.1], null)
	_check(feed.observations() == 1 and feed.refused_count() == 4,
		"an observation with no stamp is refused, never dated by guess")
	_check(feed.last_error() == "stamp_refused", "and the feed says so")

	feed.disarm()
	root.remove_child(feed)
	feed.free()
	root.remove_child(plugin)
	plugin.free()


## The session anchor IS the one clock's pin: a younger "boot clock" gets no
## anchor; a phone that slept is pinned again, aloud.
func _test_anchor_pin() -> void:
	var c := Clock.fake(ENGINE_MS)
	var a = AnchorScript.pinned(UP_NS, c.ticks_ns(), c)
	_check(a.has_anchor() and a.anchor_elapsed_ns == UP_NS
		and is_equal_approx(a.anchor_mono, float(ENGINE_MS) / 1000.0),
		"the pair is the pin read now: elapsed %d ns <-> %.3f s on engine_ticks" % [a.anchor_elapsed_ns, a.anchor_mono])
	_check(is_equal_approx(a.t_mono(UP_NS - 500 * MS, 1000), float(ENGINE_MS - 500) / 1000.0),
		"t_mono converts through the pin")
	_check(a.t_mono(UP_NS + 3_000 * MS) == -1.0, "t_mono of a future stamp is refused (-1), never a guess")

	var young := Clock.fake(ENGINE_MS)
	var b = AnchorScript.pinned(60_000 * MS, -1, young)
	_check(not b.has_anchor() and String(b.why).contains("not a boot clock") and not young.pinned(AnchorScript.BASE),
		"a 'boot clock' younger than the engine gets no anchor (%s)" % b.why)

	# The phone slept 10 min: elapsed_realtime counted it, the engine's ticks did not.
	c.advance_ms(5_000)
	var woke := UP_NS + 5_000 * MS + 600_000 * MS
	var s = AnchorScript.pinned(woke, c.ticks_ns(), c)
	_check(s.has_anchor() and int(c.gap_ns(AnchorScript.BASE)) == woke - c.ticks_ns(),
		"the next session after a 10 min sleep pins the base again, aloud")
	_check(is_equal_approx(s.anchor_mono, float(ENGINE_MS + 5_000) / 1000.0),
		"and its pair is still now on engine_ticks (%.3f s)" % s.anchor_mono)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
