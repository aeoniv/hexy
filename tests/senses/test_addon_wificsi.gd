extends SceneTree

## N5 -- hexy_wificsi, on a bare bus. Covers: reading hexy_example's
## rssi-like Sense off "/sense/wifi", the 10s rolling variance/motion
## computation, the ≤1/1s publish throttle, door acquire/release under its
## own distinct door name "wifi_csi" (never contending with hexy_example's
## "wifi"), and detach.
##
## PORT (ad1): the frozen file, with the shell handing the message schema to
## HexyAddon.msg_schema (HandIns.wire(), as the app does), the add-ons loaded by
## path with their absence a failing check, and controls at the end: the 10 s
## window really forgets, a Sense that is not a number is ignored, an add-on
## that heard nothing says nothing, and a detached add-on hears nothing more.

const HandIns = preload("res://scripts/integration/hand_ins.gd")
const ADDON_PATH: String = "res://addons/hexy_wificsi/addon.gd"
const EXAMPLE_PATH: String = "res://addons/hexy_example/addon.gd"

var failures: int = 0


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	print("\n--- TEST ADDON WIFICSI ---")
	await _run()
	if failures == 0:
		print("--- ALL ADDON WIFICSI TESTS PASSED PERFECTLY ---\n")
		quit(0)
	else:
		print("--- ADDON WIFICSI TESTS FAILED: ", failures, " ---\n")
		quit(1)


## How many callables sit on a topic of the bus (the bus keeps them in _subs).
func _subscribers(topic: HexyTopic, topic_name: String) -> int:
	return (topic._subs.get(topic_name, []) as Array).size()


