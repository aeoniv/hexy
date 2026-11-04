extends "res://tests/integration/test_wiring_mesh.gd"
## (B13 slice 2) HEXY LIVES OFF SCREEN: the keep service's beat ticks the ring
## while the engine's loop is stopped, decided by the one clock; the hour and
## a night of beats write the history; the notification refused is said once.
## One real ring (toy pack) under the app's own view code, a stand-in keep
## plugin (as tests/senses/test_keep_adapter.gd), a recorded radios door.
const HexyView = preload("res://scripts/integration/hexy_view.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const KeepAdapter = preload("res://scripts/logic/senses/adapters/ixkeep_adapter.gd")
const MotionSeam = preload("res://scripts/logic/senses/motion_seam.gd")

class FakeKeep extends RefCounted:
	signal keep_beat(run: int, count: int)
	var live := false
	var run := 0
	var beats := 0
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
		return beats
	func beat() -> void:
		beats += 1
		keep_beat.emit(run, beats)


var view = null
var fake: FakeKeep = null
var radios: Array = []


func run_case() -> void:
	var r = new_ring(0, true)
	view = HexyView.new()
	view.ring = r
	view.model = ScreenModel.new()
	view.model.config = r.config
	view.model.ring = r
	fake = FakeKeep.new()
	view.keep = KeepAdapter.new(fake)
	check(view.keep.open(), "the stand-in keep plugin opens")
	view.keep.beat.connect(view._on_beat)
	view.driver.radios = func(on: bool) -> Variant:
		radios.append(on)
		return "advertising=1 discovery=1 peers=0"
	_drivers(r)
	_hour_and_night(r)
	_notice()
	MotionSeam.off_screen = false
	view.keep.close()
	view.free()


func now() -> int:
	return clock.ticks_ms()


func ticked_at(r: Object, t: int) -> bool:
	return int(r.last_tick.get("time_ms", -1)) == t


func _drivers(r: Object) -> void:
	view.step()
	check(ticked_at(r, now()), "on screen the loop ticks the ring")
	clock.advance_ms(1000)
	fake.beat()
	check(not ticked_at(r, now()) and radios.is_empty(),
		"a beat with no run (the service did not start) ticks nothing and never asks the radios")
	view.step()
	check(ticked_at(r, now()), "the loop ticks each second")
	# Leave the screen: the engine's loop stops, the service's beat goes on.
	view.notification(NOTIFICATION_APPLICATION_PAUSED)
	check(MotionSeam.off_screen and fake.live, "leaving the screen: the seam reads off screen and the run starts")
	clock.advance_ms(1000)
	fake.beat()
	check(not ticked_at(r, now()) and radios == [true],
		"the first beat holds the radios; within LOOP_ALIVE_MS of the loop's last tick it does not tick")
	var before: int = int(view.off_ticks)
	for i in 5:
		clock.advance_ms(1000)
		fake.beat()
		check(ticked_at(r, now()), "off screen, beat %d ticks the ring" % i)
	check(int(view.off_ticks) == before + 5 and radios == [true], "five beats, five ticks, the radios asked once")
	var t: int = now()
	view.step()
	check(int(view.off_ticks) == before + 5 and ticked_at(r, t) and int(view.driver.last_ms) == t,
		"the loop at the beat's instant does not tick again")
	clock.advance_ms(300)
	view.step()
	check(int(view.driver.last_ms) == t, "the loop's first frame 300 ms after a beat does not double it")
	clock.advance_ms(700)
	fake.beat()
	check(int(view.off_ticks) == before + 5, "once the loop runs, a beat ticks nothing")
	view.step()
	check(ticked_at(r, now()), "the loop has taken over")
	# Back off screen, then return: the loop takes over at once, the run stops.
	clock.advance_ms(2000)
	fake.beat()
	check(ticked_at(r, now()), "a beat ticks once the loop is quiet")
	var old_run: int = fake.run
	clock.advance_ms(1000)
	view.notification(NOTIFICATION_APPLICATION_RESUMED)
	check(ticked_at(r, now()) and not MotionSeam.off_screen and not fake.live and radios == [true, false],
		"return: the loop ticks at once, the seam reads the engine, the run stops, the radios go back")
	clock.advance_ms(2000)
	fake.keep_beat.emit(old_run, 99)
	check(not ticked_at(r, now()), "a beat of the stopped run ticks nothing")


## An hour crossed off screen writes its row once; a night (8 hours of beats
## fifteen minutes apart on the handed-in clock: the full brain is too slow
## for the 120 s runner at a minute apart) writes eight.
func _hour_and_night(r: Object) -> void:
	view.notification(NOTIFICATION_APPLICATION_PAUSED)
	var rows: int = r.history.mine().size()
	var into: int = posmod(clock.local_ms(), 3_600_000)
	clock.advance_ms(3_600_000 - into - 1500)
	for i in 3:
		clock.advance_ms(1000)
		fake.beat()
	check(r.history.mine().size() == rows + 1, "an hour crossed off screen writes its row once (%d -> %d)" % [rows, r.history.mine().size()])
	rows = r.history.mine().size()
	var ticks: int = 0
	for i in 8 * 4:
		clock.advance_ms(900_000)
		fake.beat()
		ticks += 1
	check(r.history.mine().size() == rows + 8, "a night of %d beats writes eight rows (%d)" % [ticks, r.history.mine().size() - rows])
	_trace(r)
	view.notification(NOTIFICATION_APPLICATION_RESUMED)


## (b13s2c) The Live trace is not fed by the 1 Hz beats; the first on-screen
## read starts it afresh.
func _trace(r: Object) -> void:
	var live: Node = r.actions.live
	check(is_instance_valid(live), "the ring has its Live senses")
	for i in 5:
		clock.advance_ms(1000)
		fake.beat()
	var before: int = live.row_count()
	for i in 5:
		clock.advance_ms(1000)
		fake.beat()
	check(live.row_count() == before and live.rows_between(0, 1 << 60).size() == before,
		"ticks off screen leave the trace as it was (%d rows)" % live.row_count())
	view.notification(NOTIFICATION_APPLICATION_RESUMED)
	clock.advance_ms(50)
	r.tick(now())
	check(live.row_count() == 1, "the first on-screen read starts a fresh trace (%d rows)" % live.row_count())
	view.notification(NOTIFICATION_APPLICATION_PAUSED)


## The notification refused: said once at the first return after a run, not
## again, again only after the answer changed and was refused again.
func _notice() -> void:
	var d = HexyView.Driver.new()
	check(d.notice("denied") == "", "no run off screen: nothing said")
	d.admit_beat(10_000)
	check(d.notice("denied") == HexyView.Driver.REFUSED_LINE, "the first return after a run with it refused: said")
	d.admit_beat(20_000)
	check(d.notice("denied") == "" and d.notice("denied") == "", "not said again")
	check(d.notice("granted") == "", "granted: nothing")
	d.admit_beat(30_000)
	check(d.notice("denied") == HexyView.Driver.REFUSED_LINE, "refused again after a change: said again")
	d.admit_beat(40_000)
	check(d.notice(null) == "", "not asked on this Android: nothing")
	check(HexyView.notice_state({"permissions": {"notifications": "denied"}}) == null,
		"off Android the state reads absent")
	check(not HexyView.Driver.REFUSED_LINE.contains("?") and HexyView.Driver.REFUSED_LINE.length() <= 120,
		"one plain line within the stream's length")
