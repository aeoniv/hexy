extends SceneTree

## N7 -- THE RING, WALKED.
##
## The toy pack's EPG ring is eight wedges of four cells with a cosine kernel
## and P-EN shift wiring. Two things are asked of it, and they are the two
## things a heading is for:
##
##   a. LEFT ALONE it must still know where it is: ten seconds of zero input
##      and the bump is still one bump (coherence > 0.6) standing where it
##      stood (drift < 0.35 rad).
##   b. TURNED it must turn: +0.5 rad/s of gyro for four seconds and the
##      heading has moved 2.0 +- 0.3 rad, which is that rate times that time.
##
## No FlyWire data is needed for either. The real pack must satisfy the same
## two numbers, which is what makes this a calibration objective and not a
## souvenir of the toy.

const FlyConnectomeScript := preload("res://scripts/logic/brain/fly_connectome.gd")

const PACK := "res://tests/golden/ffbrain-toy-pack"
const DT := 0.016
const SETTLE_SEC := 10.0
const TURN_SEC := 4.0
const YAW := 0.5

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
	print("\n--- TEST CONNECTOME RING (a bump that holds, and turns) ---")
	FlyConnectomeScript.override_pack_dir = PACK
	check(FlyConnectomeScript.why_unavailable() == "",
		"the toy pack resolves (%s)" % FlyConnectomeScript.resolve_pack_dir())

	var fc: RefCounted = FlyConnectomeScript.new()
	check(fc.available(), "the connectome loads (%s)" % fc.why)
	if not fc.available():
		_finish()
		return
	check(fc.n == 104, "the toy net is 104 neurons (got %d)" % fc.n)
	check(fc.state().get("tier", "") == "real", "state() says tier=real")

	# -- a. ten seconds of nothing at all ------------------------------------
	var frames: int = int(SETTLE_SEC / DT)
	for i in range(frames):
		fc.feed({}, DT)
	var settled: float = float(fc.state()["heading_rad"])
	var coh: float = float(fc.state()["coherence"])
	check(coh > 0.6, "a bump forms and holds from zero input (coherence %.3f > 0.6)" % coh)

	var drift: float = 0.0
	for i in range(frames):
		fc.feed({}, DT)
		drift = maxf(drift, absf(_wrap(float(fc.state()["heading_rad"]) - settled)))
	check(drift < 0.35, "and it wanders less than 0.35 rad over ten more seconds (%.4f)" % drift)
	check(float(fc.state()["coherence"]) > 0.6,
		"and it is still one bump at the end (coherence %.3f)" % float(fc.state()["coherence"]))

	var act: PackedFloat32Array = fc.activity()
	check(act.size() == 8, "activity is still eight numbers")
	var peak_ok: bool = false
	for w in range(8):
		if absf(act[w] - 1.0) < 1e-5:
			peak_ok = true
	check(peak_ok, "activity is normalised to a peak of 1.0")

	# -- b. four seconds of yaw ----------------------------------------------
	var before: float = float(fc.state()["heading_rad"])
	var turned: float = 0.0
	var prev: float = before
	for i in range(int(TURN_SEC / DT)):
		fc.feed({"gyro_yaw_rate": YAW}, DT)
		var now: float = float(fc.state()["heading_rad"])
		turned += _wrap(now - prev)
		prev = now
	check(absf(turned - YAW * TURN_SEC) <= 0.3,
		"+%.1f rad/s for %.0f s turns the heading by %.3f rad (want %.1f +- 0.3)"
			% [YAW, TURN_SEC, turned, YAW * TURN_SEC])
	check(float(fc.state()["coherence"]) > 0.5,
		"and the bump survives the turn (coherence %.3f)" % float(fc.state()["coherence"]))

	# -- and it turns the other way too --------------------------------------
	var back: float = 0.0
	prev = float(fc.state()["heading_rad"])
	for i in range(int(TURN_SEC / DT)):
		fc.feed({"gyro_yaw_rate": -YAW}, DT)
		var now2: float = float(fc.state()["heading_rad"])
		back += _wrap(now2 - prev)
		prev = now2
	check(back < -1.0, "a negative yaw turns it back the other way (%.3f rad)" % back)

	FlyConnectomeScript.override_pack_dir = ""
	_finish()


static func _wrap(a: float) -> float:
	return fposmod(a + PI, TAU) - PI


func _finish() -> void:
	print("\nPassed: %d, Failed: %d" % [passes, failures])
	print("=== %s ===" % ("ALL PASS" if failures == 0 else "FAILURES"))
	quit(0 if failures == 0 else 1)
