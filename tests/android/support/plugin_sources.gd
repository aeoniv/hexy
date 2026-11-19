extends RefCounted
## What the port's three Android plugins are, read from their own source
## (build-order step B2): the singleton name, the init class, the version,
## the methods Godot can call, which ones project.godot turns on, and where
## each permission is declared. Read from the files, never restated, so a
## test built on it cannot drift from the code it checks.

const AndroidXml := preload("res://tests/android/support/android_xml.gd")

## The closed list: android_plugin/settings.gradle.kts includes exactly these.
## (pv1) the original's voice and body plugins join.
const MODULES: PackedStringArray = ["ixmnn", "ixmesh", "ixloc",
	"ixvoice", "ixbody", "ixcap", "ixar"]

## The meta-data prefix Godot's plugin registry looks for. Without the line
## the AAR ships and Engine.has_singleton() is false, silently
## (ix64-hexy android_plugin/README.md lines 252 to 257).
const META_PREFIX := "org.godotengine.plugin.v2."


static func _read(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	return FileAccess.get_file_as_string(path)


## Every .kt file under the module's src/main/kotlin, concatenated per file.
static func kotlin_files(module: String) -> Dictionary:
	var out: Dictionary = {}
	var root := "res://android_plugin/%s/src/main/kotlin" % module
	var todo: Array = [root]
	while not todo.is_empty():
		var dir := String(todo.pop_back())
		var d := DirAccess.open(dir)
		if d == null:
			continue
		for sub in d.get_directories():
			todo.append(dir + "/" + sub)
		for f in d.get_files():
			if f.ends_with(".kt"):
				out[dir + "/" + f] = FileAccess.get_file_as_string(dir + "/" + f)
	return out


## {singleton, init_class, version, methods: PackedStringArray, manifest_path}
## from the Kotlin and the module manifest. Empty strings when not found.
static func describe(module: String) -> Dictionary:
	var info := {"module": module, "singleton": "", "init_class": "", "version": "",
		"methods": PackedStringArray(),
		"manifest_path": "res://android_plugin/%s/src/main/AndroidManifest.xml" % module}
	var re_pkg := RegEx.create_from_string("(?m)^package\\s+([\\w.]+)")
	var re_class := RegEx.create_from_string("class\\s+(\\w+)\\s*\\([^)]*\\)\\s*:\\s*GodotPlugin")
	var re_name := RegEx.create_from_string("getPluginName\\(\\)\\s*=\\s*\"([^\"]+)\"")
	var re_ver := RegEx.create_from_string("PLUGIN_VERSION\\s*=\\s*\"([^\"]+)\"")
	var re_fun := RegEx.create_from_string("@UsedByGodot\\s+(?:@\\w+(?:\\([^)]*\\))?\\s+)*fun\\s+(\\w+)")
	var methods: PackedStringArray = PackedStringArray()
	var files := kotlin_files(module)
	var paths: Array = files.keys()
	paths.sort()
	for path in paths:
		var src := String(files[path])
		var c := re_class.search(src)
		if c != null and info["init_class"] == "":
			var p := re_pkg.search(src)
			info["init_class"] = (p.get_string(1) + "." if p != null else "") + c.get_string(1)
		var n := re_name.search(src)
		if n != null and info["singleton"] == "":
			info["singleton"] = n.get_string(1)
		var v := re_ver.search(src)
		if v != null and info["version"] == "":
			info["version"] = v.get_string(1)
		for m in re_fun.search_all(src):
			if not methods.has(m.get_string(1)):
				methods.append(m.get_string(1))
	info["methods"] = methods
	return info


## The modules project.godot turns on: [editor_plugins] enabled.
static func enabled() -> PackedStringArray:
	var on: PackedStringArray = PackedStringArray()
	var list: Variant = ProjectSettings.get_setting("editor_plugins/enabled", PackedStringArray())
	for entry in (list as PackedStringArray):
		for m in MODULES:
			if String(entry) == "res://addons/%s/plugin.cfg" % m:
				on.append(m)
	return on


## The meta-data line of a manifest text for a singleton: its value, or ""
## when the line is missing.
static func meta_value(manifest_text: String, singleton: String) -> String:
	for e in AndroidXml.find(AndroidXml.elements(manifest_text), "application/meta-data"):
		var a: Dictionary = (e as Dictionary)["attrs"]
		if String(a.get("android:name", "")) == META_PREFIX + singleton:
			return String(a.get("android:value", ""))
	return ""


## The text returned by an export plugin's _get_android_manifest_element_contents.
static func export_fragment(module: String) -> String:
	var src := _read("res://addons/%s/export_plugin.gd" % module)
	var at := src.find("func _get_android_manifest_element_contents")
	if at == -1:
		return ""
	var open := src.find("\"\"\"", at)
	if open == -1:
		return ""
	var close := src.find("\"\"\"", open + 3)
	return src.substr(open + 3, close - open - 3)


## Godot's export preset permissions that are on, as Android names.
static func preset_permissions() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var cfg := ConfigFile.new()
	if cfg.load("res://export_presets.cfg") != OK:
		return out
	for key in cfg.get_section_keys("preset.0.options"):
		if String(key).begins_with("permissions/") and bool(cfg.get_value("preset.0.options", key, false)):
			if String(key) == "permissions/custom_permissions":
				continue
			out.append("android.permission." + String(key).trim_prefix("permissions/").to_upper())
	return out


## Every place a permission is declared in the source tree, on or off:
## {permission: [{source, attrs}]}. Sources: "export_presets.cfg",
## "addons/<m>/export_plugin.gd", "android_plugin/<m>/src/main/AndroidManifest.xml".
static func declarations() -> Dictionary:
	var out: Dictionary = {}
	for p in preset_permissions():
		out[p] = [{"source": "export_presets.cfg", "module": "", "attrs": {}}]
	for m in MODULES:
		var frag := AndroidXml.fragment_permissions(export_fragment(m))
		for p in frag:
			for attrs in (frag[p] as Array):
				if not out.has(p):
					out[p] = []
				(out[p] as Array).append({"source": "addons/%s/export_plugin.gd" % m, "module": m, "attrs": attrs})
		var man := AndroidXml.permissions(AndroidXml.elements(_read("res://android_plugin/%s/src/main/AndroidManifest.xml" % m)))
		for p in man:
			for attrs in (man[p] as Array):
				if not out.has(p):
					out[p] = []
				(out[p] as Array).append({"source": "android_plugin/%s/src/main/AndroidManifest.xml" % m, "module": m, "attrs": attrs})
	return out


## The AndroidManifest.xml inside a staged AAR, or "" when there is no AAR.
static func aar_manifest(module: String, flavour: String) -> String:
	var path := "res://addons/%s/bin/%s/%s-%s.aar" % [module, flavour, module, flavour]
	if not FileAccess.file_exists(path):
		return ""
	var zip := ZIPReader.new()
	if zip.open(ProjectSettings.globalize_path(path)) != OK:
		return ""
	var bytes := zip.read_file("AndroidManifest.xml")
	zip.close()
	return bytes.get_string_from_utf8()
