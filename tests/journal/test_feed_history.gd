extends SceneTree
const Journal = preload("res://scripts/logic/journal/journal.gd")
const Receipts = preload("res://scripts/logic/journal/receipts.gd")
const SafeWrite = preload("res://scripts/logic/journal/safe_write.gd")
const Scratch = preload("res://tests/support/scratch.gd")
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
	var broken: String = dir.path_join("broken.json")
	SafeWrite.write_json(broken + ".feeds.json", {"bad": true})
	var unreadable: RefCounted = Journal.new(Receipts.new(broken))
	check(unreadable.history_error() != null and unreadable.today_figure(100_001_000) == null and not unreadable.sign(act).ok, "unreadable history is absent with a reason, never overwritten as empty")
	var malformed: String = dir.path_join("malformed.json")
	var missing_time: Dictionary = act.duplicate(true); missing_time.erase("time_ms")
	SafeWrite.write_json(malformed + ".feeds.json", [missing_time])
	var invalid: RefCounted = Journal.new(Receipts.new(malformed))
	check(invalid.history_error() != null and invalid.feeds_since(0) == null, "a malformed feed row is absent with a reason")
	check(Scratch.remove(dir), "scratch removed")
	quit(1 if failed else 0)
