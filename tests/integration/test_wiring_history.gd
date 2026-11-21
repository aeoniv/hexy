extends "res://tests/integration/test_wiring_mesh.gd"
## One real ring, a local day, and the actual SafeWrite backup rotation.
const TickTime = preload("res://scripts/integration/tick_time.gd")
const Forecast = preload("res://scripts/logic/q6/oracle_forecast.gd")
const History = preload("res://scripts/logic/journal/lines_history.gd")

class HistoryMesh extends "res://scripts/logic/mesh/mesh.gd":
	var sent: Array = []
	func send_history(_peer: String, items: Array) -> bool:
		sent.append_array(items)
		return true

func run_case() -> void:
	clock = Clock.fake(90_000_000, 20500 * 86_400_000 + 3 * 3_600_000, -180)
	var r = new_ring(0, true)
	deny(r)
	var h = r.history
	var path: String = String(r.receipts.path) + ".lines_history.json"
	check(h == r.actions.history and h == r.tick_time.history and h.path == path,
		"one scoped history is built before the first tick")
	check(r.act("birth_set", {"by": "chat", "date": "1988-07-04", "hour": "14:30", "place": "-03:00"}).ok
		and FileAccess.file_exists(String(r.receipts.path) + ".birth.json"), "birth_set before first tick writes the scoped birth")
	check(not r.act("cast").ok, "cast before first tick safely reports absent figure")
	var previous: String = ""
	for hour in 24:
		var out: Dictionary = r.tick(clock.ticks_ms())
		var raw: String = FileAccess.get_file_as_string(path)
		check(h.mine().size() == hour + 1 and out.wallet.holds.history_hours == hour + 1,
			"hour %d: wallet and recorder count the same rows immediately" % hour)
		check(hour == 0 or FileAccess.get_file_as_string(path + ".bak") == previous,
			"hour %d: only one replacement at the hour boundary" % hour)
		var held: Array = h.levels_at(20500, hour)
		# (rhythm, 293e6c7) the hour's row is the six levels of the person's real rhythm, not the brain's cell levels
		check(held == Array(r.rhythm.levels()), "hour %d: records this hour's first levels" % hour)
		check(r.actions.commit({"kind": "sensed", "line": 3, "act": "walk", "source": "motion", "addon": "body",
			"frame": out.frame, "completion_id": "history-hour-%d" % hour}, clock.ticks_ms()).ok,
			"hour %d: a real feed changes levels inside the hour" % hour)
		for repeat in 1:
			# A valid sentinel backup detects even identical writes, without wall-clock sleeps.
			var marker: String = '{"sentinel": %d}' % repeat
			var f = FileAccess.open(path + ".bak", FileAccess.WRITE)
			f.store_string(marker)
			f.close()
			clock.advance_ms(1000)
			out = r.tick(clock.ticks_ms())
			check(FileAccess.get_file_as_string(path) == raw and FileAccess.get_file_as_string(path + ".bak") == marker
				and h.levels_at(20500, hour) == held, "hour %d tick %d: no history write or replacement" % [hour, repeat])
		for k in range(int(out.periods.present) + 1):
			var day: int = out.periods.day
			var levels: Array = h.levels_at(day, 2 * k)
			if levels.is_empty():
				levels = h.levels_at(day - 1, 23) if k == 0 else h.levels_at(day, 2 * k - 1)
			check(out.periods.lived[k].figure == (null if levels.is_empty() else Forecast.figure(levels)),
				"hour %d period %d reads the shared rows" % [hour, k])
		previous = raw
		if hour < 23:
			clock.advance_ms(3_599_000)
	var saved = History.new(path)
	check(saved.mine() == h.mine() and saved.mine().size() == 24, "disk holds the same 24 hourly rows")
	# Reconstruct the time reader inside the last hour: it must not overwrite that row.
	r.tick_time = TickTime.new(clock, h, String(r.receipts.path) + ".birth.json")
	r.tick(clock.ticks_ms())
	check(FileAccess.get_file_as_string(path) == previous, "reader restart in the same hour preserves the first row")
	var original = r.mesh
	var capture = HistoryMesh.new()
	r.mesh = capture
	r.actions._history_linked("peer")
	check(capture.sent.size() == 1 and capture.sent[0].rows == saved.mine(), "send_history receives exactly the wallet and periods' rows")
	r.mesh = original
