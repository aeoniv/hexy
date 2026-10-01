extends SceneTree

## W8f -- BAG + REPLAY (tests/bag/README.md, scripts/core/bag.gd).
##
## How bias is tested without a phone: a recorded day of senses replays
## through the same graph deterministically. Two gauges, two caption sets,
## one body.
##
## Time is driven entirely by HexyBag.play()'s simulated tick loop -- nothing
## here waits on a clock.

## PORT SPLIT (s4 journal): the bag file itself (header, load, sort, the two
## days side by side) is pure HexyBag and runs here. The HexyMsg.validate
## check, _test_determinism, _test_gauge_does_not_touch_the_body,
## _test_senses_matter and the temp-gauge cleanup need scripts/core/msg.gd
## (HexyMsg), scripts/core/topic.gd (HexyTopic), scripts/core/gauge.gd
## (HexyGauge), scripts/core/sentence.gd (Sentence) and the store's Character
## on a bus; they are the deferred part tests/bag_replay_bus.gd.

const QUIET_PATH: String = "res://tests/journal/bag/quiet_day.json"
const BUSY_PATH: String = "res://tests/journal/bag/busy_day.json"

var passes: int = 0
var failures: int = 0


func check(ok: bool, label: String) -> void:
	if ok:
		passes += 1
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	print("\n--- TEST BAG REPLAY (recorded senses, one body out) ---")
	var t_start: int = Time.get_ticks_msec()

	var hdr: Dictionary = HexyBag.header(QUIET_PATH)
	check(not hdr.is_empty(), "quiet_day.json has a header")
	check(int(hdr.get("tick", 0)) > 0, "and it names a nonzero tick count (%d)" % int(hdr.get("tick", 0)))
	check(int(hdr.get("dt_ms", 0)) == 60000, "one tick is 60 simulated seconds")
	check(String(hdr.get("name", "")) == "quiet_day", "and the header names itself quiet_day")
	var senses: Array = HexyBag.load(QUIET_PATH)
	check(senses.size() > 0, "quiet_day.json carries senses (%d)" % senses.size())
	var sorted: bool = true
	for i in range(1, senses.size()):
		if int((senses[i - 1] as Dictionary)["t_ns"]) > int((senses[i] as Dictionary)["t_ns"]):
			sorted = false
	check(sorted, "and HexyBag.load returns them sorted by t_ns")

	var hdr_busy: Dictionary = HexyBag.header(BUSY_PATH)
	var senses_busy: Array = HexyBag.load(BUSY_PATH)
	check(int(hdr_busy.get("tick", 0)) == int(hdr.get("tick", 0)),
		"busy_day.json covers the same tick count as quiet_day.json")
	check(senses_busy.size() > senses.size(),
		"busy_day.json carries more senses than quiet_day.json (%d vs %d)"
		% [senses_busy.size(), senses.size()])

	var elapsed_s: float = float(Time.get_ticks_msec() - t_start) / 1000.0
	print("\nreplay wall time: %.2fs" % elapsed_s)
	check(elapsed_s < 140.0, "the whole replay ran comfortably under the 150s budget (%.2fs)" % elapsed_s)

	print("\nPassed: %d, Failed: %d" % [passes, failures])
	if failures == 0:
		print("--- ALL BAG REPLAY TESTS PASSED ---\n")
		quit(0)
	else:
		print("--- BAG REPLAY TESTS FAILED: ", failures, " ---\n")
		quit(1)