func _run() -> void:
	HandIns.wire()
	var script: Script = load(ADDON_PATH) as Script
	var example_script: Script = load(EXAMPLE_PATH) as Script
	check(script != null, "addons/hexy_wificsi/addon.gd loads")
	check(example_script != null, "addons/hexy_example/addon.gd loads (its Sense is what wificsi reads)")
	if script == null or example_script == null:
		return

	var topic := HexyTopic.new()
	var broker := Broker.new()
	broker.autosave = false
	var bus: Dictionary = {"topic": topic, "broker": broker}

	var loader := HexyAddons.new()
	loader.name = "AddonsWificsi"
	root.add_child(loader)
	loader._bus = bus
	loader._broker = broker

	var addon: HexyAddon = script.new()
	check(addon.addon_name() == "hexy_wificsi", "addon_name reads the folder name")
	check(addon.doors().has("wifi_csi"), "doors() declares wifi_csi, distinct from hexy_example's wifi")
	check(addon.reads().has("/sense/wifi"), "reads() declares /sense/wifi")
	check(addon.writes().has("/sense/wifi_csi"), "writes() declares /sense/wifi_csi")
	check(addon.valid(), "the add-on passes valid()")

	## -- hexy_example already holds "wifi": no contention with "wifi_csi" -----
	var example: HexyAddon = example_script.new()
	check(loader.attach_one(example), "hexy_example attaches and holds its own wifi door")
	check(loader.attach_one(addon), "hexy_wificsi attaches beside it with no door conflict")
	check(broker.holder("wifi") == "hexy_example", "hexy_example still holds wifi")
	check(broker.holder("wifi_csi") == "hexy_wificsi", "hexy_wificsi holds its own distinct door")
	check(topic.last("/sense/wifi_csi").is_empty(), "control: attaching alone says nothing (it has heard nothing)")

	## -- flat signal: low variance, near-zero motion --------------------------
	var t0: int = 1_000_000_000
	addon.call("feed", 0.5, t0)
	addon.call("feed", 0.5, t0 + 100_000_000)
	var published: bool = addon.call("feed", 0.5, t0 + 1_100_000_000)  # past the 1s throttle
	check(published, "a feed past the 1s throttle publishes")
	var flat_msg: Dictionary = topic.last("/sense/wifi_csi")
	check(HexyMsg.validate(flat_msg), "and it is a valid Sense")
	check(String(flat_msg.get("organ", "")) == "antenna" and String(flat_msg.get("door", "")) == "wifi_csi",
		"published as antenna/wifi_csi")
	var flat: Dictionary = flat_msg.get("value", {})
	check(float(flat.get("var_10s", 1.0)) < 0.001, "a flat signal reads ~0 variance (%s)" % str(flat))
	check(float(flat.get("motion", 1.0)) < 0.05, "and near-zero motion (%s)" % str(flat))

	## -- throttle: a feed inside 1s of the last publish does not publish ------
	var before: Dictionary = topic.last("/sense/wifi_csi")
	check(not addon.call("feed", 0.9, t0 + 1_200_000_000),
		"a feed within the 1s throttle window returns false")
	check(str(topic.last("/sense/wifi_csi")) == str(before), "and did not touch the topic")

	## -- jittery signal: higher variance, higher motion -----------------------
	var t1: int = t0 + 3_000_000_000
	addon.call("feed", 0.1, t1)
	addon.call("feed", 0.9, t1 + 100_000_000)
	addon.call("feed", 0.1, t1 + 200_000_000)
	var jitter: bool = addon.call("feed", 0.9, t1 + 1_300_000_000)  # past throttle again
	check(jitter, "a feed past the throttle window publishes")
	var jittery: Dictionary = topic.last("/sense/wifi_csi").get("value", {})
	check(float(jittery.get("var_10s", 0.0)) > float(flat.get("var_10s", 0.0)),
		"a jittery signal reads higher variance than the flat one (%s vs %s)"
			% [str(jittery), str(flat)])
	check(float(jittery.get("motion", 0.0)) > float(flat.get("motion", 0.0)),
		"and higher motion")

	## -- reading through the actual topic (hexy_example's own Sense) ---------
	var t2: int = t1 + 20_000_000_000  # far enough to clear the 10s window
	example.call("sample", t2, 0.2)
	var via_topic: Dictionary = topic.last("/sense/wifi_csi").get("value", {})
	check(float(via_topic.get("rssi", -1.0)) == 0.2,
		"a Sense arriving on /sense/wifi (not just feed()) updates hexy_wificsi too (%s)"
			% str(via_topic))
	check(float(via_topic.get("var_10s", 1.0)) == 0.0,
		"and the 10 s window forgot the older samples: one sample left, variance 0 (%s)" % str(via_topic))

	## -- view() ---------------------------------------------------------------
	var view: Control = addon.view()
	check(view != null, "view() returns a Control")
	check(view is Label, "and it is a Label")
	check(String((view as Label).text).begins_with("csi var="),
		"labelled 'csi var=...' (%s)" % (view as Label).text)

	## -- detach: both doors released, hexy_wificsi unsubscribed ---------------
	check(_subscribers(topic, "/sense/wifi") == 1, "control: hexy_wificsi is subscribed to /sense/wifi while attached")
	loader.detach_all()
	check(_subscribers(topic, "/sense/wifi") == 0, "control: and unsubscribed once detached")
	check(broker.holder("wifi") == "", "detach also frees hexy_example's wifi door")
	check(broker.holder("wifi_csi") == "", "and hexy_wificsi's own door")
	var after_detach: Dictionary = topic.last("/sense/wifi_csi")
	topic.publish("/sense", HexyMsg.sense("antenna", "wifi", t2 + 5_000_000_000, 0.9, {}))
	check(str(topic.last("/sense/wifi_csi")) == str(after_detach),
		"control: a detached hexy_wificsi hears nothing more")
	if view != null:
		view.free()
	loader.queue_free()

	# -- controls: the checks above can fail ------------------------------------
	## A Sense that is not a number is not a reading.
	var topic2 := HexyTopic.new()
	var loader2 := HexyAddons.new()
	loader2.name = "AddonsWificsi2"
	root.add_child(loader2)
	loader2._bus = {"topic": topic2, "broker": broker}
	loader2._broker = broker
	var listener: HexyAddon = script.new()
	check(loader2.attach_one(listener), "a second hexy_wificsi attaches on a fresh bus")
	topic2.publish("/sense", HexyMsg.sense("antenna", "wifi", 1_000_000_000, "loud", {}))
	topic2.publish("/sense", HexyMsg.sense("antenna", "wifi", 2_000_000_000, null, {}))
	check(topic2.last("/sense/wifi_csi").is_empty(), "control: a Sense whose value is not a number is ignored")
	topic2.publish("/sense", HexyMsg.sense("antenna", "wifi", 3_000_000_000, 0.4, {}))
	var heard: Dictionary = topic2.last("/sense/wifi_csi").get("value", {})
	check(float(heard.get("rssi", -1.0)) == 0.4, "control: and a number on /sense/wifi is (%s)" % str(heard))
	## A Sense on another door is not read.
	var other_before: Dictionary = topic2.last("/sense/wifi_csi")
	topic2.publish("/sense", HexyMsg.sense("antenna", "place", 9_000_000_000, 0.9, {}))
	check(str(topic2.last("/sense/wifi_csi")) == str(other_before), "control: a Sense on another door is not read")

	## No schema handed in: nothing is shaped, nothing is said.
	var saved_schema: Object = HexyAddon.msg_schema
	HexyAddon.msg_schema = null
	var quiet_topic := HexyTopic.new()
	var loader3 := HexyAddons.new()
	loader3.name = "AddonsWificsi3"
	root.add_child(loader3)
	loader3._bus = {"topic": quiet_topic, "broker": broker}
	loader3._broker = broker
	var quiet: HexyAddon = script.new()
	loader3.attach_one(quiet)
	check(not quiet.call("feed", 0.5, 1_000_000_000), "control: with no schema handed in feed() says nothing")
	check(quiet_topic.last("/sense/wifi_csi").is_empty(), "control: and nothing reached the topic")
	HexyAddon.msg_schema = saved_schema
	loader3.detach_all()
	loader3.queue_free()
	loader2.detach_all()
	loader2.queue_free()
	broker.queue_free()
	await process_frame
