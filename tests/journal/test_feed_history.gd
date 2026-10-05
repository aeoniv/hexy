extends SceneTree
const Journal = preload("res://scripts/logic/journal/journal.gd")
const Receipts = preload("res://scripts/logic/journal/receipts.gd")
const SafeWrite = preload("res://scripts/logic/journal/safe_write.gd")
const Scratch = preload("res://tests/support/scratch.gd")
const Lines = preload("res://scripts/logic/brain/lines.gd")
var failed: bool = false
func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	failed = failed or not ok
func _initialize() -> void:
	var dir: String = Scratch.make("feed_history")
	var path: String = dir.path_join("receipts.json")
	var receipts: RefCounted = Receipts.new(path)
	var journal: RefCounted = Journal.new(receipts)
	var act: Dictionary = {"kind": "sensed", "completion_id": "skill:one", "line": 1,
		"act": "recognised:wave", "source": "skill:wave", "addon": "body", "time_ms": 100_000_000,
		"frame": {"place": null, "time": {}, "body": null},
		"feed": {"line": 1, "act": "recognised:wave", "source": "skill:wave"}}
	var bad: Dictionary = act.duplicate(true); bad.erase("time_ms")
	check(not journal.sign(bad).ok and receipts.records.is_empty(), "a feed cannot be saved without its time")
	bad = act.duplicate(true); bad.feed.line = 6
	check(not journal.sign(bad).ok, "mismatching feed metadata is refused")
	var saved: Dictionary = journal.sign(act)
	check(saved.ok and saved.durable and journal.pending().size() == 1, "history is durable before application")
	check(journal.mark_applied("skill:one", 10), "applied mark is durable")
	# The bounded receipt view has rotated completely since this early feed.
	var rotated: Array = []
	for i in range(500): rotated.append({"event_id": "other:%d" % i, "at": 100_001_000 + i})
	SafeWrite.write_json(path, rotated)
	var reread: RefCounted = Receipts.new(path); reread.load_records()
	var restarted: RefCounted = Journal.new(reread)
	check(reread.records.size() == 500 and restarted.feeds_since(100_000_000).size() == 1, "feed survives the receipt cap and restart")
	check(restarted.today_figure(100_001_000) == 1 and restarted.pending().is_empty(), "Me today retains the early feed and its applied mark")
	check(restarted.sign(act).duplicate and restarted.feeds_since(0).size() == 1, "rotation cannot make a completion feed twice")
	check(restarted.today_figure(186_400_001) == 0, "feeds outside the last 24 hours do not set Me today")
	var readout: RefCounted = Lines.new()
	readout.levels = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	readout.last_feed_times = journal.last_feed_times()
	var first: String = String(readout.ask({}).key)
	var day_act: Dictionary = act.duplicate(true)
	day_act["completion_id"] = "day:asked"
	day_act["line"] = Lines.TABLE.find_custom(func(row: Dictionary) -> bool: return row.key == first) + 1
	day_act["act"] = "fed:" + first
	day_act["source"] = "day"
	day_act["feed"] = {"line": day_act.line, "act": day_act.act, "source": day_act.source}
	check(journal.sign(day_act).ok, "the day's asked line is journaled")
	readout.last_feed_times = journal.last_feed_times()
	check(readout.ask({}).key != first, "feeding a zero-level asked line moves the next ask")
	var archive: Array = []
	for i in range(10_000):
		var entry: Dictionary = act.duplicate(true)
		entry["completion_id"] = "archive:%d" % i
		entry["line"] = i % 6 + 1
		entry["feed"]["line"] = entry.line
		entry["time_ms"] = i * 10_000
		entry["applied"] = true
		archive.append(entry)
	var large_path: String = dir.path_join("large.json")
	check(SafeWrite.write_json(large_path + ".feeds.json", archive), "ten thousand legacy feeds are written")
	var large: RefCounted = Journal.new(Receipts.new(large_path))
	check(large._by_time.size() < 8700 and large._by_id.size() < 8706,
		"resident feed views stay within one day plus six last-line rows")
	var reads_before: int = large.archive_reads
	var cutoff: int = 90_000_000
	var expected: Array = []
	var expected_bits: int = 0
	var fresh: Array = SafeWrite.read_json(large_path + ".feeds.json").value
	for entry: Dictionary in fresh:
		if int(entry.time_ms) >= cutoff:
			expected.push_front(entry)
		if int(entry.time_ms) >= 99_990_000 - 86_400_000 and int(entry.time_ms) <= 99_990_000:
			expected_bits |= 1 << (int(entry.line) - 1)
	for tick in range(10):
		large.pending()
		large.feeds_since(cutoff)
		large.today_figure(99_990_000)
	check(large.archive_reads == reads_before and large.feeds_since(cutoff) == expected and large.today_figure(99_990_000) == expected_bits, "ticks read the ten-thousand-feed archive zero times and match a fresh scan")
	check(large.feeds_since(0).size() == 10_000 and large.today_figure(20_000_000) == 63
		and large._by_time.size() < 8700, "older feed queries use the archive without growing the resident day view")
	var legacy_text: String = FileAccess.get_file_as_string(large_path + ".feeds.json")
	var extra: Dictionary = act.duplicate(true)
	extra["completion_id"] = "archive:new"
	extra["time_ms"] = 100_000_000
	check(large.sign(extra).ok and large.mark_applied("archive:new", 100_000_001), "new feeds and applied markers append to the archive log")
	check(FileAccess.get_file_as_string(large_path + ".feeds.json") == legacy_text and FileAccess.get_file_as_string(large_path + ".feeds.jsonl").split("\n", false).size() == 2, "a new feed leaves the ten-thousand-row legacy archive untouched")
	var broken: String = dir.path_join("broken.json")
	SafeWrite.write_json(broken + ".feeds.json", {"bad": true})
	var unreadable: RefCounted = Journal.new(Receipts.new(broken))
	check(unreadable.history_error() != null and unreadable.today_figure(100_001_000) == null and not unreadable.sign(act).ok, "unreadable history is absent with a reason, never overwritten as empty")
	var malformed: String = dir.path_join("malformed.json")
	var missing_time: Dictionary = act.duplicate(true); missing_time.erase("time_ms")
	SafeWrite.write_json(malformed + ".feeds.json", [missing_time])
	var invalid: RefCounted = Journal.new(Receipts.new(malformed))
	check(invalid.history_error() != null and invalid.feeds_since(0) == null, "a malformed feed row is absent with a reason")
	var torn_path: String = dir.path_join("torn.json")
	var torn_log: FileAccess = FileAccess.open(torn_path + ".feeds.jsonl", FileAccess.WRITE)
	torn_log.store_line(JSON.stringify(act))
	torn_log.store_string('{"completion_id":"unfinished')
	torn_log.close()
	var recovered: RefCounted = Journal.new(Receipts.new(torn_path))
	var next: Dictionary = act.duplicate(true); next["completion_id"] = "after:torn"
	check(recovered.history_error() == null and recovered.feeds_since(0).size() == 1
		and recovered.sign(next).ok, "torn last feed is ignored and the next feed appends on a fresh line")
	var again: RefCounted = Journal.new(Receipts.new(torn_path))
	check(again.history_error() == null and again.feeds_since(0).size() == 2,
		"feeds on both sides of a torn last line survive restart")
	var middle_path: String = dir.path_join("middle.json")
	var middle_log: FileAccess = FileAccess.open(middle_path + ".feeds.jsonl", FileAccess.WRITE)
	middle_log.store_line(JSON.stringify(act))
	middle_log.store_line('{"completion_id":"broken')
	middle_log.store_line(JSON.stringify(next))
	middle_log.close()
	var refused: RefCounted = Journal.new(Receipts.new(middle_path))
	check(refused.history_error() != null and not refused.sign(next).ok,
		"malformed middle feed is refused aloud")
	var final_path: String = dir.path_join("malformed_last.json")
	var final_log: FileAccess = FileAccess.open(final_path + ".feeds.jsonl", FileAccess.WRITE)
	final_log.store_line('{"completion_id":"broken')
	final_log.close()
	var invalid_last: RefCounted = Journal.new(Receipts.new(final_path))
	check(invalid_last.history_error() != null,
		"malformed final line with a newline is refused aloud")
	check(Scratch.remove(dir), "scratch removed")
	quit(1 if failed else 0)
