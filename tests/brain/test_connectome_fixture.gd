extends SceneTree

## N7 -- THE DETERMINISM FIXTURE.
##
## A 64-neuron net and 100 input frames, checked in as JSON, and one vector of
## 64 potentials that the reference step must reproduce EXACTLY -- not to a
## tolerance, bit for bit -- after the hundredth frame. That is the whole point
## of the float32 round-tripping in fly_connectome_ref.gd: if a single
## intermediate is allowed to stay a 64-bit double, this test goes red.
##
## When an IxMnn singleton with ffbrain_step is present (a device run), the
## native answer is compared to the reference at 1e-6 as well. On desktop there
## is no singleton and that half is skipped, out loud.

const RefScript := preload("res://scripts/logic/brain/fly_connectome_ref.gd")

const FIXTURE := "res://tests/golden/ffbrain_fixture.json"
const NATIVE_TOL := 1e-6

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
	print("\n--- TEST CONNECTOME FIXTURE (reference step determinism) ---")
	var fx: Dictionary = _load_fixture()
	if fx.is_empty():
		check(false, "tests/golden/ffbrain_fixture.json loads")
		_finish()
		return
	check(true, "fixture loads (n=%d, %d frames)" % [int(fx.get("n", 0)), (fx.get("inputs", []) as Array).size()])

	var net: RefCounted = RefScript.new()
	check(net.load_from_dict(fx), "reference loads the fixture net (%s)" % net.load_error)
	if not net.loaded:
		_finish()
		return
	check(net.n == int(fx["n"]), "n is %d" % net.n)
	check(net.nnz == (fx["indices"] as Array).size(), "nnz is %d" % net.nnz)

	var frames: Array = fx["inputs"]
	var dt: float = float(fx.get("dt_ms", 16.0))
	var last: PackedFloat32Array = PackedFloat32Array()
	for f in frames:
		var inp: PackedFloat32Array = _f32(f)
		last = net.step(inp, dt)
	check(last.size() == net.n, "the hundredth frame returns %d rates" % last.size())

	var golden: Variant = fx.get("golden_v100", null)
	if typeof(golden) != TYPE_ARRAY or (golden as Array).size() != net.n:
		check(false, "golden_v100 is a %d-long array" % net.n)
		_finish()
		return

	var mismatches: int = 0
	var worst: float = 0.0
	var worst_j: int = -1
	for j in range(net.n):
		var want: float = float((golden as Array)[j])
		var got: float = net.v[j]
		var d: float = absf(got - want)
		if d > worst:
			worst = d
			worst_j = j
		# Exact: the golden was written from float32 values, so the only honest
		# comparison is against the float32 rounding of what is in the JSON.
		if not _same_f32(got, want):
			mismatches += 1
	check(mismatches == 0,
		"v after frame 100 equals the golden exactly (%d/%d differ, worst %.9f at neuron %d)"
			% [mismatches, net.n, worst, worst_j])

	# Re-running from a fresh net must give the same answer again.
	var net2: RefCounted = RefScript.new()
	net2.load_from_dict(fx)
	for f in frames:
		net2.step(_f32(f), dt)
	var same: bool = true
	for j in range(net.n):
		if net2.v[j] != net.v[j]:
			same = false
			break
	check(same, "a second run of the same 100 frames is bit-identical")

	_test_native(fx, net)
	_finish()


## The device half. No singleton means no claim, and that is not a failure.
func _test_native(fx: Dictionary, ref_net: RefCounted) -> void:
	if not Engine.has_singleton("IxMnn"):
		print("SKIP: no IxMnn singleton on %s -- native vs reference is a device check"
			% OS.get_name())
		return
	var ix: Object = Engine.get_singleton("IxMnn")
	if not ix.has_method("ffbrain_step") or not ix.has_method("ffbrain_load"):
		print("SKIP: IxMnn has no ffbrain_step -- plugin predates ixmnn/4")
		return
	# The native side loads a pack directory, not a dict, so the fixture is
	# spilled to a temp pack first.
	var dir: String = "user://ffbrain_fixture_pack"
	if not _spill(fx, dir):
		check(false, "the fixture spills to a pack for the native op")
		return
	if not bool(ix.call("ffbrain_load", ProjectSettings.globalize_path(dir))):
		check(false, "IxMnn.ffbrain_load takes the fixture pack")
		return
	var dt: float = float(fx.get("dt_ms", 16.0))
	var worst: float = 0.0
	for f in (fx["inputs"] as Array):
		ix.call("ffbrain_step", _f32(f), dt)
	var native: PackedFloat32Array = _f32(ix.call("ffbrain_step", _f32((fx["inputs"] as Array)[0]), dt))
	# One extra frame on both sides, so the comparison is like for like.
	ref_net.step(_f32((fx["inputs"] as Array)[0]), dt)
	for j in range(mini(native.size(), ref_net.n)):
		worst = maxf(worst, absf(native[j] - maxf(0.0, ref_net.v[j])))
	check(worst <= NATIVE_TOL, "native agrees with the reference to 1e-6 (worst %.9f)"
		% worst)


func _spill(fx: Dictionary, dir: String) -> bool:
	DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(dir.path_join("weights.csr"), FileAccess.WRITE)
	if f == null:
		return false
	var n: int = int(fx["n"])
	var idx: Array = fx["indices"]
	f.store_buffer("FFB1".to_ascii_buffer())
	f.store_32(n)
	f.store_32(idx.size())
	for x in (fx["indptr"] as Array):
		f.store_32(int(x))
	for x in idx:
		f.store_32(int(x))
	for x in (fx["data"] as Array):
		f.store_float(float(x))
	for x in (fx["tau_ms"] as Array):
		f.store_float(float(x))
	for x in (fx["bias"] as Array):
		f.store_float(float(x))
	for x in (fx["mod_class"] as Array):
		f.store_8(int(x))
	f.close()
	var c := FileAccess.open(dir.path_join("config.json"), FileAccess.WRITE)
	if c == null:
		return false
	c.store_string(JSON.stringify({"version": 1, "n": n, "dt_ms": fx.get("dt_ms", 16)}))
	c.close()
	return true


## Two floats are the same float32 when their float32 bit patterns match. The
## golden lives in JSON as decimal text, so it comes back as a double that is
## only equal to the stored float32 after being rounded to one.
static func _same_f32(a: float, b: float) -> bool:
	var pair: PackedFloat32Array = PackedFloat32Array([a, b])
	return pair[0] == pair[1]


static func _f32(src: Variant) -> PackedFloat32Array:
	var out: PackedFloat32Array = PackedFloat32Array()
	if typeof(src) == TYPE_PACKED_FLOAT32_ARRAY:
		return src as PackedFloat32Array
	out.resize(src.size())
	for i in range(src.size()):
		out[i] = float(src[i])
	return out


func _load_fixture() -> Dictionary:
	if not FileAccess.file_exists(FIXTURE):
		return {}
	var f := FileAccess.open(FIXTURE, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


func _finish() -> void:
	print("\nPassed: %d, Failed: %d" % [passes, failures])
	print("=== %s ===" % ("ALL PASS" if failures == 0 else "FAILURES"))
	quit(0 if failures == 0 else 1)
