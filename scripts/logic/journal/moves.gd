extends RefCounted
## THE JOURNAL OF MOVES: every cast, quest and explored place, one JSON row per line, on this
## phone only (user://journal/moves.jsonl; a test hands its own path). Rows:
##   {kind: "cast", at, source, question, throws, number, relating_number, moving}
##   {kind: "quest", at, lens, text, result: done|skip, sensed: bool, hex}
##   {kind: "place", at, deg, metres, steps, arrived: bool, hex}

const DEFAULT_PATH: String = "user://journal/moves.jsonl"

var path: String = DEFAULT_PATH


func _init(p_path: String = DEFAULT_PATH) -> void:
	path = p_path


func add(row: Dictionary) -> bool:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f: FileAccess = FileAccess.open(path, FileAccess.READ_WRITE if FileAccess.file_exists(path) else FileAccess.WRITE)
	if f == null:
		return false
	f.seek_end()
	f.store_line(JSON.stringify(row))
	f.close()
	return true


func rows(kind: String = "") -> Array:
	var out: Array = []
	if not FileAccess.file_exists(path):
		return out
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return out
	while not f.eof_reached():
		var l: String = f.get_line().strip_edges()
		if l == "":
			continue
		var v: Variant = JSON.parse_string(l)
		if v is Dictionary and (kind == "" or String((v as Dictionary).get("kind", "")) == kind):
			out.append(v)
	return out
