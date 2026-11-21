extends RefCounted
## (gd6, owner: "BODY slot = gesture remote configuration") THE USER'S GESTURE MAP.
##
## gesture -> {action, on, target}; target "me" (this phone) or "friend" (the nearest linked
## phone, only remote_cmd.gd ALLOW actions). Saved as JSON at PATH (user://); a missing or broken
## file is the default (body_remote.gd STARTER on, the added gestures off). body_remote reads
## current() on every fire; save() refreshes the cache, so a change on Learn lands on Live at once.
##
## Pure apart from the one file; a test points `path` elsewhere.

const ME: String = "me"
const FRIEND: String = "friend"
const DEFAULT_PATH: String = "user://body_remote.json"

## Every gesture, in the order Learn lists them, with its range (near = a hand, far = the arms).
const GESTURES: Array = [
	["open_palm", "near"], ["fist", "near"], ["thumbs_up", "near"], ["thumbs_down", "near"],
	["peace", "near"], ["point_up", "near"], ["ok", "near"], ["call_me", "near"],
	["both_up", "far"], ["one_up", "far"], ["crossed", "far"], ["t_pose", "far"],
	["hands_on_head", "far"], ["arm_left", "far"], ["arm_right", "far"], ["wave", "far"]]
## The words Learn shows.
const WORDS: Dictionary = {"open_palm": "palm", "fist": "fist", "thumbs_up": "thumb up", "thumbs_down": "thumb down",
	"peace": "peace", "point_up": "point up", "ok": "ok", "call_me": "call me", "both_up": "arms up", "one_up": "one up",
	"crossed": "crossed", "t_pose": "T pose", "hands_on_head": "on head", "arm_left": "arm left", "arm_right": "arm right", "wave": "wave"}
## Only the actions really wired (live_glass.gd run_action / send_remote).
const ACTIONS_ME: PackedStringArray = ["sound", "vibrate", "torch", "photo", "song", "rest", "cast", "find"]
const ACTIONS_FRIEND: PackedStringArray = ["sound", "vibrate", "torch", "photo"]
## The added gestures start off, each with a suggested action.
const ADDED: Dictionary = {"thumbs_down": "rest", "peace": "photo", "point_up": "torch", "ok": "cast", "call_me": "vibrate",
	"t_pose": "cast", "hands_on_head": "find", "arm_left": "sound", "arm_right": "vibrate", "wave": "sound"}

static var path: String = DEFAULT_PATH
static var _cache: Dictionary = {}


static func ids() -> PackedStringArray:
	var out := PackedStringArray()
	for g: Array in GESTURES:
		out.append(String(g[0]))
	return out


static func range_of(id: String) -> String:
	for g: Array in GESTURES:
		if String(g[0]) == id:
			return String(g[1])
	return ""


static func actions_for(target: String) -> PackedStringArray:
	return ACTIONS_FRIEND if target == FRIEND else ACTIONS_ME


## The default map: the starter set on (this phone), the added gestures off.
static func default_map() -> Dictionary:
	var Remote = load("res://scripts/logic/body/body_remote.gd")
	var out: Dictionary = {}
	for id: String in ids():
		if Remote.STARTER.has(id):
			out[id] = {"action": String(Remote.STARTER[id][0]), "on": true, "target": ME}
		else:
			out[id] = {"action": String(ADDED.get(id, "sound")), "on": false, "target": ME}
	return out


## One entry made valid: a known action for its target, a bool, a known target.
static func _clean(e: Variant, fallback: Dictionary) -> Dictionary:
	if not e is Dictionary:
		return fallback.duplicate()
	var d: Dictionary = e
	var target: String = String(d.get("target", fallback.target))
	if target != FRIEND:
		target = ME
	var action: String = String(d.get("action", fallback.action))
	if not actions_for(target).has(action):
		action = String(fallback.action) if actions_for(target).has(String(fallback.action)) else String(actions_for(target)[0])
	var on: Variant = d.get("on", fallback.on)
	return {"action": action, "on": on is bool and bool(on), "target": target}


static func load_map(p: String = "") -> Dictionary:
	var file: String = path if p == "" else p
	var out: Dictionary = default_map()
	if not FileAccess.file_exists(file):
		return out
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(file)) != OK:
		return out
	var parsed: Variant = json.data
	if not parsed is Dictionary:
		return out
	for id: String in ids():
		if (parsed as Dictionary).has(id):
			out[id] = _clean(parsed[id], out[id])
	if (parsed as Dictionary).get(CUSTOM) is Dictionary:
		var cs: Dictionary = {}
		for cid in (parsed[CUSTOM] as Dictionary):
			var e: Variant = parsed[CUSTOM][cid]
			if e is Dictionary and String((e as Dictionary).get("name", "")) != "":
				var c: Dictionary = _clean(e, {"action": "sound", "on": true, "target": ME})
				c["name"] = String(e.name)
				c["columns"] = (e as Dictionary).get("columns", []) if (e as Dictionary).get("columns") is Array else []
				cs[String(cid)] = c
		out[CUSTOM] = cs
	return out


