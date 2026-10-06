extends RefCounted
## (W-b) THE ADD-ONS, LOADED. The ring builds this when it starts and closes it
## when it closes. It builds the bus the add-ons need -- a HexyTopic of their
## own and a Broker for their doors (the only two keys any add-on reads from
## its bus: addons/hexy_*/addon.gd attach()) -- and hands it to the loader,
## HexyAddons.load_all (scripts/logic/senses/addons.gd), which scans
## res://addons/hexy_*/addon.gd and attaches each add-on; close() is the
## loader's detach_all.
##
## APART FROM THE BRAIN. Neither the brain (Character) nor the store is put on
## this bus: no add-on Sense reaches a line (ad1-addons.md "Lines": none did in
## the original either), and hexy_sight's attach Sense (an eye frame of 0.0,
## meta.source "none") must never reach the brain as a frame. The six lines
## are fed by the ring's actions (Senses.feed_addons), as before.
##
## THE TEST FIXTURE. addons/hexy_example is a mock by its own header (a
## made-up crowding number): the export leaves it out of the APK
## (export_presets.cfg exclude_filter, held by tests/android/test_apk_pack.gd),
## so a phone never scans it; on a desktop the loader below refuses it before
## it touches the bus (no door, no subscription). The add-on tests load it on
## their own loader.
##
## TICK KEY `addons` (entries()): one row per installed add-on --
##   {id, source, doors, version, on, missing, why}
## source: the one of the six sources (sight, sound, body, place, people,
## prompt) the add-on belongs to, read from the door its Sense fans out on
## ("/sense/<door>", its writes()), else from the first door it holds, through
## DOOR_SOURCE; null when none maps. on: attached, its permission held and its
## sensor read (a Sense on its own topic carrying a source other than "none").
## missing: [] when on, else any of "loader" (the loader refused it),
## "permission", "sensor"; why: the words, or null when on.

const AddonsScript = preload("res://scripts/logic/senses/addons.gd")
const TopicScript = preload("res://scripts/logic/mesh/topic.gd")
const BrokerScript = preload("res://scripts/logic/mesh/broker.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")
const AddonShareScript = preload("res://scripts/integration/addon_share.gd")

## (ad2) INSTALLING. An add-on reaches the phone as ONE FILE: the text of its
## addon.gd (the original installs no add-on from a file or a peer: its add-ons
## are scripts inside the app; D:/GitHub/hexy scripts/glass/app.gd:1216 gives
## "installing an addon" its own owner, never built). THE FILE DOOR: no picker
## for a file on the phone exists in the port (the store's downloads fetch over
## the network only, packs.gd), so the phone's own add-on files are the ones in
## `inbox` (user://addons/inbox/), listed. A file is checked (check_file, then
## _check_built on a staged copy) and only then written to
## <user_root>/hexy_<id>/addon.gd, where the loader scans (HexyAddons.extra_dirs),
## and attached at once: no restart. THE CHECK is the loader's own contract
## (addon.gd valid(), said here in words without its loud errors): the file name
## hexy_<id>.gd, at most MAX_FILE_BYTES, a script extending HexyAddon, its
## manifest's name the file's id, a door or a write, every write Sense or Act,
## every door, read and write a word, a version, no add-on of that id here, no
## door another holder holds. No signature exists in the port (who may sign an
## add-on is the owner's, B19 "Open"): the file's sha256 is its identity, and a
## file from a Hexy near must match the sha256 it was offered under. Building
## the script to read its manifest runs its _init, as the loader's scan does;
## nothing of it attaches before the check passes.
const MAX_FILE_BYTES: int = 65536
const ID_CHARS: String = "abcdefghijklmnopqrstuvwxyz0123456789_"

