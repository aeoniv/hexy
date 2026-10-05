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
var _feed_error: String = ""
var _by_id: Dictionary = {}
var _by_time: Array[Dictionary] = []
var _pending: Dictionary = {}
var _last_by_line: Dictionary = {}
var archive_reads: int = 0
var _newest_feed_ms: int = -1


func _init(p_receipts: Object = null) -> void:
	receipts = p_receipts
	if receipts == null:
		return
	# The receipt view has a 500-row cap. Feeds need their own durable history:
	# a minute-by-minute heading must not erase another line's feed from today.
	var path: String = _feed_path()
	if FileAccess.file_exists(path) or FileAccess.file_exists(path + ".bak"):
		archive_reads += 1
		var loaded: Dictionary = SafeWrite.read_json(path)
		if not bool(loaded.get("ok", false)) or not loaded.get("value") is Array:
			_feed_error = "feed history could not be read"
			return
		for row: Variant in loaded.value:
			if not _valid_feed_row(row):
				_feed_error = "feed history is malformed"
				return
			_cache_feed(row)
	for row: Dictionary in receipts.records:
		if row.has("feed") and not _by_id.has(String(row.get("completion_id", ""))):
			_cache_feed(row) # migrate feeds made before the separate history
	var log_path: String = _feed_log_path()
	if FileAccess.file_exists(log_path):
		archive_reads += 1
		var log: FileAccess = FileAccess.open(log_path, FileAccess.READ)
		if log == null:
			_feed_error = "feed history could not be read"
			return
		var ends_on_line: bool = false
		if log.get_length() > 0:
			log.seek(log.get_length() - 1)
			ends_on_line = log.get_8() == 10
			log.seek(0)
		var torn_at: int = -1
		while not log.eof_reached():
			var line_at: int = log.get_position()
			var line: String = log.get_line()
			if line.is_empty() and log.eof_reached():
				break
			var event: Variant = JSON.parse_string(line)
			if not event is Dictionary:
				if log.eof_reached() and not ends_on_line and line.begins_with("{") and not line.ends_with("}"):
					torn_at = line_at
					break # The last write was torn; the next append starts a fresh line.
				_feed_error = "feed history is malformed"
				break
			if event.has("_applied"):
				var prior: Dictionary = _by_id.get(String(event._applied), {})
				if prior.is_empty():
					_feed_error = "feed history is malformed"
					break
				prior["applied"] = true
				prior["applied_at_ms"] = int(event.get("at_ms", 0))
				_pending.erase(String(event._applied))
			elif _valid_feed_row(event):
				if not _by_id.has(String(event.completion_id)):
					_cache_feed(event)
			else:
				_feed_error = "feed history is malformed"
				break
		log.close()
		if torn_at >= 0:
			var repair: FileAccess = FileAccess.open(log_path, FileAccess.READ_WRITE)
			if repair == null or repair.resize(torn_at) != OK:
				_feed_error = "feed history could not be repaired"
			if repair != null:
				repair.close()
		if _feed_error != "":
			return
	_prune_feed_cache()


func _feed_path() -> String:
	return String(receipts.path) + ".feeds.json"

func _feed_log_path() -> String:
	return _feed_path() + "l"

func _append_feed_event(event: Dictionary) -> bool:
	var path: String = _feed_log_path()
	var dir: String = path.get_base_dir()
	if dir != "" and DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir)) != OK:
		return false
	var file: FileAccess = FileAccess.open(path, FileAccess.READ_WRITE if FileAccess.file_exists(path) else FileAccess.WRITE)
	if file == null:
		return false
	file.seek_end()
	if file.get_position() > 0:
		file.seek(file.get_length() - 1)
		if file.get_8() != 10:
			file.seek_end()
			file.store_8(10)
	file.seek_end()
	file.store_line(JSON.stringify(event))
	file.flush()
	var ok: bool = file.get_error() == OK
	file.close()
	return ok

func _cache_feed(row: Dictionary) -> void:
	var cid: String = String(row.completion_id)
	_by_id[cid] = row
	if not bool(row.get("applied", false)):
		_pending[cid] = row
	var line: int = int(row.line)
	if not _last_by_line.has(line) or int(row.time_ms) >= int((_last_by_line[line] as Dictionary).time_ms):
		_last_by_line[line] = row
	var at: int = int(row.time_ms)
	_newest_feed_ms = maxi(_newest_feed_ms, at)
	var lo: int = 0
	var hi: int = _by_time.size()
	while lo < hi:
		var mid: int = (lo + hi) / 2
		if int(_by_time[mid].time_ms) <= at: lo = mid + 1
		else: hi = mid
	_by_time.insert(lo, row)

func _prune_feed_cache() -> void:
	var cutoff: int = _newest_feed_ms - 86_400_000
	while not _by_time.is_empty() and int(_by_time[0].time_ms) < cutoff:
		var row: Dictionary = _by_time.pop_front()
		var cid: String = String(row.completion_id)
		if not _pending.has(cid) and _last_by_line.get(int(row.line)) != row:
			_by_id.erase(cid)

