extends SceneTree
## (cu1) THE CATCH-UP ON WAKE: on return the view replays the beat rows the
## keep service kept while the engine's loop was stopped. A stand-in service
## feeds N rows (and the mesh's kept payloads); a stand-in ring records each
## tick's instant and the motion seam's reading at it. Checked: N ticks at
## instants 1 s apart, each with its own row's sample (judged stale against
## the row's age), the payloads handed over by instant, a beat during the
## replay ticks nothing, a 2000-row replay takes four frames (600 a frame),
## a gap wider than the brain's step cap is stepped in 1 s slices without
## senses, and the screen takes over after the last row.

const HexyView = preload("res://scripts/integration/hexy_view.gd")
const KeepAdapter = preload("res://scripts/logic/senses/adapters/ixkeep_adapter.gd")
const MotionSeam = preload("res://scripts/logic/senses/motion_seam.gd")
const CharacterScript = preload("res://scripts/logic/brain/character.gd")
var failed := false


class FakeKeep extends RefCounted:
	signal keep_beat(run: int, count: int)
	var live := false
	var run := 0
	var rows: Array = []
	var inbox: Array = []
	func plugin_version() -> String:
		return "ixmnn/12"
	func keep_start() -> int:
		if live:
			return run
		run += 1
		live = true
		return run
	func keep_stop() -> void:
		live = false
	func keep_running() -> bool:
		return live
	func keep_count() -> int:
		return rows.size()
	## The boot clock the anchor reads (the test sets it).
	var boot: int = 0
	var drains: int = 0
	func keep_anchor() -> int:
		return boot
	## As IxMnn.keep_drain: the oldest rows, at most 3 600 a call, removed.
	func keep_drain() -> String:
		drains += 1
		var out: String = JSON.stringify(rows.slice(0, 3600))
		rows = rows.slice(3600)
		return out
	func keep_inbox_drain() -> String:
		var out: String = JSON.stringify(inbox)
		inbox = []
		return out


class Acts extends RefCounted:
	var habit_days: int = 3
	var forgot: int = 0
	func forget_grants() -> void:
		forgot += 1


## (bg1) The brain's catch-up door: each call recorded.
class StubCharacter extends RefCounted:
	var calls: Array = []
	func catch_up(on: bool) -> void:
		calls.append(on)


class StubBrain extends RefCounted:
	var character := StubCharacter.new()


## The ring's two doors the view uses: its clock and its tick.
class StubRing extends RefCounted:
	## the real Ring has a mesh door (hexy_view reads it); the stub has none wired
	var mesh: Variant = null
	var now: int = 0
	var together: Variant = null
	var actions := Acts.new()
	var brain := StubBrain.new()
	## the real Ring always has senses; the stub has none wired (the proof lines skip)
	var senses: Variant = null
	var ticks: Array = []
	var seen: Array = []
	func clock_ms() -> int:
		return now
	func tick(t: int) -> Dictionary:
		ticks.append(t)
		seen.append(MotionSeam.accelerometer())
		return {"sensed": []}


class StubModel extends RefCounted:
	var settings: Dictionary = {}
	var updates: int = 0
	func saving_now() -> bool:
		return false
	func update(_t: Dictionary, _now: int) -> void:
		updates += 1
	func say(_line: String, _now: int) -> void:
		pass


var view = null
var fake: FakeKeep = null
var ring: StubRing = null
var handed: Array = []


func _initialize() -> void:
	_build()
	_rows()
	_chunks()
	_gap()
	_week()
	_beat_first()
	_deep_sleep()
	_drain_calls()
	check(not ring.brain.character.calls.is_empty() and ring.brain.character.calls.size() % 2 == 0
		and ring.brain.character.calls[0] == true and ring.brain.character.calls[ring.brain.character.calls.size() - 1] == false,
		"(bg1) every replay tells the brain it starts and ends, so the time away is settled, not carried as owed (%s)" % str(ring.brain.character.calls))
	check(ring.actions.forgot > 0, "(bg1) a return reads the OS's grants again (%d)" % ring.actions.forgot)
	view.keep.close()
	view.free()
	KeepAdapter.drain_source = Callable()
	KeepAdapter.inbox_source = Callable()
	MotionSeam.off_screen = false
	MotionSeam.end_replay()
	quit(1 if failed else 0)


