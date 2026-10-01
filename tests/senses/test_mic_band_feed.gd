extends SceneTree

## N9 — THE MIC IS WIRED FOR REAL, and says so honestly when it is not.
##
## The feed drives the app's existing native band-energy path
## (`audio_capture_start` + the `audio_observation` signal). This test stands a
## script plugin in for the aar, so every branch — no plugin, no consent, no
## permission, a busy mic door, and a working capture — is exercised without a
## phone.

const FeedScript := preload("res://scripts/logic/senses/learning/mic_band_feed.gd")
const MicSourceScript := preload("res://scripts/logic/senses/learning/sources/mic_source.gd")
const BrokerScript := preload("res://scripts/logic/mesh/broker.gd")

const RATE := 32.0
const T := 64

var _failures := 0


class FakePlugin extends Node:
	signal audio_observation(raw: String)
	signal audio_state(name_of: String)

	var permission := true
	var started := ""
	var stopped := 0
	var refuse := false

	func has_mic_permission() -> bool:
		return permission

	func audio_capture_start(session_id: String, _mono: float, _ns: int) -> bool:
		if refuse:
			return false
		started = session_id
		return true

	func audio_capture_stop() -> void:
		stopped += 1

	func emit(features: Array) -> void:
		audio_observation.emit(JSON.stringify({
			"session_id": started, "features": features, "missing": false,
			"feature_schema": "watcher/features/band_energy/1"}))


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_reasons()
	_test_capture_and_bands()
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

	var broker := BrokerScript.new()
	root.add_child(broker)
	broker.take(BrokerScript.MIC, BrokerScript.HOLDER_EAR, "watcher")
	var busy := FeedScript.new(plugin)
	busy.bind_deps(broker, func(_key: String) -> bool: return true)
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
	feed.set_anchor_for_test(1.0, 1_000_000)

	_check(feed.why_unavailable() == "", "every gate open: the mic really is available")
	_check(feed.arm(), "arm() starts the native capture")
	_check(plugin.started != "", "the plugin was asked for a real capture session")
	_check(feed.bands().is_empty(), "no observation yet means NO bands, never zeros")

	plugin.emit([0.8, 0.6, 0.3, 0.2])
	_check(feed.bands() == [0.8, 0.6, 0.3, 0.2], "one observation becomes the live band vector")
	_check(feed.observations() == 1, "and is counted")

	plugin.emit([0.1, 0.2])
	_check(feed.bands() == [0.8, 0.6, 0.3, 0.2] and feed.observations() == 1,
		"a wrong-width observation is dropped, not padded")

	feed.disarm()
	_check(plugin.stopped == 1 and feed.bands().is_empty(),
		"disarm stops the capture and forgets the last vector")

	plugin.refuse = true
	_check(not feed.arm() and feed.last_error() == "capture_refused",
		"a refused capture is reported, not pretended")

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
	feed.set_anchor_for_test(1.0, 1_000_000)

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


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
