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
## `inbox` (user://addons/inbox/), listed.
## THE CHECK, BEFORE ANYTHING RUNS (stage): the file name hexy_<id>.gd, at most
## MAX_FILE_BYTES, a script extending HexyAddon, and its manifest READ FROM THE
## TEXT, never built (read_manifest: the bodies of doors(), reads(), writes(),
## version() must each be one return of strings and the file's own string
## consts, evaluated with nothing else in reach; anything else is refused). The
## loader's contract on that manifest (addon.gd valid(), in words): a door or a
## write, every write Sense or Act, every door, read and write a word, a
## version, no addon_name of its own, no add-on of that id here or waiting, no
## door another holder holds. No signature exists in the port (B19 "Open"): the
## sha256 is the file's identity, and a file from a Hexy near must match the
## sha256 it was offered under.
## THE ASK (the default while B19's open question stays open): a file that
## passes is only STAGED, at <user_root>/.staging/<id>/addon.gd (outside the
## loader's scan), and Hexy asks in the chat with one bubble and the chip
## "install" (act addon_install_accept {id}); no tap leaves it waiting. The tap
## writes it to <user_root>/hexy_<id>/addon.gd, where the loader scans
## (HexyAddons.extra_dirs), and attaches it at once: only now is the script
## built and run. A refused attach removes that file. A staged copy is dropped
## after STAGED_MS.
const MAX_FILE_BYTES: int = 65536
const ID_CHARS: String = "abcdefghijklmnopqrstuvwxyz0123456789_"
const STAGED_MS: int = 86_400_000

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
## (ad2) id -> what waits for the person's tap (see stage()).
var _staged: Dictionary = {}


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
	if not DirAccess.dir_exists_absolute(inbox):
		return out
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


## Every add-on file in the inbox whose id is not here or waiting, staged:
## [{ok, id, reason, hash}] per file, [] when the inbox holds none new.
func install_inbox(now_ms: int = 0) -> Array:
	var out: Array = []
	var here: PackedStringArray = ids()
	for path in inbox_files():
		var id: String = path.get_file().get_basename()
		if here.has(id) or _staged.has(id):
			continue
		out.append(stage(path.get_file(), FileAccess.get_file_as_bytes(path), "", "", now_ms))
	return out


## One add-on file in, checked from its text and STAGED (nothing built, nothing
## run, nothing where the loader scans). `want_hash`, when given, is the sha256
## it was offered under; `from` the peer that gave it ("" for a file).
## {ok, id, reason, hash}.
func stage(name: String, bytes: PackedByteArray, want_hash: String = "", from: String = "", now_ms: int = 0) -> Dictionary:
	var id: String = name.get_basename()
	var h: String = AddonShareScript.hash_of(bytes)
	var bad: String = check_file(name, bytes)
	if bad == "" and want_hash != "" and h != want_hash:
		bad = "its sha256 is not the one offered"
	var m: Dictionary = {}
	if bad == "":
		m = read_manifest(bytes.get_string_from_utf8())
		bad = String(m["why"]) if m.has("why") else check_manifest(m)
	if bad != "":
		return {"ok": false, "id": id, "reason": bad, "hash": h}
	if not _write(_staged_path(id), bytes):
		return {"ok": false, "id": id, "reason": "it could not be kept on this phone", "hash": h}
	_staged[id] = {"id": id, "hash": h, "from": from, "size": bytes.size(), "at_ms": now_ms,
		"source": _source_of(m["writes"], m["doors"])}
	return {"ok": true, "id": id, "reason": "", "hash": h}


## The add-ons waiting for the person's tap: [{id, hash, from, size, at_ms, source}].
func staged() -> Array:
	var out: Array = []
	var keys: Array = _staged.keys()
	keys.sort()
	for k: Variant in keys:
		out.append((_staged[k] as Dictionary).duplicate())
	return out


## The tap: the staged file written where the loader reads, built (its _init
## runs only now) and attached. A refused attach removes it again. {ok, id, reason}.
func attach_staged(id: String, now_ms: int = 0) -> Dictionary:
	expire_staged(now_ms)
	if not _staged.has(id):
		return {"ok": false, "id": id, "reason": "nothing waits under that name"}
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(_staged_path(id))
	drop_staged(id)
	if bytes.is_empty() or ids().has(id):
		return {"ok": false, "id": id, "reason": "it is no longer waiting"}
	var final: String = user_root.path_join(id).path_join(AddonsScript.ENTRY_FILE)
	var built: Variant = _build(final, bytes)
	if not (built is HexyAddon) or not loader.attach_one(built as HexyAddon):
		DirAccess.remove_absolute(final)
		DirAccess.remove_absolute(final.get_base_dir())
		return {"ok": false, "id": id, "reason": "the loader refused it"}
	installed.append(final)
	return {"ok": true, "id": id, "reason": ""}


func drop_staged(id: String) -> void:
	_staged.erase(id)
	var path: String = _staged_path(id)
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(path.get_base_dir())


## Staged copies STAGED_MS old or more dropped; their ids.
func expire_staged(now_ms: int) -> Array:
	var gone: Array = []
	for id: String in _staged.keys():
		if now_ms - int(_staged[id]["at_ms"]) >= STAGED_MS:
			gone.append(id)
			drop_staged(id)
	return gone


func _staged_path(id: String) -> String:
	return user_root.path_join(".staging").path_join(id).path_join(AddonsScript.ENTRY_FILE)


