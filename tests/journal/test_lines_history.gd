extends SceneTree
## Step B8: the lines' hourly history (scripts/logic/journal/lines_history.gd).
## A store of its own, apart from the journal and the wallet; a sample is the
## six levels with the local day and hour from the one clock's frame; holes
## stay holes; mine and each met Hexy's history kept apart, through save and
## load and through the plain value the mesh will carry; the oracle's record
## (forecasts scored once, casts apart) across a restart. Every file is made
## in this test's own scratch folder (tests/support/scratch.gd).

const H := preload("res://scripts/logic/journal/lines_history.gd")
const F := preload("res://scripts/logic/q6/oracle_forecast.gd")
const Scratch := preload("res://tests/support/scratch.gd")
const ClockScript := preload("res://scripts/logic/senses/clock.gd")
const SRC: String = "res://scripts/logic/journal/lines_history.gd"

var failures: int = 0
var dir: String = ""


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	print("\n--- TEST LINES HISTORY (B8) ---")
	dir = Scratch.make("lines_history")
	check(dir != "" and Scratch.outside_user_folder(dir), "the test's own scratch folder, outside the user folder")
	if dir == "":
		quit(1)
		return
	_test_sample_from_the_clock_frame()
	_test_holes_stay_holes()
	_test_refused()
	_test_two_hexys_apart()
	_test_take_refused()
	_test_oracle_record_across_restart()
	_test_store_of_its_own()
	check(Scratch.remove(dir), "the scratch folder is removed")
	if failures == 0:
		print("--- ALL LINES HISTORY TESTS PASSED ---\n")
		quit(0)
	else:
		print("--- LINES HISTORY TESTS FAILED: ", failures, " ---\n")
		quit(1)


func at(name: String) -> String:
	return dir.path_join(name)


func lv(fig: int) -> Array:
	var out: Array = []
	for i in range(6):
		out.append(1.0 if (fig >> i) & 1 == 1 else 0.0)
	return out


## A fake clock at unix 1,790,000,000 s: day 20717 (20717 x 86,400 =
## 1,789,948,800), 51,200 s into it = 14:13:20 UTC; three hours east the local
## time is 17:13 of local day 20717. The sample carries that day and hour.
func _test_sample_from_the_clock_frame() -> void:
	var s = H.new(at("frame.json"))
	check(s.mine().is_empty() and s.met_ids().is_empty() and s.forecasts().is_empty() and s.casts().is_empty(),
		"a store with no file is empty")
	var c: RefCounted = ClockScript.fake(0, 1_790_000_000_000, 180)
	var day: int = int(c.local_day()["day"])
	var hour: int = int(c.local_time()["hour"])
	check(day == 20717 and hour == 17, "the clock's frame: local day 20717, hour 17 (got %d, %d)" % [day, hour])
	var levels: Array = [0.1, 0.5, 0.9, 0.25, 0.0, 1.0]
	check(s.record(levels, day, hour), "my sample is recorded and on disk")
	var r: Array = s.mine()[0]
	check(int(r[0]) == day and int(r[1]) == hour and r.slice(2) == levels, "the row is [day, hour, six levels]")
	var back = H.new(at("frame.json"))
	check(back.mine() == s.mine(), "it reads back the same after a restart")


## Hours 0, 1 and 3 of day 100: hour 2 is a hole, read as absent, before and
## after a restart, and no row is made for it.
func _test_holes_stay_holes() -> void:
	var s = H.new(at("holes.json"))
	s.record(lv(1), 100, 0)
	s.record(lv(3), 100, 1)
	s.record(lv(7), 100, 3)
	check(s.mine().size() == 3 and s.levels_at(100, 2).is_empty() and s.levels_at(100, 3) == lv(7),
		"three samples, the hour between them a hole (absent)")
	var back = H.new(at("holes.json"))
	check(back.mine().size() == 3 and back.levels_at(100, 2).is_empty() and back.levels_at(100, 1) == lv(3),
		"the history keeps its hourly cells across a restart, the hole still a hole")
	check(back.give("me")["rows"].size() == 3, "the plain value carries the 3 rows, nothing for the hole")
	s.record([0.2, 0.2, 0.2, 0.2, 0.2, 0.2], 100, 1)
	s.record([0.8, 0.8, 0.8, 0.8, 0.8, 0.8], 100, 1)
	check(s.mine().size() == 3 and s.levels_at(100, 1) == [0.8, 0.8, 0.8, 0.8, 0.8, 0.8],
		"two samples in one hour: one row, the hour's latest levels")