## DOOR -> SOURCE, from what each add-on's own file says it reads:
##   eye           sight   hexy_sight: DOOR "eye", organ "compound_eye"
##   barometer     place   hexy_baro: "a barometric altitude add-on" (a change
##                         of height is a change of place)
##   gps           place   hexy_ecoloc: DOOR_GPS, its own fix
##   mesh          people  hexy_ecoloc: DOOR_MESH, the Hexys near
##   peer_bearing  people  hexy_ecoloc: BEARING_DOOR, "where the other phones are"
##   wifi_csi      people  hexy_wificsi: "a room with something moving through
##                         it" (the original's README: "an indoor human
##                         presence detector")
##   wifi          people  hexy_example: "how crowded the wifi looks"
## No add-on in this build names sound, body or prompt.
const DOOR_SOURCE: Dictionary = {
	"eye": "sight", "barometer": "place", "gps": "place", "mesh": "people",
	"peer_bearing": "people", "wifi_csi": "people", "wifi": "people",
}
## DOOR -> the sense whose permission (and reader) it needs, as actions.gd
## permissions() names it. A door not here needs no permission.
const DOOR_PERMISSION: Dictionary = {"eye": "sight", "gps": "place", "mesh": "people"}


## The loader, refusing the test fixtures before they reach the bus.
class Loader extends HexyAddons:
	const FIXTURES: PackedStringArray = ["hexy_example"]

	func attach_one(addon: HexyAddon) -> bool:
		if addon != null and FIXTURES.has(addon.addon_name()):
			addon.free()
			return false
		return super.attach_one(addon)


var topic: RefCounted = null
var broker: Node = null
var loader: Node = null
## What the scan found when the ring started, the fixtures left out.
var installed: PackedStringArray = PackedStringArray()
## (ad2) Where installed add-ons live, and the phone's own add-on files.
var user_root: String = "user://addons/"
var inbox: String = "user://addons/inbox/"
## (ad2) The add-ons given and taken over the mesh (addon_share.gd).
var share = null


func _init(p_user_root: String = "user://addons/") -> void:
	user_root = p_user_root
	inbox = user_root.path_join("inbox")
	topic = TopicScript.new()
	broker = BrokerScript.new()
	broker.autosave = false
	loader = Loader.new()
	loader.name = "HexyAddons"
	loader.extra_dirs = PackedStringArray([user_root])
	var paths: PackedStringArray = AddonsScript.scan_paths()
	paths.append_array(AddonsScript.scan_paths_in(user_root))
	for path in paths:
		if not Loader.FIXTURES.has(path.get_base_dir().get_file()):
			installed.append(path)
	loader.load_all({"topic": topic, "broker": broker})
	share = AddonShareScript.new(self)
	ActionsScript._adopt(loader)  # in the tree: hexy_ecoloc expires its peers in _process


## The tick's `addons`: one row per installed add-on (see the header).
## `permissions` is actions.permissions() of this tick.
func entries(permissions: Dictionary) -> Array:
	var out: Array = []
	if not is_instance_valid(loader):
		return out
	var on_bus: Dictionary = {}
	for a in loader.addons():
		on_bus[a.addon_name()] = a
	var held: Dictionary = {}
	for path in installed:
		var id: String = path.get_base_dir().get_file()
		held[id] = true
		if on_bus.has(id):
			out.append(_entry(on_bus[id], permissions))
		else:
			out.append({"id": id, "source": null, "doors": [], "version": null, "on": false,
				"missing": ["loader"], "why": "refused by the loader"})
	# (ad2) An add-on a linked Hexy offers and this phone lacks: a row in its
	# source's hexagon, marked offer; its tap is the request.
	if share != null:
		for o: Dictionary in share.offers():
			if not held.has(String(o["id"])):
				out.append({"id": o["id"], "source": o["source"], "doors": [], "version": null,
					"on": false, "missing": ["install"], "why": "offered by a Hexy near",
					"offer": true, "hash": o["hash"], "peer": o["peer"]})
	return out


