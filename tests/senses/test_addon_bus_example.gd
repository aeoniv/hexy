extends SceneTree

## THE REAL ADD-ONS, SCANNED OFF DISK (the part of the frozen
## tests/test_addon_bus.gd that test_addon_bus.gd here split off while
## addons/hexy_example was dropped; the add-ons are back, so the section runs).
##
## The loader scans res://addons/hexy_*/addon.gd and puts every add-on it
## finds on a bus built from a fresh HexyTopic, a real Broker and a real
## HexyStore. ATTACH/DETACH LEAVES THE STORE EXACTLY AS IT FOUND IT. The example
## add-on's Sense reaches the brain and moves the Body on "/body".
##
## PORT (ad1): the frozen section, with the shell's hand-ins wired first
## (HandIns.wire(): the schema the add-ons shape their Senses with, the
## store's Character), the config drawer pointed at a scratch folder so the
## person's own settings are never read, and what the scan finds is now all
## five add-ons: each is named, holds the doors it declares, and says what the
## original's add-on said (a missing or silent add-on fails here).

const HandIns = preload("res://scripts/integration/hand_ins.gd")
const Scratch = preload("res://tests/support/scratch.gd")
## The five the original ships under addons/hexy_*, with the doors each holds.
const FIVE: Dictionary = {
	"hexy_baro": ["barometer"],
	"hexy_ecoloc": ["gps", "mesh"],
	"hexy_example": ["wifi"],
	"hexy_sight": [],
	"hexy_wificsi": ["wifi_csi"],
}

var failures: int = 0


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


## A DOOR IT NEVER DECLARED, on "wifi": the rival a second taker of the door is.
class RivalAddon extends HexyAddon:
	func addon_name() -> String:
		return "hexy_rival"

	func doors() -> PackedStringArray:
		return PackedStringArray(["wifi"])

	func writes() -> PackedStringArray:
		return PackedStringArray(["/sense/wifi"])


func _initialize() -> void:
	print("\n--- TEST ADDON BUS, THE REAL ADD-ONS ---")
	await _run()
	if failures == 0:
		print("--- ALL ADDON BUS EXAMPLE TESTS PASSED PERFECTLY ---\n")
		quit(0)
	else:
		print("--- ADDON BUS EXAMPLE TESTS FAILED: ", failures, " ---\n")
		quit(1)


## The bus's subscriptions, per topic name: {name: count}.
func _subs_of(topic: HexyTopic) -> Dictionary:
	var out: Dictionary = {}
	for key: String in topic._subs:
		var n: int = (topic._subs[key] as Array).size()
		if n > 0:
			out[key] = n
	return out


