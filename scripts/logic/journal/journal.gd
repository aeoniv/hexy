extends RefCounted
## THE JOURNAL FACADE the ring calls: remember. Every tick is returned as a
## plain `tick` row (never written) and MINTS NOTHING -- whatever the sample
## carries, `acts` included. What counts as "an act an add-on sensed"
## (contracts economy.mint, acceptance AC-ECO1: a typed act mints nothing) is
## the owner's rule, decided in the economy work; remember() still mints
## nothing (a tick is not an act).
##
## (s7) Journal.sign(act) -- contracts.json Journal.sign(event) -> receipt;
## sequences.mmd Receipt: "add-on senses a real act on line k -> mint
## receipt = event DAG node". THE ONE DURABLE LOCAL COMPLETION ROUTE (design
## review C05): the shell qualifies a sensed act, sign() commits it (a stable
## completion_id, the restoration it carries, its DAG parents) BEFORE anything
## is fed; the shell applies the restoration once and mark_applied() records
## that. Refused, with the reason, unless the act was SENSED: kind "sensed",
## a named add-on, a line 1..6, a frame (the gauge) and a completion_id. A
## typed act, a tap, a prompt or a timer is never kind "sensed" (AC-ECO1).
## A completion_id already in the journal is not minted again: sign() hands
## back the committed row with duplicate = true, and the caller feeds nothing
## (replay-safe, deduped). A row that did not reach the disk is not a
## receipt (ok false, "receipt_write_failed") and nothing may be fed for it.
## PARENTS: the newest receipt's event_id (a chain -- every receipt has at
## most one parent, the one before it; [] for the first).

const SafeWrite = preload("res://scripts/logic/journal/safe_write.gd")

var receipts: Object = null
var _feeds: Array[Dictionary] = []
var _feed_error: String = ""


func _init(p_receipts: Object = null) -> void:
	receipts = p_receipts
	if receipts == null:
		return
	# The receipt view has a 500-row cap. Feeds need their own durable history:
	# a minute-by-minute heading must not erase another line's feed from today.
	var path: String = _feed_path()
	if FileAccess.file_exists(path) or FileAccess.file_exists(path + ".bak"):
		var loaded: Dictionary = SafeWrite.read_json(path)
		if not bool(loaded.get("ok", false)) or not loaded.get("value") is Array:
			_feed_error = "feed history could not be read"
			return
		for row: Variant in loaded.value:
			if not _valid_feed_row(row):
				_feed_error = "feed history is malformed"
				return
			_feeds.append(row)
	for row: Dictionary in receipts.records:
		if row.has("feed") and _feed_index(String(row.get("completion_id", ""))) < 0:
			_feeds.append(row) # migrate feeds made before the separate history


func _feed_path() -> String:
	return String(receipts.path) + ".feeds.json"


func _valid_feed_row(value: Variant) -> bool:
	if not value is Dictionary:
		return false
	var row: Dictionary = value
	if not row.get("completion_id") is String or not row.get("act") is String or not row.get("source") is String:
		return false
	if row.completion_id.is_empty() or row.act.is_empty() or row.source.is_empty() or not row.get("feed") is Dictionary:
		return false
	var at: Variant = row.get("time_ms")
	var line: Variant = row.get("line")
	if not (at is int or at is float) or not (line is int or line is float):
		return false
	if not is_finite(float(at)) or not is_finite(float(line)) or int(line) != line or int(line) < 1 or int(line) > 6:
		return false
	return row.feed.get("line") == line and row.feed.get("act") == row.act and row.feed.get("source") == row.source


func _feed_index(cid: String) -> int:
	for i in range(_feeds.size()):
		if String(_feeds[i].get("completion_id", "")) == cid:
			return i
	return -1


func history_error() -> Variant:
	return _feed_error if _feed_error != "" else null