func _test_refused() -> void:
	var s = H.new(at("refused.json"))
	var bad: Array = [
		[[0.1, 0.2, 0.3, 0.4, 0.5], 1, 1],
		[[0.1, 0.2, 0.3, 0.4, 0.5, 1.2], 1, 1],
		[[0.1, 0.2, 0.3, 0.4, 0.5, -0.1], 1, 1],
		[[0.1, 0.2, 0.3, 0.4, 0.5, NAN], 1, 1],
		[[0.1, 0.2, 0.3, 0.4, 0.5, INF], 1, 1],
		[[0.1, 0.2, 0.3, 0.4, 0.5, "0.6"], 1, 1],
		[[0.1, 0.2, 0.3, 0.4, 0.5, 0.6], 1, 24],
		[[0.1, 0.2, 0.3, 0.4, 0.5, 0.6], 1, -1],
		[[0.1, 0.2, 0.3, 0.4, 0.5, 0.6], -1, 5],
	]
	var refused: int = 0
	for b: Array in bad:
		if not s.record(b[0], int(b[1]), int(b[2])):
			refused += 1
	check(refused == bad.size() and s.mine().is_empty() and not FileAccess.file_exists(at("refused.json")),
		"not a sample (5 levels, out of 0..1, NaN, INF, a word, hour 24 or -1, day -1): refused, nothing kept")


## A records day 100 hours 5..7, B hours 6..8, each its own levels. Their
## histories reach M as plain values sent through text (as the mesh will
## carry them). M keeps each under the Hexy it came from, apart from its own,
## and they stay apart through save and load.
func _test_two_hexys_apart() -> void:
	var a = H.new(at("a.json"))
	var b = H.new(at("b.json"))
	var m = H.new(at("m.json"))
	for h in [5, 6, 7]:
		a.record([0.9, 0.9, 0.1, 0.1, 0.9, 0.1], 100, h)
	for h in [6, 7, 8]:
		b.record([0.2, 0.7, 0.7, 0.2, 0.2, 0.7], 100, h)
	m.record([0.5, 0.5, 0.5, 0.5, 0.5, 0.5], 100, 6)
	var va: Variant = JSON.parse_string(JSON.stringify(a.give("hexy-a")))
	var vb: Variant = JSON.parse_string(JSON.stringify(b.give("hexy-b")))
	check(va is Dictionary and String(va.get("kind", "")) == H.KIND and String(va.get("hexy", "")) == "hexy-a"
		and not va.has("forecasts") and not va.has("casts"),
		"give() is a plain value (it survives text): kind, the Hexy it came from, its rows, no oracle record")
	check(m.take(va) and m.take(vb), "M takes both histories")
	check(m.met_ids() == PackedStringArray(["hexy-a", "hexy-b"]), "each is kept under the Hexy it came from")
	check(m.levels_at(100, 5, "hexy-a") == [0.9, 0.9, 0.1, 0.1, 0.9, 0.1] and m.levels_at(100, 5, "hexy-b").is_empty()
		and m.levels_at(100, 8, "hexy-a").is_empty() and m.levels_at(100, 8, "hexy-b") == [0.2, 0.7, 0.7, 0.2, 0.2, 0.7],
		"A's hours are A's and B's are B's: hour 5 only A's, hour 8 only B's")
	check(m.mine().size() == 1 and m.levels_at(100, 6) == [0.5, 0.5, 0.5, 0.5, 0.5, 0.5]
		and m.levels_at(100, 5).is_empty(), "my own history stays mine: one row, none of theirs")
	var back = H.new(at("m.json"))
	check(back.met() == m.met() and back.mine() == m.mine() and back.met_ids() == m.met_ids(),
		"after a restart the two histories and mine are still apart, the same rows")
	check(back.met()["hexy-a"].size() == 3 and back.met()["hexy-b"].size() == 3, "3 rows each, kept apart")
	a.record([0.3, 0.3, 0.3, 0.3, 0.3, 0.3], 100, 9)
	check(back.take(JSON.parse_string(JSON.stringify(a.give("hexy-a")))) and back.met()["hexy-a"].size() == 4
		and back.met()["hexy-b"].size() == 3, "taken again later: A's history grows by its new hour, B's is untouched")