func _build() -> void:
	view = HexyView.new()
	ring = StubRing.new()
	view.ring = ring
	view.model = StubModel.new()
	fake = FakeKeep.new()
	view.keep = KeepAdapter.new(fake)
	check(view.keep.open(), "the stand-in keep plugin opens")
	view.keep.beat.connect(view._on_beat)
	KeepAdapter.drain_source = fake.keep_drain
	KeepAdapter.inbox_source = fake.keep_inbox_drain
	view.mesh_hand = func(item: Dictionary) -> void: handed.append([item["text"], ring.ticks.size()])
	view.driver.radios = Callable()


## Leave the screen at `t0` after an on-screen tick there; `n` rows a second
## apart from t0 + 1000 (counts from 1), returned at `back` ms.
func _away(t0: int, n: int, back: int, age_of: Callable = Callable()) -> void:
	ring.now = t0
	view.step()
	fake.boot = t0
	view.notification(NOTIFICATION_APPLICATION_PAUSED)
	for i in n:
		var at: int = t0 + 1000 * (i + 1)
		var age: int = 100 if not age_of.is_valid() else int(age_of.call(i))
		fake.rows.append({"run": fake.run, "count": i + 1, "mono_ms": at, "age_ms": back - at,
			"sensors": {"accelerometer": {"x": float(i + 1), "y": 0.0, "z": 0.0, "age_ms": age}}})
	ring.now = back


func _rows() -> void:
	ring.ticks = []
	ring.seen = []
	handed = []
	var t0: int = 100_000
	_away(t0, 5, t0 + 5_500, func(i: int) -> int: return 4000 if i == 2 else 100)
	fake.inbox = [{"endpoint": "e1", "text": "b", "mono_ms": 0, "age_ms": 1_500},
		{"endpoint": "e1", "text": "a", "mono_ms": 0, "age_ms": 3_000},
		{"endpoint": "e2", "text": "c", "mono_ms": 0, "age_ms": 300}]
	var off_before: int = int(view.off_ticks)
	var got: Array = []
	view.replayed.connect(func(s: Dictionary) -> void: got.append(s), CONNECT_ONE_SHOT)
	view.notification(NOTIFICATION_APPLICATION_RESUMED)
	check(int(view.off_ticks) - off_before == 5, "5 rows, 5 off-screen ticks (%d)" % (int(view.off_ticks) - off_before))
	check(ring.ticks == [t0, t0 + 1000, t0 + 2000, t0 + 3000, t0 + 4000, t0 + 5000, t0 + 5_500],
		"the rows' instants 1 s apart on the one clock, between the last tick and the screen's (%s)" % str(ring.ticks))
	check(ring.seen.size() == 7 and ring.seen[1] == Vector3(1, 0, 0) and ring.seen[2] == Vector3(2, 0, 0)
		and ring.seen[5] == Vector3(5, 0, 0), "each tick reads its own row's sample")
	check(ring.seen.size() == 7 and ring.seen[3] == null, "a row's sample 4 s old at its own instant is absent")
	check(handed == [["a", 3], ["b", 4], ["c", 6]],
		"the mesh's kept payloads handed over by instant, the last after the last row (%s)" % str(handed))
	check(got.size() == 1 and int(got[0]["rows"]) == 5 and int(got[0]["first_ms"]) == t0 + 1000
		and int(got[0]["last_ms"]) == t0 + 5000 and int(got[0]["gap_max_ms"]) == 1000 and int(got[0]["mesh_in"]) == 3,
		"the summary: rows, first and last instants, widest gap, payloads (%s)" % str(got))
	check(not MotionSeam.off_screen and MotionSeam.replayed == null, "after the replay the screen's readings again")
	check(not view.driver.replaying(), "the replay is done")