static func save_map(map: Dictionary, p: String = "") -> bool:
	var file: String = path if p == "" else p
	var f := FileAccess.open(file, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(map, "\t"))
	f.close()
	if p == "" or p == path:
		_cache = map.duplicate(true)
	return true


## The map in use now (loaded once, refreshed by save_map / reset_cache).
static func current() -> Dictionary:
	if _cache.is_empty():
		_cache = load_map()
	return _cache


static func reset_cache() -> void:
	_cache = {}


# ── (gd6 gesture_learn) THE USER'S OWN GESTURES ───────────────────────────────
## Saved in the same file under CUSTOM: id -> {name, action, on, target, columns}, columns the
## fly-brain step columns (skills.gd record_examples / teach_window export records).
const CUSTOM: String = "_custom"
const CUSTOM_PREFIX: String = "my_"


static func customs() -> Dictionary:
	return current().get(CUSTOM, {}) if current().get(CUSTOM) is Dictionary else {}


static func is_custom(id: String) -> bool:
	return customs().has(id)


## The words for any gesture, built-in or the user's own.
static func word(id: String) -> String:
	if WORDS.has(id):
		return String(WORDS[id])
	return String((customs().get(id, {}) as Dictionary).get("name", id))


## A new own gesture saved (on, this phone). {ok, id, line}.
static func add_custom(name: String, action: String, columns: Array, target: String = ME, kind: String = "gesture", sign: int = -1) -> Dictionary:
	var map: Dictionary = current().duplicate(true)
	var cs: Dictionary = map.get(CUSTOM, {}) if map.get(CUSTOM) is Dictionary else {}
	var n: int = 1
	while cs.has("%s%d" % [CUSTOM_PREFIX, n]):
		n += 1
	var id: String = "%s%d" % [CUSTOM_PREFIX, n]
	var e: Dictionary = _clean({"action": action, "on": true, "target": target}, {"action": "sound", "on": true, "target": ME})
	e["name"] = name
	e["columns"] = columns
	e["kind"] = kind  # (b176) "gesture" (moving) or "pose" (the body held)
	if sign >= 0:
		e["sign"] = sign  # (b176) Havata's sign of the pose (havata_sign.gd mask, 0..63)
	cs[id] = e
	map[CUSTOM] = cs
	save_map(map)
	return {"ok": true, "id": id, "line": line_of(id, e)}


## The learned columns of an own gesture replaced (after a reward). false: no such gesture.
static func set_columns(id: String, columns: Array) -> bool:
	var map: Dictionary = current().duplicate(true)
	if not (map.get(CUSTOM) is Dictionary and (map[CUSTOM] as Dictionary).has(id)):
		return false
	map[CUSTOM][id]["columns"] = columns
	return save_map(map)


static func remove_custom(id: String) -> bool:
	var map: Dictionary = current().duplicate(true)
	if not (map.get(CUSTOM) is Dictionary and (map[CUSTOM] as Dictionary).has(id)):
		return false
	(map[CUSTOM] as Dictionary).erase(id)
	return save_map(map)


## One change: {ok, line} with Hexy's one-line confirmation. what = action | on | target.
static func change(id: String, what: String, value: Variant) -> Dictionary:
	var own: bool = is_custom(id)
	if not ids().has(id) and not own:
		return {"ok": false, "line": "No such gesture."}
	var map: Dictionary = current().duplicate(true)
	var e: Dictionary = map[CUSTOM][id] if own else map[id]
	match what:
		"action":
			if not actions_for(String(e.target)).has(String(value)):
				return {"ok": false, "line": "%s cannot do %s on a friend's phone." % [word(id).capitalize(), String(value)]}
			e["action"] = String(value)
			e["on"] = true
		"on":
			e["on"] = value == true
		"target":
			e["target"] = FRIEND if String(value) == FRIEND else ME
			if not actions_for(String(e.target)).has(String(e.action)):
				e["action"] = String(actions_for(String(e.target))[0])
		_:
			return {"ok": false, "line": "Not a setting."}
	if own:
		map[CUSTOM][id] = e
	else:
		map[id] = e
	save_map(map)
	return {"ok": true, "line": line_of(id, e)}


static func line_of(id: String, e: Dictionary) -> String:
	if not bool(e.get("on", false)):
		return "%s is off." % word(id).capitalize()
	return "%s: %s on %s." % [word(id).capitalize(), String(e.action), "a friend's phone" if String(e.target) == FRIEND else "this phone"]