func _test_take_refused() -> void:
	var m = H.new(at("take.json"))
	var good: Array = [100, 5, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6]
	check(not m.take({}), "an empty value is refused")
	check(not m.take({"kind": H.KIND, "v": 1, "hexy": "", "rows": [good]}), "no id: refused")
	check(not m.take({"kind": "other", "v": 1, "hexy": "x", "rows": [good]}), "another kind: refused")
	check(not m.take({"kind": H.KIND, "v": 1, "hexy": "x", "rows": [good, [100, 6, 0.1, 0.2, 0.3, 0.4, 0.5, 2.0]]}),
		"a row with a level of 2: the whole history refused")
	check(not m.take({"kind": H.KIND, "v": 1, "hexy": "x", "rows": [[100, 5.5, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6]]}),
		"an hour of 5.5: refused")
	check(m.met_ids().is_empty() and not FileAccess.file_exists(at("take.json")), "nothing refused was kept")


## The table forecast of the oracle test (A x6, B x6, C x6, A x6, B x6 from
## day 20 hour 0, t 480..509): later today made at t 509 (day 21 hour 5) for
## t 515 (day 21 hour 11), figure C = 4. Kept, then the store restarts; the
## sample of hour 11 (figure 6) scores it: 5 of 6. Restarted again it is still
## scored; a second sample of that hour does not score it again. A cast is
## kept apart and never scored.
func _test_oracle_record_across_restart() -> void:
	var s = H.new(at("oracle.json"))
	var figs: Array = []
	for f: int in [1, 2, 4, 1, 2]:
		for k in range(6):
			figs.append(f)
	for k in range(figs.size()):
		s.record(lv(int(figs[k])), 20 + (k / 24), k % 24)
	var f: Dictionary = F.forecast(s.mine(), s.met(), F.HORIZONS[0])
	check(int(f.get("made", -1)) == 509 and int(f.get("for", -1)) == 515 and int(f.get("figure", -1)) == 4,
		"the store's history gives later today's forecast: C for t 515")
	check(s.add_forecast(f), "the forecast is kept")
	var c: Dictionary = F.cast(2, PackedByteArray([0x55, 0xB4, 0xCD, 0x76, 0x06]), 509)
	check(s.add_cast(c) and not s.add_cast(f) and not s.add_forecast(c) and not s.add_forecast({}),
		"the cast is kept apart (a forecast is not a cast, a cast not a forecast)")
	var s2 = H.new(at("oracle.json"))
	check(s2.forecasts().size() == 1 and not s2.forecasts()[0].has("came") and s2.casts().size() == 1,
		"after a restart: one forecast waiting, one cast")
	check(s2.record(lv(6), 21, 11), "the sample of its hour is recorded")
	var r: Dictionary = s2.forecasts()[0]
	check(int(r.get("came", -1)) == 6 and int(r.get("right", -1)) == 5, "and scores it: came 6, 5 of 6 right")
	var s3 = H.new(at("oracle.json"))
	check(int(s3.forecasts()[0].get("came", -1)) == 6 and int(s3.forecasts()[0].get("right", -1)) == 5,
		"scored, after a restart")
	s3.record(lv(63), 21, 11)
	check(int(s3.forecasts()[0].get("came", -1)) == 6 and int(s3.forecasts()[0].get("right", -1)) == 5,
		"a second sample of that hour does not score it again")
	check(not s3.casts()[0].has("came") and String(s3.casts()[0]["method"]) == "cast", "the cast is never scored")
	var run: Dictionary = F.running(s3.forecasts(), "today")
	check(int(run["n"]) == 1 and is_equal_approx(float(run["mean"]), 5.0), "later today: 5 of 6 over 1")
	check(not s3.give("me").has("forecasts") and s3.give("me")["rows"].size() == 31,
		"the exchange carries the 31 samples and no forecast")


## Kept apart from the journal and the wallet: its own file, and it loads
## only the crash-safe writer and the oracle (no journal, receipts or wallet).
func _test_store_of_its_own() -> void:
	var src: String = FileAccess.get_file_as_string(SRC)
	var re := RegEx.new()
	re.compile("res://[^\"'\\s)]*")
	var loads: Array = []
	for m: RegExMatch in re.search_all(src):
		if not m.get_string().begins_with("res://") or m.get_string() == "res://":
			continue
		loads.append(m.get_string())
	loads.sort()
	check(loads == ["res://scripts/logic/journal/safe_write.gd", "res://scripts/logic/q6/oracle_forecast.gd"],
		"it loads only safe_write.gd and the oracle (got %s)" % str(loads))
	check(H.DEFAULT_PATH == "user://lines_history.json", "its own file, user://lines_history.json")
	var text: String = FileAccess.get_file_as_string(at("m.json"))
	var data: Variant = JSON.parse_string(text)
	check(data is Dictionary and String(data.get("kind", "")) == H.KIND and data.has("mine") and data.has("met"),
		"its file says what it is: %s, mine and met apart" % H.KIND)
