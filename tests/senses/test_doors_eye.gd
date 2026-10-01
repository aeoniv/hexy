extends SceneTree

## DOORS: EYE -- addons/hexy_sight declares the canonical `eye` door, so
## HexyAddons.doors() carries it and NeedsScript.doors_line prints it:
## "[doors: eye-]" with no lens held, "[doors: eye+]" once the broker holds a
## lens. This is the line that stayed "[doors: -]" on A22.

const HexyStoreScript = preload("res://scripts/logic/journal/store.gd")
const Needs = preload("res://scripts/logic/brain/needs.gd")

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

	var state: Dictionary = {}
	for d in doors.keys():
		state[String(d)] = "closed"
	var line: String = Needs.doors_line(state)
	_check(line.begins_with("[doors: eye-"), "closed line: %s" % line)

	_check(broker.take(Broker.BACK_LENS, Broker.HOLDER_LOOK, "look"), "broker holds back_lens")
	state["eye"] = "open" if broker.is_held(Broker.BACK_LENS) else "closed"
	line = Needs.doors_line(state)
	_check(line.begins_with("[doors: eye+"), "open line: %s" % line)

	loader.unload_all() if loader.has_method("unload_all") else null
	print("\n=== ALL PASS ===" if _fails == 0 else "\n=== %d FAIL ===" % _fails)
	quit(0 if _fails == 0 else 1)