func _chunks() -> void:
	ring.ticks = []
	var t0: int = 1_000_000
	_away(t0, 2000, t0 + 2_000_500)
	var run: int = fake.run
	view.notification(NOTIFICATION_APPLICATION_RESUMED)
	var frames: int = 1
	check(ring.ticks.size() == 1 + 600 and view.driver.replaying(), "the first frame replays 600 rows and stops (%d)" % ring.ticks.size())
	check(MotionSeam.off_screen, "while replaying the app reads as off screen (the trace is not fed)")
	var n: int = ring.ticks.size()
	fake.keep_beat.emit(run, 2001)
	view._on_beat(2001)
	check(ring.ticks.size() == n and not view.driver.admit_beat(t0 + 2_000_400), "a beat during the replay ticks nothing")
	view.step()
	check(ring.ticks.size() == n, "the screen's loop waits for the replay")
	while view.driver.replaying() and frames < 10:
		view._process(0.016)
		frames += 1
	check(frames == 4, "a 2000-row replay takes 4 frames (%d)" % frames)
	check(ring.ticks.size() == 1 + 2000 + 1 and ring.ticks[2000] == t0 + 2_000_000 and ring.ticks[2001] == t0 + 2_000_500,
		"every row ticked once, then the screen (%d)" % ring.ticks.size())


func _gap() -> void:
	ring.ticks = []
	ring.seen = []
	var t0: int = 5_000_000
	ring.now = t0
	view.step()
	fake.boot = t0
	view.notification(NOTIFICATION_APPLICATION_PAUSED)
	var back: int = t0 + 10_000
	# The oldest rows were dropped at the cap: the first kept row is 5 s after
	# the last tick, the next 3 s after it.
	for at: int in [t0 + 5_000, t0 + 8_000]:
		fake.rows.append({"run": fake.run, "count": at, "mono_ms": at, "age_ms": back - at,
			"sensors": {"accelerometer": {"x": 7.0, "y": 0.0, "z": 0.0, "age_ms": 10}}})
	# A row of another run and one out of order are dropped.
	fake.rows.append({"run": fake.run + 7, "count": t0 + 9_000, "mono_ms": 0, "age_ms": 500, "sensors": {}})
	fake.rows.append({"run": fake.run, "count": 3, "mono_ms": 0, "age_ms": 400, "sensors": {}})
	ring.now = back
	view.notification(NOTIFICATION_APPLICATION_RESUMED)
	var step_ms: int = int(CharacterScript.MAX_STEP_SEC * 1000.0)
	check(step_ms == 1000, "the brain's step cap stays 1 s")
	check(ring.ticks == [t0, t0 + 1000, t0 + 2000, t0 + 3000, t0 + 4000, t0 + 5000, t0 + 6000, t0 + 7000, t0 + 8000, back],
		"a gap above the cap stepped in 1 s slices (%s)" % str(ring.ticks))
	check(ring.seen.size() == 10 and ring.seen[1] == null and ring.seen[4] == null and ring.seen[5] == Vector3(7, 0, 0)
		and ring.seen[6] == null, "slices step without senses, rows with theirs")