func last_feed_time(key: String) -> Variant:
	for row: Dictionary in _last_by_line.values():
		if String(row.feed.get("key", "")) == key:
			return int(row.time_ms)
	# Older feed rows have a line number but no key; the table owns that map.
	for line in range(1, 7):
		if key == ["reward", "seeking", "arousal", "calm", "heading", "company"][line - 1] and _last_by_line.has(line):
			return int((_last_by_line[line] as Dictionary).time_ms)
	return null

func last_feed_times() -> Dictionary:
	var out: Dictionary = {}
	for key: String in ["reward", "seeking", "arousal", "calm", "heading", "company"]:
		out[key] = last_feed_time(key)
	return out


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
	if not _append_feed_event(row):
		return {"ok": false, "reason": "feed_write_failed"}
	_cache_feed(row)
	_prune_feed_cache()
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
	if _by_id.has(completion_id):
		return _by_id[completion_id]
	for r in receipts.records:
		if String((r as Dictionary).get("completion_id", "")) == completion_id:
			return r as Dictionary
	for r: Dictionary in _archive_rows():
		if String(r.get("completion_id", "")) == completion_id:
			return r
	return {}


## The restoration of `completion_id` was applied: written on the row, once.
func mark_applied(completion_id: String, at_ms: int) -> bool:
	var r: Dictionary = find(completion_id)
	if r.is_empty() or bool(r.get("applied", false)):
		return false
	if r.has("feed"):
		if _append_feed_event({"_applied": completion_id, "at_ms": at_ms}):
			r["applied"] = true
			r["applied_at_ms"] = at_ms
			_pending.erase(completion_id)
			for row: Dictionary in receipts.records:
				if row.get("completion_id") == completion_id:
					row["applied"] = true
					row["applied_at_ms"] = at_ms
			SafeWrite.write_json(receipts.path, receipts.records)
			return true
		return false
	r["applied"] = true
	r["applied_at_ms"] = at_ms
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
	for r: Dictionary in _pending.values():
		out.append(r)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.time_ms) < int(b.time_ms))
	return out


func feeds_since(wall_ms: int) -> Variant:
	var out: Array = []
	if _feed_error != "":
		return null
	if receipts == null:
		return out
	if wall_ms < _newest_feed_ms - 86_400_000:
		for row: Dictionary in _archive_rows():
			if int(row.time_ms) >= wall_ms:
				out.push_front(row.duplicate(true))
		return out
	for i in range(_first_feed_since(wall_ms), _by_time.size()):
		out.push_front(_by_time[i].duplicate(true))
	return out

func _archive_rows() -> Array[Dictionary]:
	var rows: Dictionary = {}
	var path: String = _feed_path()
	if FileAccess.file_exists(path):
		archive_reads += 1
		var loaded: Dictionary = SafeWrite.read_json(path)
		if bool(loaded.get("ok", false)) and loaded.get("value") is Array:
			for row: Dictionary in loaded.value:
				rows[String(row.completion_id)] = row
	var log_path: String = _feed_log_path()
	if FileAccess.file_exists(log_path):
		archive_reads += 1
		var log: FileAccess = FileAccess.open(log_path, FileAccess.READ)
		while not log.eof_reached():
			var line: String = log.get_line()
			if line.is_empty() and log.eof_reached():
				break
			var event: Variant = JSON.parse_string(line)
			if not event is Dictionary:
				continue
			if event.has("_applied"):
				var cid: String = String(event._applied)
				if rows.has(cid):
					(rows[cid] as Dictionary)["applied"] = true
					(rows[cid] as Dictionary)["applied_at_ms"] = int(event.get("at_ms", 0))
			elif _valid_feed_row(event):
				rows[String(event.completion_id)] = event
		log.close()
	var out: Array[Dictionary] = []
	for row: Dictionary in rows.values():
		out.append(row)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.time_ms) < int(b.time_ms))
	return out

func _first_feed_since(wall_ms: int) -> int:
	var lo: int = 0
	var hi: int = _by_time.size()
	while lo < hi:
		var mid: int = (lo + hi) / 2
		if int(_by_time[mid].time_ms) < wall_ms: lo = mid + 1
		else: hi = mid
	return lo


func today_figure(wall_ms: int) -> Variant:
	if _feed_error != "":
		return null
	var bits: int = 0
	if wall_ms < _newest_feed_ms:
		for row: Dictionary in _archive_rows():
			if int(row.time_ms) > wall_ms - 86_400_000 and int(row.time_ms) <= wall_ms:
				bits |= 1 << (int(row.line) - 1)
		return bits
	for i in range(_first_feed_since(wall_ms - 86_400_000), _first_feed_since(wall_ms + 1)):
		var row: Dictionary = _by_time[i]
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
