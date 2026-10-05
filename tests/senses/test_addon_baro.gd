extends SceneTree

## N5 -- hexy_baro, proved on a bare bus (no full HexyStore needed: this
## add-on reads nothing, so there is no Body to move). Covers: the honest
## "no source" Sense at attach, feed()'s baseline/altitude math, the ≤1/2s
## publish throttle, door acquire/release, and a contended door being
## refused up front -- the same shape test_addon_bus.gd proves for
## hexy_example.
##
## PORT (ad1): the frozen file, with the three things the port's layers force:
## the shell hands the message schema to HexyAddon.msg_schema (HandIns.wire(),
## as the app does), the add-on is loaded by path and its absence is a check
## that fails (the frozen preload could not even be parsed), and the three
## controls at the end prove the checks can fail: no schema = nothing said, an
## unfed add-on says "none" and never a number, and a fed value is the number
## the barometric formula gives.

const HandIns = preload("res://scripts/integration/hand_ins.gd")
const ADDON_PATH: String = "res://addons/hexy_baro/addon.gd"

var failures: int = 0


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	print("\n--- TEST ADDON BARO ---")
	await _run()
	if failures == 0:
		print("--- ALL ADDON BARO TESTS PASSED PERFECTLY ---\n")
		quit(0)
	else:
		print("--- ADDON BARO TESTS FAILED: ", failures, " ---\n")
		quit(1)


