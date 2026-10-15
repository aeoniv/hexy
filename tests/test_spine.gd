extends SceneTree
## One vocabulary: literal copies, unknown actions and repeated wire definitions fail.
## The controls exercise the scanner before it reads the production files.
const Spine = preload("res://scripts/logic/floor/spine.gd")
const SPINE_PATH: String = "res://scripts/logic/floor/spine.gd"
const ACTIONS_PATH: String = "res://scripts/integration/actions.gd"
## No production exceptions: structured rows use the same ids as the flat lists.
const ALLOW: Dictionary = {}
var failed: bool = false
var tokens := RegEx.new()
var groups: Array = []


func _initialize() -> void:
	tokens.compile("#[^\\n]*|\"(?:\\\\.|[^\"\\\\])*\"|'(?:\\\\.|[^'\\\\])*'|[\\[\\]{}()]")
	groups = [Spine.FACE_KEYS, Spine.SENSE_KEYS, Spine.DOOR_KEYS, Spine.LINE_IDS,
		Spine.LINE_LABELS, Spine.LINE_TITLES, Spine.CHEMISTRY, Spine.ACT_IDS, Spine.OUTS,
		Spine.STATE_FACE_NAMES, Spine.PATTERN_PORTS]
	var radio_names: Array = []
	for value: String in Spine.RADIO.values():
		if value.contains("_") or value.begins_with("/") or value.begins_with("wmn"):
			radio_names.append(value)
	groups.append(radio_names)
	check(not copies('const COPY = ["live", "connect", "teach"]').is_empty(), "control: three face names fail")
	check(not copies('var d = {"sound": 1, "sight": 2, "body": 3}').is_empty(), "control: dictionary keys fail")
	check(not copies('var d = [\n\t"reward", # comment\n\t"seeking", "arousal"\n]').is_empty(), "control: multiline arrays fail")
	check(copies('# ["live", "connect", "teach"]\nvar a = ["live", "connect"]').is_empty(), "control: comments and pairs pass")
	check(copies('var a = [Spine.FACE_KEYS[0], Spine.FACE_KEYS[1], Spine.FACE_KEYS[2]]').is_empty(), "control: spine references pass")
	check(not handled('func act(id):\r\n\tmatch id:\r\n\t\t"missing_act":\r\n\t\t\tpass\r\n').is_empty(), "control: unknown CRLF handler fails")
	check(definitions('const WIRE_KIND = "wmn6"').has("wmn6"), "control: wire definition is found")
	check(definitions('var frame = {"wire": "wmn6"}').has("wmn6"), "control: inline wire discriminator is found")
	for family in ["skill_ask", "song_cue", "wallet_give", "act_report"]:
		check(definitions('var frame = {"m": "' + family + '"}').has(family), "control: wire family " + family)
	check(definitions('var row = {"source": "mesh", "act": "song"}').is_empty(), "control: journal fields are not wire kinds")
	check(definitions('# const WIRE_KIND = "wmn6"').is_empty(), "control: wire comments are ignored")
	check(Spine.FACE_KEYS == PackedStringArray(["live", "connect", "teach", "learn", "share", "reflect"]), "owner face order")
	check(Spine.FACE_RING == [2, 5, 3, 4, 6, 7] and Spine.FACES.teach.state == 3 and Spine.FACES.learn.state == 4, "state numbers and meanings")
	for face: String in Spine.FACE_KEYS:
		var state: int = Spine.FACES[face].state
		check(Spine.STATES[state - 1].key == face and Spine.STATE_FACE_KEYS[state - 2] == face,
			"state and face share one meaning: " + face)
	check(Array(Spine.SENSE_KEYS) == Spine.SENSES.keys(), "sense order follows its rows")
	check(Array(Spine.DOOR_KEYS) == Spine.DOORS.keys(), "door order follows its rows")
	for door: String in Spine.DOORS:
		var row: Dictionary = Spine.DOORS[door]
		check(Spine.FACES.has(row.face) and Spine.SENSES.has(row.sense), "door has an owner and a sense: " + door)
	check(Spine.ACTS.map_close == "core" and Spine.ACTS.chat_leave == "connect" and Spine.ACTS.act_leave == "share", "three distinct leave actions")
	var named: Dictionary = (load(SPINE_PATH) as GDScript).get_script_constant_map()
	for row in [["ACT_", Spine.ACT_IDS], ["SENSE_", Spine.SENSE_KEYS],
		["FACE_", Spine.FACE_KEYS], ["DOOR_", Spine.DOOR_KEYS],
		["LINE_", Spine.LINE_IDS], ["LABEL_", Spine.LINE_LABELS], ["OUT_", Spine.OUTS]]:
		for id: String in row[1]:
			check(named.get(String(row[0]) + id.to_upper(), "") == id,
				"named Spine key agrees with registry: " + id)
	check(Spine.ACT_IDS.size() == Spine.ACTS.size(), "one registry entry per action")
	var seen: Dictionary = {}
	for id: String in Spine.ACT_IDS:
		check(not seen.has(id) and Spine.ACTS.has(id), "unique action: " + id)
		seen[id] = true
		check(Spine.ACTS[id] == "core" or Spine.FACES.has(Spine.ACTS[id]), "action owner: " + id)
	var files: PackedStringArray = []
	walk("res://scripts", files)
	walk("res://ui", files)
	var wire_files: Dictionary = {}
	for value: String in Spine.RADIO.values():
		wire_files[value] = SPINE_PATH
	for path: String in files:
		if path == SPINE_PATH:
			continue
		var source: String = FileAccess.get_file_as_string(path)
		var bad: PackedStringArray = copies(source)
		if not ALLOW.has(path):
			check(bad.is_empty(), path + " literal lists: " + str(bad))
		var message_kind := RegEx.new()
		message_kind.compile('[\\"\']m[\\"\']\\s*:\\s*[\\"\']([^\\"\']+)[\\"\']')
		for found: RegExMatch in message_kind.search_all(source):
			check(found.get_string(1) in Spine.RADIO.values(), path + " message family belongs to Spine.RADIO: " + found.get_string(1))
		for value: String in definitions(source):
			check(not wire_files.has(value) or wire_files[value] == path,
				"wire kind %s has one home (%s, %s)" % [value, wire_files.get(value, ""), path])
			wire_files[value] = path
	var actions_source: String = FileAccess.get_file_as_string(ACTIONS_PATH)
	var action_ids: PackedStringArray = handled_ids(actions_source)
	for known in ["map_close", "chat_leave", "act_leave"]:
		check(action_ids.has(known), "real CRLF action scan finds " + known)
	check(handled(actions_source.replace('"map_close":', '"map_closed":')).has("map_closed"),
		"control: mutated real handler fails")
	check(not copies('const IDS = ["chat_leave", "map_close", "act_leave"]').is_empty(),
		"control: literal action list copy fails")
	check(handled(FileAccess.get_file_as_string(ACTIONS_PATH)).is_empty(), "every handled action belongs to Spine.ACTS")
	check(not FileAccess.get_file_as_string(SPINE_PATH).contains("func "), "Spine contains no functions")
	quit(1 if failed else 0)


