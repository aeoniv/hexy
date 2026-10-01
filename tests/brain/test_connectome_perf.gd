extends SceneTree

## N7 -- WHAT THE REFERENCE STEP COSTS.
##
## Two numbers, both printed as FFBRAIN_STEP_P95_US so a log can be grepped:
##
##   the toy pack      104 neurons, 1252 edges. ASSERTED under 5 ms, because
##                     this is the size every headless test runs at and a test
##                     suite that takes a second per frame is a test suite
##                     nobody runs.
##   a synthetic net   2000 neurons, 200k edges -- the shape the real FlyWire
##                     pack will be. NOT asserted. GDScript is an interpreter
##                     and 200k multiply-adds in it is what it is; this number
##                     is the answer to one question, "is the desktop fallback
##                     usable at all, or does the editor need the native op
##                     too?", and it belongs in the log where a human can read
##                     it rather than in a threshold that guesses for them.
##
## The phone does not run this path at all: on Android with ixmnn/4 the native
## op steps the same math in ~0.25 ms, and this file is its ceiling, not its
## budget.

const FlyConnectomeScript := preload("res://scripts/logic/brain/fly_connectome.gd")
const RefScript := preload("res://scripts/logic/brain/fly_connectome_ref.gd")

const PACK := "res://tests/golden/ffbrain-toy-pack"
const TOY_FRAMES := 400
const BIG_N := 2000
const BIG_NNZ_PER_ROW := 100     # 2000 x 100 = 200k edges
const BIG_FRAMES := 40
const TOY_BUDGET_US := 5000.0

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
	print("\n--- TEST CONNECTOME PERF (the reference step's ceiling) ---")
	print("host: %s" % OS.get_name())
	_toy()
	_big()
	print("\nPassed: %d, Failed: %d" % [passes, failures])
	print("=== %s ===" % ("ALL PASS" if failures == 0 else "FAILURES"))
	quit(0 if failures == 0 else 1)


func _toy() -> void:
	print("\n[a] the toy pack, through the whole adapter")
	FlyConnectomeScript.override_pack_dir = PACK
	var fc: RefCounted = FlyConnectomeScript.new()
	if not fc.available():
		check(false, "the toy pack loads (%s)" % fc.why)
		return
	var net: RefCounted = fc.net
	check(net != null, "the reference path is the one being timed")
	var inp: PackedFloat32Array = PackedFloat32Array()
	inp.resize(fc.n)
	for i in range(fc.n):
		inp[i] = float(i % 7) * 0.1

	for i in range(20):
		net.step(inp, 16.0)          # warm the interpreter
	var samples: PackedFloat64Array = PackedFloat64Array()
	for i in range(TOY_FRAMES):
		var t0: int = Time.get_ticks_usec()
		net.step(inp, 16.0)
		samples.append(float(Time.get_ticks_usec() - t0))
	var p95: float = _p95(samples)
	print("FFBRAIN_STEP_P95_US=%.1f  (toy pack, n=%d nnz=%d, reference)"
		% [p95, net.n, net.nnz])
	check(p95 < TOY_BUDGET_US, "the toy step's p95 is under %.0f us (%.1f)"
		% [TOY_BUDGET_US, p95])

	# And the same again through feed(), which is what the app actually calls:
	# the injection table and the read-outs, not only the step.
	var fs: PackedFloat64Array = PackedFloat64Array()
	for i in range(TOY_FRAMES):
		var t0: int = Time.get_ticks_usec()
		fc.feed({"gyro_yaw_rate": 0.1}, 0.016)
		fs.append(float(Time.get_ticks_usec() - t0))
	print("FFBRAIN_FEED_P95_US=%.1f  (toy pack, injection + step + read-outs)" % _p95(fs))
	FlyConnectomeScript.override_pack_dir = ""


func _big() -> void:
	print("\n[b] a synthetic %d-neuron / %dk-edge net -- printed, not asserted"
		% [BIG_N, BIG_N * BIG_NNZ_PER_ROW / 1000])
	var net: RefCounted = RefScript.new()
	check(net.load_from_dict(_synthetic()), "the synthetic net loads (%s)" % net.load_error)
	if not net.loaded:
		return
	var inp: PackedFloat32Array = PackedFloat32Array()
	inp.resize(BIG_N)
	for i in range(BIG_N):
		inp[i] = float(i % 11) * 0.05
	for i in range(3):
		net.step(inp, 16.0)
	var samples: PackedFloat64Array = PackedFloat64Array()
	for i in range(BIG_FRAMES):
		var t0: int = Time.get_ticks_usec()
		net.step(inp, 16.0)
		samples.append(float(Time.get_ticks_usec() - t0))
	var p95: float = _p95(samples)
	print("FFBRAIN_STEP_P95_US=%.1f  (synthetic, n=%d nnz=%d, reference)"
		% [p95, net.n, net.nnz])
	print("FFBRAIN_NOTE: a 16 ms frame is 16000 us; the reference path is %s on this host"
		% ("inside a frame" if p95 < 16000.0 else "over a frame, so desktop wants the native op"))
	check(true, "the synthetic net stepped %d times without error" % BIG_FRAMES)


## A deterministic band-diagonal net of the shape the FlyWire pack will have.
## The structure does not matter for timing; the edge COUNT does.
func _synthetic() -> Dictionary:
	var indptr: PackedInt32Array = PackedInt32Array([0])
	var indices: PackedInt32Array = PackedInt32Array()
	var data: PackedFloat32Array = PackedFloat32Array()
	var s: int = 0x46464232
	for j in range(BIG_N):
		for k in range(BIG_NNZ_PER_ROW):
			s = (s * 1664525 + 1013904223) & 0xFFFFFFFF
			indices.append((j + k * 17 + (s >> 20)) % BIG_N)
			data.append((float(s & 0xFFFF) / 65536.0 - 0.5) * 0.02)
		indptr.append(indices.size())
	var tau: PackedFloat32Array = PackedFloat32Array()
	var bias: PackedFloat32Array = PackedFloat32Array()
	tau.resize(BIG_N)
	tau.fill(20.0)
	bias.resize(BIG_N)
	bias.fill(0.0)
	return {
		"n": BIG_N, "dt_ms": 16,
		"indptr": indptr, "indices": indices, "data": data,
		"tau_ms": tau, "bias": bias, "mod_class": [],
	}


static func _p95(samples: PackedFloat64Array) -> float:
	if samples.is_empty():
		return 0.0
	var sorted: Array = []
	for x in samples:
		sorted.append(float(x))
	sorted.sort()
	var idx: int = clampi(int(ceil(0.95 * float(sorted.size()))) - 1, 0, sorted.size() - 1)
	return float(sorted[idx])
