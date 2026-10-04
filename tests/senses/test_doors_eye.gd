extends SceneTree

## DOORS: EYE -- addons/hexy_sight declares the canonical `eye` door, so
## HexyAddons.doors() carries it. B4 removed the old needs-meter formatting.

const HexyStoreScript = preload("res://scripts/logic/journal/store.gd")

var _fails: int = 0


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_fails += 1


func _init() -> void:
	var topic := HexyTopic.new()
	var broker := Broker.new()
	broker.autosave = false  # (port) the shared test user:// must not keep broker_stats.json
	var store: HexyStore = HexyStoreScript.new()
	store.attach_bus(topic)
	var loader := HexyAddons.new()
	var n: int = loader.load_all({"topic": topic, "broker": broker, "store": store})
	_check(n >= 1, "add-ons loaded: %d" % n)
	_check(loader.names().has("hexy_sight"), "hexy_sight on the bus %s" % str(loader.names()))
	var doors: Dictionary = loader.doors()
	_check(doors.has("eye"), "doors() carries eye: %s" % str(doors.keys()))

	_check(broker.take(Broker.BACK_LENS, Broker.HOLDER_LOOK, "look"), "broker holds back_lens")
	_check(broker.is_held(Broker.BACK_LENS), "the lens is actually held")

	loader.unload_all() if loader.has_method("unload_all") else null
	print("\n=== ALL PASS ===" if _fails == 0 else "\n=== %d FAIL ===" % _fails)
	quit(0 if _fails == 0 else 1)