func sign(act: Dictionary) -> Dictionary:
	if receipts == null:
		return {"ok": false, "reason": "no journal store"}
	if String(act.get("kind", "")) != "sensed":
		return {"ok": false, "reason": "a receipt mints only on an act an add-on sensed (kind '%s')" % String(act.get("kind", ""))}
	var cid: String = String(act.get("completion_id", ""))
	if cid == "":
		return {"ok": false, "reason": "no completion_id: a receipt needs a stable identity"}
	if String(act.get("addon", "")).strip_edges() == "":
		return {"ok": false, "reason": "no add-on named: nothing sensed the act"}
	if act.has("feed") and (String(act.get("act", "")).is_empty() or String(act.get("source", "")).is_empty() or not act.get("time_ms") is int):
		return {"ok": false, "reason": "a feed needs its act, source and wall time"}
	if act.has("feed") and _feed_error != "":
		return {"ok": false, "reason": _feed_error}
	var line: int = int(act.get("line", 0))
	if line < 1 or line > 6:
		return {"ok": false, "reason": "no such line: %d" % line}
	if act.has("feed"):
		var feed: Variant = act.get("feed")
		if not feed is Dictionary or int(feed.get("line", 0)) != line or feed.get("act") != act.get("act") or feed.get("source") != act.get("source"):
			return {"ok": false, "reason": "feed metadata disagrees with the sensed act"}
	if not (act.get("frame") is Dictionary):
		return {"ok": false, "reason": "no frame: every value carries its place, time and body"}
	var had: Dictionary = find(cid)
	if not had.is_empty():
		var dup: Dictionary = had.duplicate(true)
		dup["ok"] = true
		dup["duplicate"] = true
		return dup
	var parents: Array = []
	if not receipts.records.is_empty():
		parents.append(String((receipts.records[receipts.records.size() - 1] as Dictionary).get("event_id", "")))
	var row: Dictionary = act.duplicate(true)
	row["parents"] = parents
	row["applied"] = false
	if row.has("feed"):
		return _sign_feed(row)
	var saved: Dictionary = receipts.append(row)
	if not bool(saved.get("durable", false)):
		return {"ok": false, "reason": "receipt_write_failed"}
	saved["ok"] = true
	saved["duplicate"] = false
	return saved


func _sign_feed(row: Dictionary) -> Dictionary:
	var crypto := Crypto.new()
	row["event_id"] = crypto.generate_random_bytes(16).hex_encode()
	row["request_id"] = crypto.generate_random_bytes(16).hex_encode()
	row["at"] = row.time_ms
	_feeds.append(row)
	if not SafeWrite.write_json(_feed_path(), _feeds):
		_feeds.pop_back()
		return {"ok": false, "reason": "feed_write_failed"}
	# This is only the bounded receipt view; the history above is authoritative.
	receipts.records.append(row)
	while receipts.records.size() > 500:
		receipts.records.pop_front()
	SafeWrite.write_json(receipts.path, receipts.records)
	var result: Dictionary = row.duplicate(true)
	result.merge({"ok": true, "duplicate": false, "durable": true}, true)
	return result


## The committed row with this completion_id, or {}.
func find(completion_id: String) -> Dictionary:
	if receipts == null:
		return {}
	var index: int = _feed_index(completion_id)
	if index >= 0:
		return _feeds[index]
	for r in receipts.records:
		if String((r as Dictionary).get("completion_id", "")) == completion_id:
			return r as Dictionary
	return {}


## The restoration of `completion_id` was applied: written on the row, once.
func mark_applied(completion_id: String, at_ms: int) -> bool:
	var r: Dictionary = find(completion_id)
	if r.is_empty() or bool(r.get("applied", false)):
		return false
	r["applied"] = true
	r["applied_at_ms"] = at_ms
	if r.has("feed"):
		if SafeWrite.write_json(_feed_path(), _feeds):
			for row: Dictionary in receipts.records:
				if row.get("completion_id") == completion_id:
					row["applied"] = true
					row["applied_at_ms"] = at_ms
			SafeWrite.write_json(receipts.path, receipts.records)
			return true
		r["applied"] = false
		r.erase("applied_at_ms")
		return false
	if SafeWrite.write_json(receipts.path, receipts.records):
		return true
	r["applied"] = false  # not on disk: not applied as far as anyone can read
	r.erase("applied_at_ms")
	return false


## Committed rows whose restoration was never applied (a crash between the
## commit and the feed), oldest first.
func pending() -> Array:
	var out: Array = []
	if receipts == null or _feed_error != "":
		return out
	for r in _feeds:
		if (r as Dictionary).has("feed") and not bool((r as Dictionary).get("applied", false)):
			out.append(r)
	return out


func feeds_since(wall_ms: int) -> Variant:
	var out: Array = []
	if _feed_error != "":
		return null
	if receipts == null:
		return out
	for row: Dictionary in _feeds:
		if row.has("feed") and int(row.get("time_ms", -1)) >= wall_ms:
			out.push_front(row.duplicate(true))
	return out


func today_figure(wall_ms: int) -> Variant:
	if _feed_error != "":
		return null
	var bits: int = 0
	for row: Dictionary in feeds_since(wall_ms - 86_400_000):
		if int(row.time_ms) <= wall_ms:
			bits |= 1 << (int(row.line) - 1)
	return bits


func remember(sample: Dictionary, judgement: Dictionary, voice: Dictionary, mesh: Dictionary) -> Dictionary:
	return {
		"kind": "tick",
		"source": sample.get("clock", {}).get("source"),
		"time_ms": sample.get("time_ms"),
		"H": judgement.get("H"),
		"X": judgement.get("X"),
		"d": judgement.get("d"),
		"line": voice.get("line"),
		"voice_available": voice.get("available"),
		"mesh_available": mesh.get("available"),
		"minted": false,
	}