func _run() -> void:
	HandIns.wire()
	var scratch: String = Scratch.make("addon_bus_example")
	check(scratch != "" and Scratch.outside_user_folder(scratch), "the test has a scratch folder outside user://")

	var topic := HexyTopic.new()
	var broker := Broker.new()
	broker.autosave = false

	HexyConfig.save_path = scratch.path_join("hexy.cfg")
	var cfg := HexyConfig.instance()
	cfg.autosave = false
	cfg.reset()

	var store: HexyStore = HexyStore.new()
	store.name = "Store"
	root.add_child(store)
	await process_frame
	var ch: RefCounted = store.get_character()
	ch.attach_bus(topic)
	store.attach_bus(topic)
	ch.tick(1_700_000_000_000)
	var before: Dictionary = store.dump().duplicate(true)
	var subs_before: Dictionary = _subs_of(topic)

	# -- the scan finds the five -------------------------------------------------
	var paths: PackedStringArray = HexyAddons.scan_paths()
	for who: String in FIVE:
		check(paths.has("res://addons/%s/addon.gd" % who), "scan_paths finds %s (%s)" % [who, str(paths)])

	var loader2 := HexyAddons.new()
	loader2.name = "Addons2"
	root.add_child(loader2)
	var heard: Array[String] = []
	loader2.attached.connect(func(n: String) -> void: heard.append("+" + n))
	loader2.detached.connect(func(n: String) -> void: heard.append("-" + n))

	var count: int = loader2.load_all({"topic": topic, "broker": broker, "store": store})
	## ATTACH ALONE MOVES NOTHING: no add-on's attach() writes the store, so it
	## must read exactly as it did before the loader ever scanned the folder.
	check(str(store.dump()) == str(before),
		"attach alone leaves the store exactly as it found it")
	check(count >= FIVE.size(), "the scan attached at least the five (%d)" % count)
	var subs_on: Dictionary = _subs_of(topic)
	check(int(subs_on.get("/sense/wifi", 0)) == 1 and int(subs_on.get("/body", 0)) > int(subs_before.get("/body", 0)),
		"and they are on the bus: wificsi listens on /sense/wifi, the example and sight on /body (%s)" % str(subs_on))
	var doors: Dictionary = loader2.doors()
	for who: String in FIVE:
		check(loader2.names().has(who), "%s is on the bus (%s)" % [who, str(loader2.names())])
		check(heard.has("+" + who), "and %s said so on attached()" % who)
		for door: String in FIVE[who]:
			check(doors.get(door, "") == who,
				"the doors panel shows %s holding %s (%s)" % [who, door, str(doors)])
			check(broker.holder(door) == who, "and the broker agrees for %s" % door)
	check(loader2.topic_writers().get("/sense/wifi", []).has("hexy_example"),
		"and the topic->writers map names hexy_example")
	check(loader2.topic_writers().get("/sense/peer_bearing", []).has("hexy_ecoloc"),
		"and hexy_ecoloc")
	check(loader2.topic_writers().get("/sense/barometer", []).has("hexy_baro"),
		"and hexy_baro")

	## What the add-ons said on attaching: the honest ones, nothing made up.
	var baro_said: Dictionary = topic.last("/sense/barometer")
	check(not baro_said.is_empty() and (baro_said["value"] as Dictionary).get("hpa", "?") == null,
		"the barometer's one attach Sense reads absent (hpa null) (%s)" % str(baro_said.get("value", {})))
	## hexy_sight only DECLARES eye (the broker's lens words open it): no holder.
	check(doors.has("eye") and doors["eye"] == "" and broker.holder("eye") == "",
		"hexy_sight declares the eye door and holds none (%s)" % str(doors.get("eye", "absent")))
	check(topic.last("/sense/wifi").is_empty(), "nothing said on wifi: hexy_example publishes only when fed")
	check(topic.last("/sense/wifi_csi").is_empty(), "nor on wifi_csi: hexy_wificsi has heard nothing")
	check(topic.last("/sense/peer_bearing").is_empty(), "nor on peer_bearing: hexy_ecoloc has heard no peer")

	## A second add-on trying the same declared door is refused up front.
	var rival := RivalAddon.new()
	check(not loader2.attach_one(rival), "a second add-on cannot also take wifi")

	var example: HexyAddon = null
	for a in loader2.addons():
		if a.addon_name() == "hexy_example":
			example = a
	check(example != null, "the example add-on object is reachable")
	if example == null:
		return

	var body_before: Dictionary = topic.last("/body")
	var routed_before: int = int(ch.fly_brain.routed)
	check(bool(example.call("sample", 1_700_000_010_000 * 1_000_000, 0.9)),
		"the example add-on's sample() publishes its Sense")
	check(int(ch.fly_brain.routed) > routed_before, "and the Sense reached the brain (routed %d -> %d)" % [
		routed_before, int(ch.fly_brain.routed)])
	ch.bus_tick(1_700_000_011_000, 1.0)
	var body_after: Dictionary = topic.last("/body")
	check(not body_after.is_empty(), "a Body arrived on /body after the example's Sense")
	check(str(body_after) != str(body_before) or body_before.is_empty(),
		"and the example add-on's Sense reached the brain")
	## hexy_wificsi reads that same Sense off the topic.
	check(not topic.last("/sense/wifi_csi").is_empty(),
		"and hexy_wificsi, riding /sense/wifi, said what it made of it")

	var v: Control = example.view()
	check(v != null, "the example add-on brings a view")
	v.free()

	## DETACH ALONE MOVES NOTHING EITHER: whatever the example's Sense already
	## did to the store is real and stays; detach() only unsubscribes and
	## releases its door, so the store must read the same immediately before
	## and immediately after it.
	var before_detach: Dictionary = store.dump().duplicate(true)
	loader2.detach_all()
	await process_frame
	check(loader2.names().is_empty(), "the bus is empty again")
	for who: String in FIVE:
		check(heard.has("-" + who), "and %s said so" % who)
		for door: String in FIVE[who]:
			check(broker.holder(door) == "", "and the %s door is free again" % door)
	check(str(store.dump()) == str(before_detach),
		"detach alone leaves the store exactly as it found it")

	## OFF MEANS BASE UNCHANGED, all the way: every subscription the add-ons made
	## is off the bus again, so the bus holds what it held before the scan.
	check(_subs_of(topic) == subs_before,
		"the bus's subscriptions are what they were before the scan (%s)" % str(_subs_of(topic)))
	var csi_before: Dictionary = topic.last("/sense/wifi_csi")
	topic.publish("/sense", HexyMsg.sense("antenna", "wifi", 1_700_000_090_000 * 1_000_000, 0.1, {}))
	check(str(topic.last("/sense/wifi_csi")) == str(csi_before), "and an off hexy_wificsi hears nothing more")

	ch.detach_bus()
	store.detach_bus()

	loader2.queue_free()
	store.queue_free()
	broker.queue_free()
	cfg.reset()
	HexyConfig.forget()
	HexyConfig.save_path = HexyConfig.SAVE_PATH
	check(Scratch.remove(scratch), "the scratch folder is removed again")
	await process_frame