## The checks a file's name and text pass before its manifest is read: "" or
## the reason.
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
	if _staged.has(id):
		return "%s is already waiting" % id
	var text: String = bytes.get_string_from_utf8()
	if not text.begins_with("extends HexyAddon") and not text.begins_with("extends \"res://scripts/logic/senses/addon.gd\""):
		return "not a script extending HexyAddon"
	return ""


## THE MANIFEST FROM THE TEXT, nothing built: {doors, reads, writes, version}
## or {why}. Each of the four methods, when the file has it, is one
## `return <expression>` over string literals, the file's own string consts
## (top-level `const NAME := <expression>`, read in order) and
## PackedStringArray([...]); any other name in reach refuses the manifest. A
## method the file lacks is the contract's default (none; version "0").
static func read_manifest(text: String) -> Dictionary:
	var lines: PackedStringArray = text.replace("\r", "").split("\n")
	var consts: Dictionary = {}
	var const_re := RegEx.new()
	const_re.compile("^const\\s+([A-Za-z_][A-Za-z0-9_]*)\\s*(?::\\s*[A-Za-z]*\\s*)?:?=\\s*(.+)$")
	for l: String in lines:
		var c: RegExMatch = const_re.search(l)
		if c != null:
			var v: Variant = _eval(c.get_string(2), consts)
			if v is String or v is PackedStringArray:
				consts[c.get_string(1)] = v
	for l: String in lines:
		if l.begins_with("func addon_name("):
			return {"why": "it names itself (addon_name)"}
	var out: Dictionary = {"doors": PackedStringArray(), "reads": PackedStringArray(),
		"writes": PackedStringArray(), "version": "0"}
	for fn: String in ["doors", "reads", "writes", "version"]:
		var body: String = _body_of(lines, fn)
		if body == "":
			continue
		if not body.begins_with("return "):
			return {"why": "its manifest is not plain: %s()" % fn}
		var v: Variant = _eval(body.trim_prefix("return "), consts)
		if fn == "version" and v is String:
			out[fn] = v
		elif fn != "version" and v is PackedStringArray:
			out[fn] = v
		else:
			return {"why": "its manifest is not plain: %s()" % fn}
	return out


## The body of the top-level `func <fn>(`, its lines joined, comments out; ""
## when the file has no such method.
static func _body_of(lines: PackedStringArray, fn: String) -> String:
	var at: int = -1
	for i in range(lines.size()):
		if lines[i].begins_with("func %s(" % fn):
			at = i
			break
	if at < 0:
		return ""
	var parts: PackedStringArray = PackedStringArray()
	for i in range(at + 1, lines.size()):
		var l: String = lines[i]
		if l.strip_edges() == "" or l.strip_edges().begins_with("#"):
			continue
		if not (l.begins_with("\t") or l.begins_with(" ")):
			break
		parts.append(l.strip_edges())
	return " ".join(parts)


## One expression evaluated with only `consts` and PackedStringArray in reach;
## null when it names anything else or does not evaluate.
static func _eval(expr: String, consts: Dictionary) -> Variant:
	var strip := RegEx.new()
	strip.compile("\"(?:[^\"\\\\]|\\\\.)*\"")
	var bare: String = strip.sub(expr, "\"\"", true)
	if bare.contains("'") or bare.contains("$") or bare.contains("@") or bare.contains(":"):
		return null
	var word := RegEx.new()
	word.compile("[A-Za-z_][A-Za-z0-9_]*")
	for w: RegExMatch in word.search_all(bare):
		var name: String = w.get_string()
		if name != "PackedStringArray" and not consts.has(name):
			return null
	var comma := RegEx.new()
	comma.compile(",\\s*\\]")
	expr = comma.sub(expr, "]", true)
	var e := Expression.new()
	if e.parse(expr, PackedStringArray(consts.keys())) != OK:
		return null
	var v: Variant = e.execute(consts.values(), null, false, true)
	return null if e.has_execute_failed() else v


## The loader's contract on a manifest read from the text: "" or the reason.
func check_manifest(m: Dictionary) -> String:
	var doors: PackedStringArray = m["doors"]
	var writes: PackedStringArray = m["writes"]
	if doors.is_empty() and writes.is_empty():
		return "it opens no door and writes nothing"
	for t: String in writes:
		if not HexyAddon.write_topic_valid(t):
			return "it writes outside Sense and Act (%s)" % ", ".join(writes)
	for list: PackedStringArray in [doors, m["reads"] as PackedStringArray, writes]:
		for w: String in list:
			if w.strip_edges() == "" or w.length() > 64:
				return "a door or topic of its manifest is not a word"
	if String(m["version"]).strip_edges() == "":
		return "its manifest has no version"
	for d: String in doors:
		var owner: String = String(broker.holder(d)) if is_instance_valid(broker) else ""
		if owner != "":
			return "it wants door %s, %s holds it" % [d, owner]
	return ""


static func _write(path: String, bytes: PackedByteArray) -> bool:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(bytes)
	f.close()
	return true


## The script written at `path` and built (its _init runs: only at the tap);
## null when it does not load.
static func _build(path: String, bytes: PackedByteArray) -> Variant:
	if not _write(path, bytes):
		return null
	var script: Script = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Script
	if script == null or not script.can_instantiate():
		return null
	return script.new()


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
