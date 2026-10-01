extends SceneTree

## N7 -- THE ESCAPE, ON THE CONNECTOME.
##
## A shadow grows for 300 ms and the giant fibre fires ONCE. Not twice, not
## every frame it is over the line: the 300 ms latch in fly_connectome.gd is
## what turns a crossing into an escape, the same way the sketch's giant fibre
## turns one shock into one startle.
##
## And the other half, which is the half that is easy to lose: a flat frame
## never fires. A tier that startles at nothing is worse than no tier.

const FlyConnectomeScript := preload("res://scripts/logic/brain/fly_connectome.gd")

const PACK := "res://tests/golden/ffbrain-toy-pack"
const DT := 0.016
const RAMP_SEC := 0.3
const RAMP_PEAK := 0.4
## The looming at which the toy pack's LPLC2 -> GF chain crosses GF_THRESH:
## r_gf = 2 cells x 2.0 x (INJECT_GAIN x loom) = 8 x loom, and GF_THRESH is 2.0.
const CROSS_AT := 0.25
const WITHIN_FRAMES := 5

var passes: int = 0
var failures: int = 0
var fired: Array = []


func check(ok: bool, label: String) -> void:
	if ok:
		passes += 1
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	print("\n--- TEST CONNECTOME ESCAPE (one shadow, one startle) ---")
	FlyConnectomeScript.override_pack_dir = PACK
	_test_flat_never()
	_test_the_ramp_fires_once()
	_test_the_latch_holds()
	FlyConnectomeScript.override_pack_dir = ""
	print("\nPassed: %d, Failed: %d" % [passes, failures])
	print("=== %s ===" % ("ALL PASS" if failures == 0 else "FAILURES"))
	quit(0 if failures == 0 else 1)


func _new() -> RefCounted:
	var fc: RefCounted = FlyConnectomeScript.new()
	fired = []
	fc.startled.connect(func(i: float, why: String): fired.append([i, why]))
	return fc


func _test_flat_never() -> void:
	print("\n[a] nothing happens for two seconds")
	var fc: RefCounted = _new()
	for i in range(125):
		fc.feed({"looming": 0.0}, DT)
	check(fired.is_empty(), "a flat frame never startles (%d fired)" % fired.size())
	check(not bool(fc.state()["is_startled"]), "and the state says so too")
	check(float(fc.state()["startle"]) < 0.5, "and the startle read-out is low (%.3f)"
		% float(fc.state()["startle"]))


func _test_the_ramp_fires_once() -> void:
	print("\n[b] a shadow grows 0 -> %.1f over %d ms" % [RAMP_PEAK, int(RAMP_SEC * 1000.0)])
	var fc: RefCounted = _new()
	var frames: int = int(RAMP_SEC / DT)
	var cross_frame: int = -1
	var fire_frame: int = -1
	for i in range(frames):
		var loom: float = RAMP_PEAK * (float(i + 1) / float(frames))
		if cross_frame < 0 and loom >= CROSS_AT:
			cross_frame = i
		var before: int = fired.size()
		fc.feed({"looming": loom}, DT)
		if fire_frame < 0 and fired.size() > before:
			fire_frame = i
	check(cross_frame >= 0, "the ramp crosses the giant fibre's line at frame %d" % cross_frame)
	check(fired.size() == 1, "the shadow startles exactly once (%d)" % fired.size())
	check(fire_frame >= 0 and fire_frame - cross_frame <= WITHIN_FRAMES and fire_frame >= cross_frame,
		"and it fires within %d frames of the crossing (crossed %d, fired %d)"
			% [WITHIN_FRAMES, cross_frame, fire_frame])
	if not fired.is_empty():
		check(float(fired[0][0]) > 0.0, "the startle carries an intensity (%.3f)" % float(fired[0][0]))
		check(String(fired[0][1]) != "", "and a reason (%s)" % String(fired[0][1]))
	check(bool(fc.state()["is_startled"]), "the state is startled while the shadow is there")


func _test_the_latch_holds() -> void:
	print("\n[c] the shadow stays, and the latch decides")
	var fc: RefCounted = _new()
	# Hold well over the line for a whole second: 300 ms of latch means at most
	# four escapes in that second, and never one per frame.
	for i in range(63):
		fc.feed({"looming": RAMP_PEAK}, DT)
	check(fired.size() >= 1, "a held shadow startles at least once (%d)" % fired.size())
	check(fired.size() <= 4, "and the 300 ms latch keeps it to at most four in a second (%d)"
		% fired.size())
	# And then it lets go.
	for i in range(63):
		fc.feed({"looming": 0.0}, DT)
	check(not bool(fc.state()["is_startled"]), "the shadow passes and the fly stands up again")
