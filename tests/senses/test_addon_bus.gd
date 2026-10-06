extends SceneTree

## THE ADD-ON CONTRACT (W8d), PROVED ON REAL DOORS.
##
## An add-on is allowed to write Sense and Act, and nowhere else. It may only
## acquire a broker door it declared, and only if nothing else already holds
## it. And ATTACH/DETACH LEAVES THE STORE EXACTLY AS IT FOUND IT: the example
## add-on under addons/hexy_example is attached to a fresh HexyStore's bus, it
## publishes a Sense that reaches the brain and moves the Body on "/body",
## it is detached, and store.dump() is the same dictionary it was before.

## PORT SPLIT (s3 mesh): the refusals on fakes, scan_paths and the
## GuardedBroker checks run here on the ported scanner
## (scripts/logic/senses/addons.gd, addon.gd) with a real HexyTopic and Broker
## (mesh) handed in through the bus dictionary. "The real example add-on,
## scanned off disk" (15 checks) needs addons/hexy_example (dropped, build-order
## step 3) (HexyConfig is ported since s2 learning); it is the
## deferred part tests/test_addon_bus_example.gd.

var failures: int = 0


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


## WRITES OUTSIDE SENSE/ACT: refused at attach.
class BadWriteAddon extends HexyAddon:
	func addon_name() -> String:
		return "hexy_badwrite"

	func doors() -> PackedStringArray:
		return PackedStringArray(["wifi"])

	func writes() -> PackedStringArray:
		return PackedStringArray(["/store"])


## A DOOR IT NEVER DECLARED: the wrapped broker refuses the acquire.
class UndeclaredDoorAddon extends HexyAddon:
	var acquired: bool = true
	var _guard = null  ## the GuardedBroker attach() was handed, kept for FIX 2's asserts

	func addon_name() -> String:
		return "hexy_sneaky"

	func doors() -> PackedStringArray:
		return PackedStringArray(["wifi"])

	func writes() -> PackedStringArray:
		return PackedStringArray(["/sense/wifi"])

	func attach(bus: Dictionary) -> void:
		var broker = bus.get("broker", null)
		_guard = broker
		acquired = broker.acquire("camera", addon_name())


## NEITHER A DOOR NOR A WRITE: refused as not existing.
class EmptyAddon extends HexyAddon:
	func addon_name() -> String:
		return "hexy_empty"


func _initialize() -> void:
	print("\n--- TEST ADDON BUS (the W8d contract) ---")
	await _run()
	if failures == 0:
		print("--- ALL ADDON BUS TESTS PASSED PERFECTLY ---\n")
		quit(0)
	else:
		print("--- ADDON BUS TESTS FAILED: ", failures, " ---\n")
		quit(1)


func _run() -> void:
	# -- refusals, on fakes, no filesystem scan involved ----------------------
	var topic := HexyTopic.new()
	var broker := Broker.new()
	broker.autosave = false
	var bus: Dictionary = {"topic": topic, "broker": broker}

	var loader := HexyAddons.new()
	loader.name = "Addons"
	root.add_child(loader)

	check(not loader.attach_one(EmptyAddon.new()),
		"an add-on with no door and no write is refused")
	check(not loader.attach_one(BadWriteAddon.new()),
		"an add-on writing outside Sense/Act is refused")

	loader._bus = bus
	loader._broker = broker
	var sneaky := UndeclaredDoorAddon.new()
	check(loader.attach_one(sneaky), "the sneaky add-on itself attaches fine")
	check(not sneaky.acquired, "but its undeclared acquire('camera') was refused")
	loader.detach_all()
	check(loader.names().is_empty(), "and it is off the bus again")

	# -- a contended door an organ already holds -------------------------------
	broker.acquire("wifi", "organ")
	check(not loader.attach_one(UndeclaredDoorAddon.new()),
		"attach_one refuses outright when a declared door is already held")
	broker.release_door("wifi", "organ")

	# -- scan_paths sanity ------------------------------------------------------
	for path in HexyAddons.scan_paths():
		check(String(path).begins_with("res://addons/hexy_"),
			"scan_paths only ever names res://addons/hexy_* (%s)" % path)
	# (ad2) the same scan in the phone's own folder: hexy_*/addon.gd only, sorted.
	var own: String = "user://t_ad2_scan"
	for d: String in ["hexy_zz", "hexy_aa", "other", "hexy_empty"]:
		DirAccess.make_dir_recursive_absolute(own.path_join(d))
	for d: String in ["hexy_zz", "hexy_aa", "other"]:
		var f := FileAccess.open(own.path_join(d).path_join("addon.gd"), FileAccess.WRITE)
		f.store_string("extends HexyAddon\n")
		f.close()
	check(HexyAddons.scan_paths_in(own) == PackedStringArray([own + "/hexy_aa/addon.gd", own + "/hexy_zz/addon.gd"]),
		"scan_paths_in finds hexy_*/addon.gd in a user folder, sorted (%s)" % str(HexyAddons.scan_paths_in(own)))
	var bare := HexyAddons.new()
	check(bare.extra_dirs.is_empty(), "a loader scans no extra folder unless handed one")
	bare.free()
	for d: String in ["hexy_zz", "hexy_aa", "other", "hexy_empty"]:
		DirAccess.remove_absolute(own.path_join(d).path_join("addon.gd"))
		DirAccess.remove_absolute(own.path_join(d))
	DirAccess.remove_absolute(own)

	# -- FIX 2: GuardedBroker mirrors the door table exactly --------------------
	print("\n[ GuardedBroker: release_door, deprecated release, undeclared refusals ]")
	var guard_bus: Dictionary = {"topic": topic, "broker": broker}
	var loader3 := HexyAddons.new()
	loader3.name = "Addons3"
	root.add_child(loader3)
	loader3._bus = guard_bus
	loader3._broker = broker
	var guarded_addon := UndeclaredDoorAddon.new()
	check(loader3.attach_one(guarded_addon), "an add-on declaring wifi attaches")
	check(guarded_addon._guard != null, "the add-on was handed a GuardedBroker")
	check(guarded_addon._guard.acquire("wifi", "hexy_sneaky"), "it can acquire its declared door")
	check(broker.holder("wifi") == "hexy_sneaky", "and the real broker shows it holding wifi")
	guarded_addon._guard.release_door("wifi", "hexy_sneaky")
	check(broker.holder("wifi") == "", "release_door hands the real door back")
	check(guarded_addon._guard.acquire("wifi", "hexy_sneaky"), "it re-acquires wifi")
	guarded_addon._guard.release("wifi", "hexy_sneaky")
	check(broker.holder("wifi") == "", "the deprecated release() still works, forwarding to release_door")
	check(not guarded_addon._guard.acquire("camera", "hexy_sneaky"), "acquire still refuses an undeclared door")
	guarded_addon._guard.release_door("camera", "hexy_sneaky")
	check(broker.holder("camera") == "", "release_door on an undeclared door is refused too, not forwarded")
	loader3.detach_all()
	loader3.queue_free()

	loader.queue_free()
	broker.queue_free()
	await process_frame
