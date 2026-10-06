extends SceneTree
## rl1: the two export presets agree, and the release one is the Play bundle.
## Reads export_presets.cfg only; no export, no key. Never reads a secret.

var fails := 0


func _check(ok: bool, what: String) -> void:
	if ok:
		print("PASS ", what)
	else:
		fails += 1
		print("FAIL ", what)


func _initialize() -> void:
	var cfg := ConfigFile.new()
	_check(cfg.load("res://export_presets.cfg") == OK, "export_presets.cfg loads")
	var dbg := "preset.0.options"
	var rel := "preset.1.options"
	_check(cfg.get_value("preset.0", "name", "") == "Hexy", "preset 0 is Hexy")
	_check(cfg.get_value("preset.1", "name", "") == "Hexy release", "preset 1 is Hexy release")
	_check(cfg.get_value("preset.1", "platform", "") == "Android", "release preset is Android")
	# agreement
	for k in cfg.get_section_keys(dbg):
		if k.begins_with("permissions/") or k.begins_with("package/") or k.begins_with("architectures/") \
				or k.begins_with("version/") or k.begins_with("screen/") or k == "gradle_build/use_gradle_build":
			_check(cfg.has_section_key(rel, k) and cfg.get_value(rel, k) == cfg.get_value(dbg, k), "presets agree on " + k)
	for k in cfg.get_section_keys(rel):
		if k.begins_with("permissions/") or k.begins_with("package/") or k.begins_with("version/"):
			_check(cfg.has_section_key(dbg, k), "debug preset also has " + k)
	_check(cfg.get_value(dbg, "package/unique_name") == "app.ix64.hexy.port", "package is app.ix64.hexy.port")
	for s in ["include_filter", "exclude_filter", "export_filter"]:
		_check(cfg.get_value("preset.0", s) == cfg.get_value("preset.1", s), "presets agree on " + s)
	# plugins: the plugin set is project.godot's, shared by both presets; no per-preset plugin keys
	for sec in [dbg, rel]:
		var own := false
		for k in cfg.get_section_keys(sec):
			if k.begins_with("plugins/"):
				own = true
		_check(not own or Array(cfg.get_section_keys(dbg)).filter(func(k): return k.begins_with("plugins/")) == Array(cfg.get_section_keys(rel)).filter(func(k): return k.begins_with("plugins/")), "plugins agree in " + sec)
	# release: bundle, no debug keystore, signed from the environment only
	_check(int(cfg.get_value(rel, "gradle_build/export_format", 0)) == 1, "release exports an AAB")
	_check(String(cfg.get_value("preset.1", "export_path", "")).ends_with(".aab"), "release export path is .aab")
	_check(not cfg.has_section_key(dbg, "gradle_build/export_format") or int(cfg.get_value(dbg, "gradle_build/export_format")) == 0, "debug stays an APK")
	_check(String(cfg.get_value("preset.0", "export_path", "")).ends_with(".apk"), "debug export path is .apk")
	for k in ["keystore/debug", "keystore/debug_user", "keystore/debug_password",
			"keystore/release", "keystore/release_user", "keystore/release_password"]:
		_check(String(cfg.get_value(rel, k, "")) == "", "release preset keeps " + k + " empty (environment only)")
		_check(String(cfg.get_value(dbg, k, "")) == "", "debug preset holds no key field " + k)
	_check(cfg.get_value(rel, "package/signed", false) == true, "release is signed")
	_check(String(cfg.get_value(rel, "version/name", "x")) == "" and String(cfg.get_value(dbg, "version/name", "x")) == "", "version/name empty in both (stamped from project.godot)")
	_check(int(cfg.get_value(rel, "version/code", -1)) == int(cfg.get_value(dbg, "version/code", -2)), "version/code equal in both")
	var f := FileAccess.open("res://export_presets.cfg", FileAccess.READ)
	var text := f.get_as_text()
	_check(text.find("keystore/release_password=\"") == -1 or text.find("keystore/release_password=\"\"") != -1, "no password text in the presets file")
	print("failures: ", fails)
	quit(1 if fails > 0 else 0)
