extends RefCounted
## (b205 A3, owner 2026-12-03: "commands are found by doing; each new one appears as a
## hexagon, like a reward") LIVE'S COMMANDS, ONE CATALOGUE. Every shape that can command Hexy
## exists here once, whatever source reads it:
##   hand / body  body_remote.gd's shapes (remote_map.gd GESTURES: near = a hand, far = the arms)
##   own          the user's own moves taught on Learn (remote_map.gd customs, gesture_skill.gd)
##   sense        a saved skill's trigger (trigger.gd), "sense:<key>"
##   stance       a held still stance (static_pose.gd + havata_sign.gd): it sets the Sun's hexagram
## and every one of them runs one action from ONE merged list (remote_map.gd ACTIONS_ME; the
## photo is the shot). The first fire of an id is its discovery: it lands on the ring, new
## (gold) until it is tapped or NEW_MS has passed, then lit.
## Pure apart from the one file at `path` (a test points it elsewhere).

const RemoteMap = preload("res://scripts/logic/body/remote_map.gd")

const DEFAULT_PATH: String = "user://commands.json"
const NEW_MS: int = 60000
const STANCE: String = "stance"
const SENSE_PREFIX: String = "sense:"
## The stance's own action: the held stance's hexagram goes to the Sun.
const SUN: String = "sun"
## The short word a cell carries.
const SHORT: Dictionary = {"open_palm": "palm", "fist": "fist", "thumbs_up": "thumb", "thumbs_down": "down",
	"peace": "peace", "point_up": "point", "ok": "ok", "call_me": "call", "both_up": "arms", "one_up": "arm",
	"crossed": "cross", "t_pose": "T", "hands_on_head": "head", "arm_left": "left", "arm_right": "right",
	"wave": "wave", STANCE: "pose"}
## The action's word (one list: photo is the shot).
const ACTION_WORDS: Dictionary = {"sound": "sound", "vibrate": "buzz", "torch": "torch", "photo": "shot",
	"song": "song", "rest": "rest", "cast": "cast", "find": "find", SUN: "sun"}
const WORD_MAX: int = 5

static var path: String = DEFAULT_PATH
static var _cache: Variant = null


## The merged action list every command picks from.
static func actions() -> PackedStringArray:
	return RemoteMap.ACTIONS_ME


static func action_word(a: String) -> String:
	return String(ACTION_WORDS.get(a, a))


## The source of an id: hand, body, own, sense, stance ("" unknown).
static func source_of(id: String) -> String:
	if id == STANCE:
		return "stance"
	if id.begins_with(SENSE_PREFIX):
		return "sense"
	if id.begins_with(RemoteMap.CUSTOM_PREFIX):
		return "own"
	match RemoteMap.range_of(id):
		"near":
			return "hand"
		"far":
			return "body"
	return ""


static func word(id: String) -> String:
	if SHORT.has(id):
		return String(SHORT[id])
	if id.begins_with(SENSE_PREFIX):
		return id.substr(SENSE_PREFIX.length()).left(WORD_MAX)
	var cs: Dictionary = RemoteMap.customs()
	if cs.get(id) is Dictionary:
		return String((cs[id] as Dictionary).get("name", id)).left(WORD_MAX)
	return id.left(WORD_MAX)


static func _load() -> Dictionary:
	if _cache is Dictionary:
		return _cache
	var out: Dictionary = {"found": []}
	if FileAccess.file_exists(path):
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if d is Dictionary and (d as Dictionary).get("found") is Array:
			for e: Variant in d["found"]:
				if e is Dictionary and String((e as Dictionary).get("id", "")) != "":
					out.found.append({"id": String(e.id), "ms": int(e.get("ms", 0)), "new": bool(e.get("new", false))})
	_cache = out
	return out


static func _save(d: Dictionary) -> void:
	_cache = d
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(d, "\t"))
		f.close()


static func reset_cache() -> void:
	_cache = null


## The ids found, in the order they were found.
static func found_ids() -> PackedStringArray:
	var out := PackedStringArray()
	for e: Dictionary in _load().found:
		out.append(String(e.id))
	return out


static func is_found(id: String) -> bool:
	return found_ids().has(id)


## A fire of `id`: true the first time (its discovery). A shape off in the user's map is
## switched on with its suggested action: found by doing, it now works.
static func discover(id: String, now_ms: int) -> bool:
	if id == "" or source_of(id) == "" or is_found(id):
		return false
	var d: Dictionary = _load()
	d.found.append({"id": id, "ms": now_ms, "new": true})
	_save(d)
	var m: Dictionary = RemoteMap.current().duplicate(true)
	if m.get(id) is Dictionary and not bool((m[id] as Dictionary).get("on", false)):
		(m[id] as Dictionary)["on"] = true
		RemoteMap.save_map(m)
	return true


## New (gold): found inside NEW_MS and not yet tapped.
static func is_new(id: String, now_ms: int) -> bool:
	for e: Dictionary in _load().found:
		if String(e.id) == id:
			return bool(e.new) and now_ms - int(e.ms) < NEW_MS
	return false


## The cell was looked at: lit from now on.
static func seen(id: String) -> void:
	var d: Dictionary = _load()
	for e: Dictionary in d.found:
		if String(e.id) == id and bool(e.new):
			e["new"] = false
			_save(d)
			return


## What `id` does now.
static func action_of(id: String) -> String:
	if id == STANCE:
		return SUN
	var m: Dictionary = RemoteMap.current()
	if m.get(id) is Dictionary:
		return String((m[id] as Dictionary).get("action", ""))
	var cs: Dictionary = RemoteMap.customs()
	if cs.get(id) is Dictionary:
		return String((cs[id] as Dictionary).get("action", ""))
	return ""


## The choices a cell offers: the merged list (the stance keeps the Sun; a sense trigger runs
## its own skill).
static func choices(id: String) -> PackedStringArray:
	match source_of(id):
		"hand", "body", "own":
			return actions()
	return PackedStringArray()


## `id` now runs `action` (one of choices(id)); false when it cannot.
static func set_action(id: String, action: String) -> bool:
	if not choices(id).has(action):
		return false
	var m: Dictionary = RemoteMap.current().duplicate(true)
	if m.get(id) is Dictionary:
		(m[id] as Dictionary)["action"] = action
		(m[id] as Dictionary)["on"] = true
		(m[id] as Dictionary)["target"] = RemoteMap.ME
		return RemoteMap.save_map(m)
	if (m.get(RemoteMap.CUSTOM) as Dictionary).get(id) is Dictionary:
		(m[RemoteMap.CUSTOM][id] as Dictionary)["action"] = action
		return RemoteMap.save_map(m)
	return false


## The ring's cells: [{id, word, gold}] in the order found.
static func cells(now_ms: int) -> Array:
	var out: Array = []
	for id: String in found_ids():
		out.append({"id": id, "word": word(id), "gold": is_new(id, now_ms)})
	return out
