class_name FlyRecall
extends RefCounted

## ASSOCIATIVE RECALL over FlyHash codes.
##
## Remembers a line of text under the sparse code of whatever vector the caller
## says means it, and gives back the nearest few by Hamming distance. It never
## calls the model itself: whoever has the embedder hands the vector in, which
## is what lets the tests run on synthetic clusters with no model on disk.

const FlyHashScript := preload("res://scripts/logic/brain/fly_hash.gd")

const SCHEMA := 1

var hasher: RefCounted = null
var entries: Array[Dictionary] = []

## N10 step 8 -- a ceiling on how many memories are kept. 0 = unlimited,
## which is the pre-N10 behaviour and stays the default: only a caller that
## wants a bounded episodic store (the skill lesson, at 256) asks for one.
## Over the cap the LEAST RECENTLY USED entry goes, where "used" counts both
## remembering and being returned by a recall -- a memory the creature keeps
## re-living is the last one it forgets.
var max_entries: int = 0
var _use_clock: int = 0


func _init(p_hasher: RefCounted = null) -> void:
	hasher = p_hasher if p_hasher != null else FlyHashScript.new()


func size() -> int:
	return entries.size()


func clear() -> void:
	entries.clear()


## Stores one memory. `vec` is whatever embedding the caller trusts.
func remember(text: String, vec: PackedFloat32Array, meta: Dictionary = {}) -> Dictionary:
	var e: Dictionary = {
		"text": text,
		"hash": hasher.hash(vec),
		"meta": meta.duplicate(true),
		"t": int(Time.get_unix_time_from_system()),
	}
	_use_clock += 1
	e["used"] = _use_clock
	entries.append(e)
	_evict()
	return e


## The k nearest memories, nearest first. Each row carries text, meta, t,
## "dist" (Hamming bits) and "similarity" (1.0 = same cells).
func recall(vec: PackedFloat32Array, k: int = 5) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if entries.is_empty() or k <= 0:
		return out
	var probe: PackedInt32Array = hasher.hash(vec)
	var scored: Array[Dictionary] = []
	for i in range(entries.size()):
		var e: Dictionary = entries[i]
		var d: int = FlyHashScript.hamming(probe, e["hash"])
		scored.append({
			"index": i,
			"text": String(e.get("text", "")),
			"meta": e.get("meta", {}),
			"t": int(e.get("t", 0)),
			"dist": d,
			"similarity": hasher.similarity(probe, e["hash"]),
		})
	scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["dist"]) == int(b["dist"]):
			return int(a["index"]) < int(b["index"])
		return int(a["dist"]) < int(b["dist"])
	)
	for i in range(mini(k, scored.size())):
		_touch(int(scored[i]["index"]))
		out.append(scored[i])
	return out


## N10 step 8 -- remember something under a code the caller already has, with
## no embedding step at all. The mushroom body's KC bag IS a sparse code; it
## simply is not a code this hasher drew, so it is handed in whole rather than
## re-derived from a vector that does not exist.
func remember_code(code: PackedInt32Array, text: String, meta: Dictionary = {}) -> Dictionary:
	var e: Dictionary = {
		"text": text,
		"hash": code.duplicate(),
		"meta": meta.duplicate(true),
		"t": int(meta["t"]) if meta.has("t") else int(Time.get_unix_time_from_system()),
	}
	_use_clock += 1
	e["used"] = _use_clock
	entries.append(e)
	_evict()
	return e


## The k nearest memories to a code handed in whole, nearest first. Same rows
## as recall(), except `similarity` is normalised by the PROBE's own popcount:
## a KC bag is not 102 cells wide just because a text hash is.
func recall_code(code: PackedInt32Array, k: int = 5) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if entries.is_empty() or k <= 0:
		return out
	var bits: int = maxi(1, popcount(code))
	var scored: Array[Dictionary] = []
	for i in range(entries.size()):
		var e: Dictionary = entries[i]
		var d: int = FlyHashScript.hamming(code, e["hash"])
		scored.append({
			"index": i,
			"text": String(e.get("text", "")),
			"meta": e.get("meta", {}),
			"t": int(e.get("t", 0)),
			"dist": d,
			"similarity": clampf(1.0 - float(d) / float(2 * bits), 0.0, 1.0),
		})
	scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["dist"]) == int(b["dist"]):
			return int(a["index"]) < int(b["index"])
		return int(a["dist"]) < int(b["dist"])
	)
	for i in range(mini(k, scored.size())):
		var row: Dictionary = scored[i]
		_touch(int(row["index"]))
		out.append(row)
	return out


## A packed bitmask over `cells` from a list of cell indices, the shape
## hamming() and recall_code() read.
static func code_from_indices(indices: PackedInt32Array, cells: int) -> PackedInt32Array:
	var words: int = int(ceil(float(maxi(1, cells)) / 32.0))
	var out := PackedInt32Array()
	out.resize(words)
	out.fill(0)
	for c in indices:
		var i: int = int(c)
		if i < 0 or i >= cells:
			continue
		out[i >> 5] = out[i >> 5] | (1 << (i & 31))
	return out


## How many cells a code fires.
static func popcount(code: PackedInt32Array) -> int:
	var n: int = 0
	for w in code:
		var u: int = int(w) & 0xFFFFFFFF
		while u != 0:
			u = u & (u - 1)
			n += 1
	return n


func _touch(index: int) -> void:
	if index < 0 or index >= entries.size():
		return
	_use_clock += 1
	entries[index]["used"] = _use_clock


func _evict() -> void:
	if max_entries <= 0:
		return
	while entries.size() > max_entries:
		var worst: int = 0
		var worst_used: int = int(entries[0].get("used", 0))
		for i in range(1, entries.size()):
			var u: int = int(entries[i].get("used", 0))
			if u < worst_used:
				worst_used = u
				worst = i
		entries.remove_at(worst)


func to_dict() -> Dictionary:
	var rows: Array = []
	for e in entries:
		var words: Array = []
		for w in (e["hash"] as PackedInt32Array):
			words.append(int(w))
		rows.append({
			"text": String(e.get("text", "")),
			"hash": words,
			"meta": e.get("meta", {}),
			"t": int(e.get("t", 0)),
		})
	return {"schema": SCHEMA, "entries": rows}


func from_dict(d: Dictionary) -> void:
	entries.clear()
	for row in (d.get("entries", []) as Array):
		var r: Dictionary = row
		var words := PackedInt32Array()
		for w in (r.get("hash", []) as Array):
			words.append(int(w))
		entries.append({
			"text": String(r.get("text", "")),
			"hash": words,
			"meta": r.get("meta", {}),
			"t": int(r.get("t", 0)),
		})


## JSON under user://. Returns true on success.
func save(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(to_dict()))
	f.close()
	return true


func load(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var text: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	from_dict(parsed)
	return true
