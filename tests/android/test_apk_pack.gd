extends SceneTree
## THE BRAIN PACK SHIPS INSIDE THE APP (build-order step B2).
##
## The rebuilt pack (res://packs/ffbrain-flywire-v2) is plain files Godot does
## not import (weights.csr, SHA256SUMS, CREDITS.txt, the two JSON files), so
## the "all_resources" export leaves them out unless the preset's
## include_filter names the folder. Whatever the pack holds when the export
## runs is what the APK must carry, byte for byte.
##
## TWO HALVES.
##   1. The preset half runs everywhere, in the gate: export_presets.cfg
##      includes every file of the pack folder and excludes none of them.
##   2. The APK half opens the built APK (HEXY_APK, or the one
##      tools/android/export_apk.sh last built: build/android/last_apk.txt)
##      and finds each pack file under assets/ with the same bytes. The export
##      script runs this file with HEXY_REQUIRE_BUILD=1, where no APK is a
##      FAIL; in the gate, no APK is a SKIP line.

const PACK_DIR := "res://packs/ffbrain-flywire-v2"
const PRESETS := "res://export_presets.cfg"
const LAST_APK := "res://build/android/last_apk.txt"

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
	print("\n--- THE BRAIN PACK INSIDE THE APK (B2) ---")
	var files := _pack_files(PACK_DIR)
	check(not files.is_empty(), "the pack folder %s holds files (%d)" % [PACK_DIR, files.size()])
	_preset_half(files)
	_filter_matcher_on_fixtures()
	_apk_half(files)
	print("--- %d checks, %d failures ---" % [_checks, _fails])
	quit(0 if _fails == 0 else 1)


## Every file under `dir`, as paths relative to res:// ("packs/.../x").
static func _pack_files(dir: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var todo: Array = [dir]
	while not todo.is_empty():
		var d := String(todo.pop_back())
		var da := DirAccess.open(d)
		if da == null:
			continue
		da.include_hidden = false
		for sub in da.get_directories():
			todo.append(d.path_join(sub))
		for f in da.get_files():
			out.append(d.path_join(f).trim_prefix("res://"))
	out.sort()
	return out


## Godot's export filter: comma-separated globs, each matched against the
## res-relative path (and its res:// form), case-insensitive.
static func _matches(filter: String, rel: String) -> bool:
	for raw in filter.split(","):
		var f := raw.strip_edges()
		if f == "":
			continue
		if rel.matchn(f) or ("res://" + rel).matchn(f) or rel.matchn(f.trim_prefix("res://")):
			return true
	return false


func _preset_half(files: PackedStringArray) -> void:
	print("--- export_presets.cfg carries the pack ---")
	var cfg := ConfigFile.new()
	check(cfg.load(PRESETS) == OK, "export_presets.cfg reads")
	var include := String(cfg.get_value("preset.0", "include_filter", ""))
	var exclude := String(cfg.get_value("preset.0", "exclude_filter", ""))
	print("include_filter=\"%s\" exclude_filter=\"%s\"" % [include, exclude])
	for rel in files:
		check(_matches(include, rel), "%s is in the include_filter" % rel)
		check(not _matches(exclude, rel), "%s is not in the exclude_filter" % rel)
	# The add-on hexy_example is a mock by its own header (a made-up crowding
	# number, called by nothing): it stays in the tree as the fixture of the
	# add-on tests and is not shipped. Every other script add-on still is.
	var mock := _pack_files("res://addons/hexy_example")
	check(mock.has("addons/hexy_example/addon.gd"), "the mock add-on stays in the tree as a test fixture (%d files)" % mock.size())
	for rel in mock:
		check(_matches(exclude, rel), "%s is in the exclude_filter: the mock is not shipped" % rel)
	var shipped := 0
	var addons_dir := DirAccess.open("res://addons")
	var folders: PackedStringArray = addons_dir.get_directories() if addons_dir != null else PackedStringArray()
	for folder in folders:
		if folder.begins_with("hexy_") and folder != "hexy_example":
			shipped += 1
			check(not _matches(exclude, "addons/%s/addon.gd" % folder), "addons/%s/addon.gd is not in the exclude_filter: it ships" % folder)
	check(shipped >= 4, "the real script add-ons are all still shipped (%d)" % shipped)


func _filter_matcher_on_fixtures() -> void:
	# The matcher above must refuse what an export would leave out.
	check(not _matches("", "packs/ffbrain-flywire-v2/weights.csr"), "an empty include_filter carries no pack file")
	check(not _matches("packs/ffbrain-flywire-v1/*", "packs/ffbrain-flywire-v2/weights.csr"),
		"a filter naming another pack does not carry this one")
	check(_matches("build/*, packs/*", "packs/ffbrain-flywire-v2/weights.csr"), "a list of filters is read item by item")


func _apk_half(files: PackedStringArray) -> void:
	print("--- the built APK ---")
	var required := OS.get_environment("HEXY_REQUIRE_BUILD") == "1"
	var apk := OS.get_environment("HEXY_APK")
	if apk == "" and FileAccess.file_exists(LAST_APK):
		apk = FileAccess.get_file_as_string(LAST_APK).strip_edges()
	if apk == "" or not FileAccess.file_exists(apk):
		if required:
			check(false, "an APK to read (HEXY_APK or build/android/last_apk.txt): '%s' (HEXY_REQUIRE_BUILD=1)" % apk)
		else:
			print("SKIP: no built APK on this machine ('%s'); tools/android/export_apk.sh runs this file against the APK it builds" % apk)
		return
	var zip := ZIPReader.new()
	if zip.open(apk) != OK:
		check(false, "the APK opens as a zip: %s" % apk)
		return
	print("reading %s" % apk)
	var inside: Dictionary = {}
	for name in zip.get_files():
		if String(name).begins_with("assets/packs/"):
			inside[String(name)] = true
	var names: Array = inside.keys()
	names.sort()
	for n in names:
		print("  in the APK: %s" % n)
	for rel in files:
		var entry := "assets/" + rel
		var there := inside.has(entry)
		check(there, "%s is inside the APK" % entry)
		if there:
			var want := FileAccess.get_file_as_bytes("res://" + rel)
			var got := zip.read_file(entry)
			check(got.size() == want.size() and _sha256(got) == _sha256(want),
				"%s holds the tree's bytes (%d bytes)" % [entry, want.size()])
	zip.close()


static func _sha256(bytes: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish().hex_encode()