## Strings directly in a literal container count; expressions, comments and nested
## containers do not supply members to their parent. Each nested container is checked.
func copies(source: String) -> PackedStringArray:
	var stack: Array = []
	var bad: PackedStringArray = []
	for token: RegExMatch in tokens.search_all(source):
		var word: String = token.get_string()
		if word.begins_with("#"):
			continue
		if word in ["[", "{", "("]:
			stack.append({"open": word, "at": token.get_start(), "words": {}})
		elif word in ["]", "}", ")"]:
			if stack.is_empty():
				continue
			var row: Dictionary = stack.pop_back()
			if row.open == "(":
				continue
			for group in groups:
				var count: int = 0
				for member: String in row.words:
					if member in group:
						count += 1
				if count >= 3:
					bad.append("line %d: %s" % [source.left(int(row.at)).count("\n") + 1, str(row.words.keys())])
					break
		elif not stack.is_empty() and stack[-1].open != "(":
			stack[-1].words[word.substr(1, word.length() - 2)] = true
	return bad


## Public dispatcher and its three delegated dispatchers all use match id.
func handled(source: String) -> PackedStringArray:
	var bad: PackedStringArray = []
	for id: String in handled_ids(source):
		if not Spine.ACTS.has(id):
			bad.append(id)
	return bad


func handled_ids(source: String) -> PackedStringArray:
	var ids: PackedStringArray = []
	var in_handler: bool = false
	var branch := RegEx.new()
	branch.compile('"([a-z][a-z0-9_]*)"')
	for line: String in source.replace("\r", "").split("\n"):
		if line.begins_with("func "):
			in_handler = false
			for name in ["act", "_exchange_act", "_together_act", "_wire_b_act"]:
				if line.begins_with("func " + name + "("):
					in_handler = true
		if in_handler and line.begins_with('\t\t"') and line.ends_with(":"):
			for found: RegExMatch in branch.search_all(line):
				var id: String = found.get_string(1)
				ids.append(id)
	return ids


func definitions(source: String) -> PackedStringArray:
	var out: PackedStringArray = []
	var declaration := RegEx.new()
	declaration.compile('(?m)^const (\\w+)[^\\n]*?[:=]\\s*"([^"\\n]+)"')
	for found: RegExMatch in declaration.search_all(source):
		var name: String = found.get_string(1)
		var value: String = found.get_string(2)
		if "KIND" in name or "TOPIC" in name or name.begins_with("M_") or name.begins_with("SYNC_"):
			out.append(value)
	var discriminator := RegEx.new()
	discriminator.compile('[\\"\'](?:m|wire)[\\"\']\\s*:\\s*[\\"\']([^\\"\']+)[\\"\']')
	for found: RegExMatch in discriminator.search_all(source):
		var value: String = found.get_string(1)
		if value in Spine.RADIO.values() and not out.has(value):
			out.append(value)
	# These protocol names are unambiguous even in an inline message or comparison.
	# Generic words such as body or chat also name non-wire fields and UI states.
	for token: RegExMatch in tokens.search_all(source):
		var word: String = token.get_string()
		if not word.begins_with('"') and not word.begins_with("'"):
			continue
		var value: String = word.substr(1, word.length() - 2)
		if value in Spine.RADIO.values() and (value.begins_with("wmn") or value.begins_with("track_") or value.begins_with("/") or value == "mesh_link"):
			if not out.has(value):
				out.append(value)
	return out


func walk(path: String, files: PackedStringArray) -> void:
	var dir := DirAccess.open(path)
	for file: String in dir.get_files():
		if file.ends_with(".gd"):
			files.append(path.path_join(file))
	for sub: String in dir.get_directories():
		walk(path.path_join(sub), files)


func check(ok: bool, label: String) -> void:
	if not ok:
		failed = true
	print(("PASS: " if ok else "FAIL: ") + label)