func _entry(a: HexyAddon, permissions: Dictionary) -> Dictionary:
	var doors: PackedStringArray = a.doors()
	var writes: PackedStringArray = a.writes()
	var missing: Array = []
	var whys: Array = []
	for d in doors:
		var sense: String = String(DOOR_PERMISSION.get(String(d), ""))
		if sense == "":
			continue
		var state: Variant = permissions.get(sense)
		if state == "no reader":
			_miss(missing, whys, "sensor", "no %s reader on this device" % sense)
		elif state != "granted" and state != "built in":
			_miss(missing, whys, "permission", "%s %s" % [sense, str(state) if state != null else "unknown"])
	var said: Dictionary = _last_said(writes)
	if said.is_empty():
		_miss(missing, whys, "sensor", "nothing read yet")
	elif _says_none(said):
		_miss(missing, whys, "sensor", "it reads no source")
	return {"id": a.addon_name(), "source": _source_of(writes, doors), "doors": Array(doors),
		"version": a.version(), "on": missing.is_empty(), "missing": missing,
		"why": " · ".join(PackedStringArray(whys)) if not whys.is_empty() else null}


static func _miss(missing: Array, whys: Array, kind: String, why: String) -> void:
	if not missing.has(kind):
		missing.append(kind)
	whys.append("%s missing: %s" % [kind, why])


## The latest Sense on any of the add-on's own topics; one with a real source
## first.
func _last_said(writes: PackedStringArray) -> Dictionary:
	var none: Dictionary = {}
	for w in writes:
		var m: Dictionary = topic.last(String(w))
		if m.is_empty():
			continue
		if not _says_none(m):
			return m
		none = m
	return none


## The add-on's own word that it has no source (hexy_baro's value.source,
## hexy_sight's meta.source).
static func _says_none(m: Dictionary) -> bool:
	var v: Variant = m.get("value")
	if v is Dictionary and (v as Dictionary).get("source") == "none":
		return true
	var meta: Variant = m.get("meta")
	return meta is Dictionary and (meta as Dictionary).get("source") == "none"


static func _source_of(writes: PackedStringArray, doors: PackedStringArray) -> Variant:
	for w in writes:
		var door: String = String(w).trim_prefix("/sense/")
		if String(w).begins_with("/sense/") and DOOR_SOURCE.has(door):
			return DOOR_SOURCE[door]
	for d in doors:
		if DOOR_SOURCE.has(String(d)):
			return DOOR_SOURCE[String(d)]
	return null


# -- (ad2) installing ---------------------------------------------------------

## The ids here: every add-on folder the scans find (fixtures included) and
## every installed one.
func ids() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for path in AddonsScript.scan_paths():
		out.append(path.get_base_dir().get_file())
	for path in installed:
		var id: String = path.get_base_dir().get_file()
		if not out.has(id):
			out.append(id)
	return out


## The phone's own add-on files in the inbox, sorted: hexy_*.gd.
func inbox_files() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for f: String in DirAccess.get_files_at(inbox):
		if f.begins_with(AddonsScript.FOLDER_PREFIX) and f.get_extension() == "gd":
			out.append(inbox.path_join(f))
	out.sort()
	return out


## The files this phone can give: each attached add-on whose text it can read
## (one packed into the app may not read as text on a phone), the fixtures
## never. [{id, name, bytes, source}]; source null when none maps.
func shareable() -> Array:
	var out: Array = []
	if not is_instance_valid(loader):
		return out
	var on_bus: Dictionary = {}
	for a in loader.addons():
		on_bus[a.addon_name()] = a
	for path in installed:
		var id: String = path.get_base_dir().get_file()
		if not on_bus.has(id):
			continue
		var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
		if bytes.is_empty() or bytes.size() > MAX_FILE_BYTES:
			continue
		var a: HexyAddon = on_bus[id]
		out.append({"id": id, "name": id + ".gd", "bytes": bytes, "source": _source_of(a.writes(), a.doors())})
	return out


## Every add-on file in the inbox whose id is not here yet, installed:
## [{ok, id, reason, hash}] per file, [] when the inbox holds none new.
func install_inbox() -> Array:
	var out: Array = []
	var here: PackedStringArray = ids()
	for path in inbox_files():
		if here.has(path.get_file().get_basename()):
			continue
		out.append(install_bytes(path.get_file(), FileAccess.get_file_as_bytes(path)))
	return out


