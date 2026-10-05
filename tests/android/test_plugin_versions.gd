extends SceneTree
## THE STRAY VERSION CHECK (build-order step B2, slice 2).
##
## scripts/logic/senses/learning/input_catalog.gd accepted only 'ixmnn/8'
## while fly_connectome.gd and mnn_runtime.gd required 'ixmnn/9' and the
## plugin answers 'ixmnn/9' (IxMnn.kt PLUGIN_VERSION): every real sensor
## inventory the phone sent was refused as incomplete. The original's Kotlin
## test LearningContractTest.kt expected 'ixmnn/8' too.
##
## So every place a script names a plugin's version in code is held to the
## Kotlin's PLUGIN_VERSION, read from android_plugin/<m>/src/main/kotlin, and
## to the staged stamp addons/<m>/bin/VERSION. Comments may name history;
## code may not.

const Plugins := preload("res://tests/android/support/plugin_sources.gd")
const MnnRuntime := preload("res://scripts/logic/voice/mnn_runtime.gd")
const FlyConnectome := preload("res://scripts/logic/brain/fly_connectome.gd")
const InputCatalog := preload("res://scripts/logic/senses/learning/input_catalog.gd")
## (pv1) the original's plugins carried: each adapter's REQUIRES.
const IxVoiceAdapter := preload("res://scripts/logic/senses/adapters/ixvoice_adapter.gd")
const IxBodyAdapter := preload("res://scripts/logic/senses/adapters/ixbody_adapter.gd")

var _fails := 0
var _checks := 0


func check(ok: bool, what: String) -> void:
	_checks += 1
	if ok:
		print("PASS: ", what)
	else:
		_fails += 1
		print("FAIL: ", what)


func _initialize() -> void:
	print("\n--- PLUGIN VERSIONS (B2) ---")
	var versions: Dictionary = {}
	for m in Plugins.MODULES:
		var v := String(Plugins.describe(m)["version"])
		versions[m] = v
		check(v.begins_with(m + "/"), "%s: the Kotlin declares PLUGIN_VERSION %s" % [m, v])
		var stamp := FileAccess.get_file_as_string("res://addons/%s/bin/VERSION" % m).strip_edges()
		check(stamp == v, "%s: addons/%s/bin/VERSION says %s" % [m, m, stamp])
	var ixmnn := String(versions["ixmnn"])
	check(MnnRuntime.REQUIRES == ixmnn, "mnn_runtime.gd REQUIRES %s" % MnnRuntime.REQUIRES)
	check(FlyConnectome.REQUIRED_PLUGIN_VERSION == ixmnn, "fly_connectome.gd REQUIRED_PLUGIN_VERSION %s" % FlyConnectome.REQUIRED_PLUGIN_VERSION)
	check(InputCatalog.SENSOR_PLUGIN_VERSION == ixmnn, "input_catalog.gd SENSOR_PLUGIN_VERSION %s" % InputCatalog.SENSOR_PLUGIN_VERSION)
	# (pv1) the carried adapters answer their plugin's version.
	check(IxVoiceAdapter.REQUIRES == String(versions["ixvoice"]), "ixvoice_adapter.gd REQUIRES %s" % IxVoiceAdapter.REQUIRES)
	check(IxBodyAdapter.REQUIRES == String(versions["ixbody"]), "ixbody_adapter.gd REQUIRES %s" % IxBodyAdapter.REQUIRES)

	# Every version literal in code (not in comments) under scripts/ and addons/.
	# (pv1) every module of the closed list, the carried plugins among them.
	var re := RegEx.create_from_string("\"(%s)/(\\d+)\"" % "|".join(Plugins.MODULES))
	var strays: PackedStringArray = PackedStringArray()
	var seen := 0
	var todo: Array = ["res://scripts", "res://addons"]
	while not todo.is_empty():
		var dir := String(todo.pop_back())
		var d := DirAccess.open(dir)
		if d == null:
			continue
		for sub in d.get_directories():
			todo.append(dir + "/" + sub)
		for f in d.get_files():
			if not f.ends_with(".gd"):
				continue
			var lines := FileAccess.get_file_as_string(dir + "/" + f).split("\n")
			for i in lines.size():
				var code := lines[i]
				var hash_at := code.find("#")
				if hash_at != -1:
					code = code.substr(0, hash_at)
				for m in re.search_all(code):
					seen += 1
					var got := "%s/%s" % [m.get_string(1), m.get_string(2)]
					if got != String(versions[m.get_string(1)]):
						strays.append("%s/%s:%d %s" % [dir, f, i + 1, got])
	check(seen >= 3, "the version literals in code were found (%d)" % seen)
	check(strays.is_empty(), "no script names a plugin version the plugin does not answer %s" % str(strays))

	# The catalog takes a report at the real version and refuses the stray one.
	var report := {"schema_version": 1, "provider": "android_sensor_manager",
		"plugin_version": ixmnn, "status": "complete", "available": true,
		"schema_id": "android.sensor-event.v1", "foreground_only": true,
		"limits": {"max_samples": 2048, "max_duration_ms": 120000, "max_rate_hz": 100},
		"sensors": [], "standard_types": []}
	for type_id in range(1, 43):
		(report["standard_types"] as Array).append({"type": type_id, "present": false,
			"sensor_ids": [], "disposition": "supported"})
	var stale := report.duplicate(true)
	stale["plugin_version"] = "ixmnn/8"
	check(InputCatalog._valid_complete_sensor_report(report),
		"input_catalog takes a complete inventory report at %s" % ixmnn)
	check(not InputCatalog._valid_complete_sensor_report(stale),
		"and refuses the same report at the stray 'ixmnn/8'")
	print("--- %d checks, %d failures ---" % [_checks, _fails])
	quit(0 if _fails == 0 else 1)
