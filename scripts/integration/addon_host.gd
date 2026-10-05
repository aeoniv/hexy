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


func _init() -> void:
	topic = TopicScript.new()
	broker = BrokerScript.new()
	broker.autosave = false
	loader = Loader.new()
	loader.name = "HexyAddons"
	for path in AddonsScript.scan_paths():
		if not Loader.FIXTURES.has(path.get_base_dir().get_file()):
			installed.append(path)
	loader.load_all({"topic": topic, "broker": broker})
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
	for path in installed:
		var id: String = path.get_base_dir().get_file()
		if on_bus.has(id):
			out.append(_entry(on_bus[id], permissions))
		else:
			out.append({"id": id, "source": null, "doors": [], "version": null, "on": false,
				"missing": ["loader"], "why": "refused by the loader"})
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


## Every add-on off (the loader's detach_all, newest first, its doors back),
## then the loader and the broker freed. Idempotent.
func close() -> void:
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