## One add-on file in: checked, written where the loader reads, attached.
## `want_hash`, when given, is the sha256 it was offered under.
## {ok, id, reason, hash}.
func install_bytes(name: String, bytes: PackedByteArray, want_hash: String = "") -> Dictionary:
	var id: String = name.get_basename()
	var h: String = AddonShareScript.hash_of(bytes)
	var bad: String = check_file(name, bytes)
	if bad == "" and want_hash != "" and h != want_hash:
		bad = "its sha256 is not the one offered"
	if bad != "":
		return {"ok": false, "id": id, "reason": bad, "hash": h}
	var staged: String = user_root.path_join(".staging").path_join(id).path_join(AddonsScript.ENTRY_FILE)
	var made: Variant = _build(staged, bytes)
	bad = _check_built(made, id)
	if made is Node and is_instance_valid(made):
		(made as Node).free()
	DirAccess.remove_absolute(staged)
	DirAccess.remove_absolute(staged.get_base_dir())
	if bad != "":
		return {"ok": false, "id": id, "reason": bad, "hash": h}
	var final: String = user_root.path_join(id).path_join(AddonsScript.ENTRY_FILE)
	var built: Variant = _build(final, bytes)
	if not (built is HexyAddon) or not loader.attach_one(built as HexyAddon):
		return {"ok": false, "id": id, "reason": "the loader refused it", "hash": h}
	installed.append(final)
	return {"ok": true, "id": id, "reason": "", "hash": h}


## The checks a file's name and text pass before anything is built: "" or the
## reason.
func check_file(name: String, bytes: PackedByteArray) -> String:
	var id: String = name.get_basename()
	if name.get_extension() != "gd" or not id.begins_with(AddonsScript.FOLDER_PREFIX) or id.length() <= AddonsScript.FOLDER_PREFIX.length():
		return "not an add-on file (hexy_<name>.gd)"
	for c: String in id:
		if not ID_CHARS.contains(c):
			return "not an add-on file (hexy_<name>.gd)"
	if bytes.is_empty() or bytes.size() > MAX_FILE_BYTES:
		return "its size is not 1 to %d bytes" % MAX_FILE_BYTES
	if ids().has(id):
		return "%s is already here" % id
	var text: String = bytes.get_string_from_utf8()
	if not text.contains("extends HexyAddon") and not text.contains("extends \"res://scripts/logic/senses/addon.gd\""):
		return "not a script extending HexyAddon"
	return ""


## The script written at `path` and built; null when it does not load.
static func _build(path: String, bytes: PackedByteArray) -> Variant:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return null
	f.store_buffer(bytes)
	f.close()
	var script: Script = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Script
	if script == null or not script.can_instantiate():
		return null
	return script.new()


## A built add-on's manifest against the contract, quietly (the loader's
## valid() pushes its errors; this gives the first reason in words): "" or it.
func _check_built(made: Variant, id: String) -> String:
	if not (made is HexyAddon):
		return "not a script extending HexyAddon"
	var a: HexyAddon = made
	if String(a.manifest().get("name", "")) != id:
		return "its manifest's name is not %s" % id
	if a.doors().is_empty() and a.writes().is_empty():
		return "it opens no door and writes nothing"
	if not a.writes_valid():
		return "it writes outside Sense and Act (%s)" % ", ".join(a.writes())
	for list: PackedStringArray in [a.doors(), a.reads(), a.writes()]:
		for w: String in list:
			if w.strip_edges() == "" or w.length() > 64:
				return "a door or topic of its manifest is not a word"
	if a.version().strip_edges() == "":
		return "its manifest has no version"
	for d: String in a.doors():
		var owner: String = String(broker.holder(d)) if is_instance_valid(broker) else ""
		if owner != "" and owner != id:
			return "it wants door %s, %s holds it" % [d, owner]
	return ""


## Every add-on off (the loader's detach_all, newest first, its doors back),
## then the loader and the broker freed. Idempotent.
func close() -> void:
	if share != null:
		share.close()
	if is_instance_valid(loader):
		loader.detach_all()
		if loader.get_parent() != null:
			loader.queue_free()
		else:
			loader.free()
	loader = null
	if is_instance_valid(broker):
		broker.free()
	broker = null