## A week away with the buffer full: the missing span before the first kept
## row is stepped in 3 600 slices (an hour's ticks), evenly spread, then the rows.
func _week() -> void:
	ring.ticks = []
	var t0: int = 10_000_000
	ring.now = t0
	view.step()
	fake.boot = t0
	view.notification(NOTIFICATION_APPLICATION_PAUSED)
	var week: int = 7 * 86_400_000
	var back: int = t0 + week + 5_000
	for i in 5:
		var at: int = t0 + week + i * 1000
		fake.rows.append({"run": fake.run, "count": i + 1, "mono_ms": at, "age_ms": back - at, "sensors": {}})
	ring.now = back
	view.notification(NOTIFICATION_APPLICATION_RESUMED)
	var frames: int = 1
	while view.driver.replaying() and frames < 100:
		view._process(0.016)
		frames += 1
	check(ring.ticks.size() == 1 + 3600 + 5 + 1, "a 7-day gap: 3 600 slices plus the 5 rows (%d ticks)" % (ring.ticks.size() - 2))
	var ordered: bool = true
	for i in range(1, ring.ticks.size()):
		ordered = ordered and int(ring.ticks[i]) > int(ring.ticks[i - 1])
	check(ordered and int(ring.ticks[3600]) < t0 + week and int(ring.ticks[3601]) == t0 + week,
		"the slices spread over the week in order, then the rows")


## A beat queued before the RESUMED notification: it drains and replays the
## rows (its own among them) instead of ticking at now past them; the return
## then drains nothing more. N ticks, in order.
func _beat_first() -> void:
	ring.ticks = []
	var t0: int = 50_000_000
	_away(t0, 8, t0 + 8_200)
	var off_before: int = int(view.off_ticks)
	fake.keep_beat.emit(fake.run, 8)
	check(int(view.off_ticks) - off_before == 8 and ring.ticks.slice(1) == range(1, 9).map(func(i: int) -> int: return t0 + 1000 * i),
		"a beat before the return replays the 8 rows first (%s)" % str(ring.ticks))
	view.notification(NOTIFICATION_APPLICATION_RESUMED)
	check(int(view.off_ticks) - off_before == 8 and int(ring.ticks[ring.ticks.size() - 1]) == t0 + 8_200,
		"the return replays nothing twice and the screen takes over")


## Deep sleep: the boot clock ran an hour the engine's clock did not, so the
## rows placed by the start's anchor land past now: clamped back into
## (last tick, now], all N, in order, 1 s apart, counted.
func _deep_sleep() -> void:
	ring.ticks = []
	var t0: int = 60_000_000
	ring.now = t0
	view.step()
	fake.boot = 900_000
	view.notification(NOTIFICATION_APPLICATION_PAUSED)
	var n: int = 6
	var slept: int = 3_600_000
	for i in n:
		fake.rows.append({"run": fake.run, "count": i + 1, "mono_ms": 900_000 + slept + 1000 * (i + 1), "age_ms": 0, "sensors": {}})
	ring.now = t0 + 7_000
	var got: Array = []
	view.replayed.connect(func(s: Dictionary) -> void: got.append(s), CONNECT_ONE_SHOT)
	view.notification(NOTIFICATION_APPLICATION_RESUMED)
	var rows: Array = ring.ticks.slice(1, 1 + n)
	var ok: bool = rows.size() == n
	for i in rows.size():
		ok = ok and int(rows[i]) > t0 and int(rows[i]) <= t0 + 7_000 and (i == 0 or int(rows[i]) - int(rows[i - 1]) == 1000)
	check(ok, "rows an hour past now after deep sleep: all %d replayed in (last tick, now], 1 s apart (%s)" % [n, str(rows)])
	check(got.size() == 1 and int(got[0]["clamped"]) == n and int(got[0]["rows"]) == n, "and counted as clamped (%s)" % str(got))


## The service hands at most 3 600 rows a call: the adapter calls until none.
func _drain_calls() -> void:
	ring.ticks = []
	var t0: int = 70_000_000
	_away(t0, 8000, t0 + 8_000_500)
	fake.drains = 0
	view.notification(NOTIFICATION_APPLICATION_RESUMED)
	while view.driver.replaying():
		view._process(0.016)
	check(fake.drains == 4 and ring.ticks.size() == 1 + 8000 + 1, "8 000 rows drained in 3 calls (and one empty): %d calls, %d ticks" % [fake.drains, ring.ticks.size() - 2])


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