func _run() -> void:
	HandIns.wire()
	var script: Script = load(ADDON_PATH) as Script
	check(script != null, "addons/hexy_baro/addon.gd loads")
	if script == null:
		return

	var topic := HexyTopic.new()
	var broker := Broker.new()
	broker.autosave = false
	var bus: Dictionary = {"topic": topic, "broker": broker}

	var loader := HexyAddons.new()
	loader.name = "AddonsBaro"
	root.add_child(loader)
	loader._bus = bus
	loader._broker = broker

	var addon: HexyAddon = script.new()
	check(addon.addon_name() == "hexy_baro", "addon_name reads the folder name")
	check(addon.doors().has("barometer"), "doors() declares barometer")
	check(addon.writes().has("/sense/barometer"), "writes() declares /sense/barometer")
	check(addon.reads().is_empty(), "reads() declares nothing: it listens to no topic")
	check(addon.version() == "1", "version() is 1")
	check(addon.valid(), "the add-on passes valid()")

	check(loader.attach_one(addon), "hexy_baro attaches")
	check(broker.holder("barometer") == "hexy_baro", "the broker shows hexy_baro holding barometer")
	check(loader.doors().get("barometer", "") == "hexy_baro",
		"the doors panel shows hexy_baro holding barometer (%s)" % str(loader.doors()))
	check(loader.topic_writers().get("/sense/barometer", []).has("hexy_baro"),
		"and the topic->writers map names it")

	var first: Dictionary = topic.last("/sense/barometer")
	check(not first.is_empty(), "attach published one Sense on /sense/barometer")
	check(HexyMsg.kind_of(first) == "sense", "it is a Sense message")
	check(HexyMsg.validate(first), "and it is a valid one")
	check(String(first.get("organ", "")) == "antenna" and String(first.get("door", "")) == "barometer",
		"published as antenna/barometer")
	var first_val: Dictionary = first.get("value", {})
	check(first_val.get("source", "") == "none",
		"the honest attach-time Sense says source=none (%s)" % str(first_val))
	check(first_val.get("hpa", "?") == null, "and hpa is null on the honest Sense")
	check(first_val.get("d_alt_m", "?") == null, "and d_alt_m is null on the honest Sense")

	## -- feed(): baseline seeds on the first sample, so d_alt_m starts at 0 --
	var t0: int = 1_000_000_000
	check(addon.call("feed", 1013.25, t0), "the first feed (past the attach throttle window) publishes")
	var s1: Dictionary = topic.last("/sense/barometer")
	var v1: Dictionary = s1.get("value", {})
	check(float(v1.get("hpa", -1.0)) == 1013.25, "the published hpa matches the fed value")
	check(absf(float(v1.get("d_alt_m", 1.0))) < 0.001,
		"d_alt_m reads ~0 on the sample that seeds the baseline (%s)" % str(v1))
	check(String(v1.get("source", "")) == "device", "source flips to device once fed")

	## -- throttle: a second feed inside 0.5s does not publish -----------------
	var t1: int = t0 + 100_000_000  # +0.1s
	check(not addon.call("feed", 1000.0, t1),
		"a feed within the 0.5s window is throttled (returns false)")
	check(str(topic.last("/sense/barometer")) == str(s1),
		"and the throttled feed did not touch the topic")

	## -- lower pressure, past the throttle window, reads as higher altitude --
	var t2: int = t0 + 600_000_000  # +0.6s from t0, past the 0.5s throttle
	check(addon.call("feed", 1000.0, t2), "a feed past the throttle window publishes")
	var s2: Dictionary = topic.last("/sense/barometer")
	var v2: Dictionary = s2.get("value", {})
	check(float(v2.get("d_alt_m", 0.0)) > 0.0,
		"lower pressure than the baseline reads as a positive altitude change (%s)" % str(v2))

	## -- view() ---------------------------------------------------------------
	var view: Control = addon.view()
	check(view != null, "view() returns a Control")
	check(view is Label, "and it is a Label")
	check(String((view as Label).text).begins_with("baro "), "labelled 'baro ...' (%s)" % (view as Label).text)

	## -- detach: door released, state cleared ---------------------------------
	loader.detach_all()
	check(broker.holder("barometer") == "", "detach releases the barometer door")
	var fresh: HexyAddon = script.new()
	var fresh_v: Control = fresh.view()
	check(fresh_v.text == "baro -- --", "a fresh instance's view shows the honest placeholder")
	if fresh_v != null:
		fresh_v.free()
	fresh.free()
	if view != null:
		view.free()
	loader.queue_free()

	## -- a contended door is refused up front ---------------------------------
	var loader2 := HexyAddons.new()
	loader2.name = "AddonsBaro2"
	root.add_child(loader2)
	loader2._bus = bus
	loader2._broker = broker
	broker.acquire("barometer", "someone_else")
	var rival: HexyAddon = script.new()
	check(not loader2.attach_one(rival), "attach_one refuses when barometer is already held")
	rival.free()
	broker.release_door("barometer", "someone_else")
	loader2.queue_free()

	# -- controls: the checks above can fail ------------------------------------
	## NO SCHEMA, NO SENSE: the shell has not handed HexyMsg in, so the add-on
	## shapes nothing and says nothing (it does not invent a message shape).
	var saved_schema: Object = HexyAddon.msg_schema
	HexyAddon.msg_schema = null
	var quiet_topic := HexyTopic.new()
	var loader3 := HexyAddons.new()
	loader3.name = "AddonsBaro3"
	root.add_child(loader3)
	loader3._bus = {"topic": quiet_topic, "broker": broker}
	loader3._broker = broker
	var quiet: HexyAddon = script.new()
	check(loader3.attach_one(quiet), "with no schema handed in the add-on still attaches")
	check(quiet_topic.last("/sense/barometer").is_empty(), "control: but attach said nothing without a schema")
	check(not quiet.call("feed", 1013.25, 5_000_000_000), "control: and feed() answers false without a schema")
	check(quiet_topic.last("/sense/barometer").is_empty(), "control: and nothing reached the topic")
	loader3.detach_all()
	loader3.queue_free()
	HexyAddon.msg_schema = saved_schema

	## NEVER A MADE-UP NUMBER: an add-on nobody feeds reads absent. Its whole
	## history on the bus is one Sense whose reading is null with source none.
	var seen: Array = []
	var watch_topic := HexyTopic.new()
	watch_topic.subscribe("/sense/barometer", func(m: Dictionary) -> void: seen.append(m))
	var loader4 := HexyAddons.new()
	loader4.name = "AddonsBaro4"
	root.add_child(loader4)
	loader4._bus = {"topic": watch_topic, "broker": broker}
	loader4._broker = broker
	var unfed: HexyAddon = script.new()
	check(loader4.attach_one(unfed), "an unfed add-on attaches")
	check(seen.size() == 1, "control: an unfed add-on says exactly one thing (%d)" % seen.size())
	if seen.size() == 1:
		var uv: Dictionary = (seen[0] as Dictionary).get("value", {})
		check(uv.get("hpa", "?") == null and uv.get("d_alt_m", "?") == null and uv.get("source", "") == "none",
			"control: and that one reading is absent (null, none), never a number (%s)" % str(uv))
	var unfed_view: Control = unfed.view()
	check((unfed_view as Label).text == "baro -- --", "control: its view shows no number either")
	unfed_view.free()
	loader4.detach_all()
	loader4.queue_free()

	## THE FORMULA: 44330 * (1 - (p / p0)^(1/5.255)) against the slow baseline.
	## A seeded baseline of 1013.25 then a sample 10 hPa lower is about 82 m
	## higher (near sea level 1 hPa is about 8.3 m): checked loosely by that
	## figure and exactly by the same arithmetic written out here.
	var calc := HexyTopic.new()
	var loader5 := HexyAddons.new()
	loader5.name = "AddonsBaro5"
	root.add_child(loader5)
	loader5._bus = {"topic": calc, "broker": broker}
	loader5._broker = broker
	var calc_addon: HexyAddon = script.new()
	loader5.attach_one(calc_addon)
	calc_addon.call("feed", 1013.25, 10_000_000_000)
	## One second on, a 60 s time constant: the baseline moves by 1 - e^(-1/60).
	check(calc_addon.call("feed", 1003.25, 11_000_000_000), "control: a second sample a second later publishes")
	var cv: Dictionary = calc.last("/sense/barometer").get("value", {})
	var alpha: float = 1.0 - exp(-1.0 / 60.0)
	var baseline: float = lerpf(1013.25, 1003.25, alpha)
	var want: float = 44330.0 * (1.0 - pow(1003.25 / baseline, 1.0 / 5.255))
	check(absf(float(cv.get("d_alt_m", 0.0)) - want) < 0.001,
		"control: d_alt_m is the barometric formula against the slow baseline (%s vs %s)" % [
			str(cv.get("d_alt_m")), str(want)])
	check(float(cv.get("d_alt_m", 0.0)) > 70.0 and float(cv.get("d_alt_m", 0.0)) < 95.0,
		"control: and it is about 82 m for 10 hPa lower (%s)" % str(cv.get("d_alt_m")))
	check(absf(float(cv.get("hpa", 0.0)) - 1003.25) < 0.0001, "control: and hpa is the fed value, untouched")
	loader5.detach_all()
	loader5.queue_free()

	broker.queue_free()
	await process_frame
