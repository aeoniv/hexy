extends SceneTree

## N8 step 7 knob 2 / N10 step 4 -- THE ENCODE SEAM.
## `MnnRuntime.ffbrain_encode` (`scripts/brain/mnn_runtime.gd`) now has two
## halves: the native `ffbrain_encode` op on a phone whose aar owns it and
## whose one `ixmnn-ffbrain` lease holds this very network, and otherwise the
## ref path -- `FlyConnectomeRef.reset()` then `frames` calls to `step`. The
## two are the same five lines in the same order, so they must agree to the
## float, and on this desktop only the second half can run.
##
## FOUR GATES, all on exact float equality:
##   1. the seam == a manual `FlyConnectomeRef` loop (toy pack);
##   2. the seam resets before stepping, so a reused ref == a fresh one;
##   3. the seam == `tests/fixtures/ffbrain_encode_golden.txt`, the same file
##      `tests/native/ffbrain_encode_test.cpp` holds `FFBrain::encode` to --
##      that is how the C++ and the GDScript are pinned to ONE answer without
##      an NDK or a phone in this loop;
##   4. `FlySkillMemory.encode`, the one call site that was rewired to go
##      through the seam, produces the same sparse code the hand-rolled loop
##      it replaced produced -- on the toy pack and on the real FlyWire pack
##      when this machine has one.

## PORT SPLIT PART (s2 voice) of tests/test_ffbrain_encode_ref_parity.gd:
## gates 1-3, which call MnnRuntime.ffbrain_encode (now
## scripts/logic/voice/mnn_runtime.gd). Gate 4 (the FlySkillMemory.encode call
## site) is ported in tests/brain/test_ffbrain_encode_ref_parity.gd. The golden
## moved with these gates: tests/voice/fixtures/ffbrain_encode_golden.txt.

const FlyConnectomeRefScript := preload("res://scripts/logic/brain/fly_connectome_ref.gd")
const MnnRuntimeScript := preload("res://scripts/logic/voice/mnn_runtime.gd")

const TOY_PACK := "res://tests/golden/ffbrain-toy-pack"
## What `tests/export_ffbrain_encode_golden.gd` wrote and what
## `tests/native/ffbrain_encode_test.cpp` measures the C++ against. Checking it
## here too is what keeps the two halves of the parity from drifting apart in
## opposite directions with nobody noticing.
const GOLDEN := "res://tests/voice/fixtures/ffbrain_encode_golden.txt"
const ENCODE_DT_MS := 4.0
const FRAMES := 32

var _failures := 0


func _initialize() -> void:
	_test_bit_exact_parity()
	_test_reset_between_calls()
	_test_matches_native_golden()
	quit(0 if _failures == 0 else 1)


func _check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		_failures += 1
		print("FAIL: ", label)


func _make_ref() -> FlyConnectomeRefScript:
	var ref: FlyConnectomeRefScript = FlyConnectomeRefScript.new()
	var ok: bool = ref.load_from_pack(TOY_PACK)
	_check(ok, "toy pack loads for the ref connectome")
	return ref


func _drive_input(n: int, seed_val: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var v: PackedFloat32Array = PackedFloat32Array()
	v.resize(n)
	for i in range(n):
		v[i] = rng.randfn(0.0, 1.0)
	return v


func _test_bit_exact_parity() -> void:
	var ref_manual: FlyConnectomeRefScript = _make_ref()
	var ref_via_stub: FlyConnectomeRefScript = _make_ref()
	if ref_manual == null or ref_via_stub == null:
		return

	var input: PackedFloat32Array = _drive_input(int(ref_manual.n), 99)

	# The hand-rolled loop `FlySkillMemory._encode` already uses.
	ref_manual.reset()
	var manual_rates: PackedFloat32Array = PackedFloat32Array()
	for _f in range(FRAMES):
		manual_rates = ref_manual.step(input, ENCODE_DT_MS)

	var runtime: MnnRuntimeScript = MnnRuntimeScript.new()
	var stub_rates: PackedFloat32Array = runtime.ffbrain_encode(ref_via_stub, input, FRAMES, ENCODE_DT_MS)

	_check(manual_rates.size() == stub_rates.size() and manual_rates.size() > 0,
		"ffbrain_encode returns the same-sized rate vector as the manual loop")
	var exact: bool = manual_rates.size() == stub_rates.size()
	if exact:
		for i in range(manual_rates.size()):
			if manual_rates[i] != stub_rates[i]:
				exact = false
				break
	_check(exact, "ffbrain_encode is bit-exact with FlyConnectomeRef stepped by hand, to the float")


func _test_reset_between_calls() -> void:
	var ref: FlyConnectomeRefScript = _make_ref()
	if ref == null:
		return
	var runtime: MnnRuntimeScript = MnnRuntimeScript.new()
	var input_a: PackedFloat32Array = _drive_input(int(ref.n), 1)
	var input_b: PackedFloat32Array = _drive_input(int(ref.n), 2)

	var first: PackedFloat32Array = runtime.ffbrain_encode(ref, input_a, FRAMES, ENCODE_DT_MS)
	# A second, independent call on the same ref (different drive) must reset
	# the potential first -- same contract as FlySkillMemory._encode's own
	# ref.reset() before each window -- so it must NOT depend on where the
	# first call left `v`.
	var fresh_ref: FlyConnectomeRefScript = _make_ref()
	var second_from_fresh: PackedFloat32Array = runtime.ffbrain_encode(fresh_ref, input_b, FRAMES, ENCODE_DT_MS)
	var second_from_reused: PackedFloat32Array = runtime.ffbrain_encode(ref, input_b, FRAMES, ENCODE_DT_MS)

	var same: bool = second_from_fresh.size() == second_from_reused.size()
	if same:
		for i in range(second_from_fresh.size()):
			if second_from_fresh[i] != second_from_reused[i]:
				same = false
				break
	_check(same, "ffbrain_encode resets the ref before stepping, so a reused ref matches a fresh one")
	_check(first.size() > 0, "the first call itself produced a rate vector")


## THE CROSS-CHECK WITH THE NATIVE TEST. `tests/fixtures/ffbrain_encode_golden.txt`
## carries the toy network, one drive and the rates the reference answered, as
## raw float32 bit patterns. `tests/native/ffbrain_encode_test.cpp` holds
## `FFBrain::encode` to that file; this holds the GDScript seam to the same
## file. If the reference moves, both fail, and the fixture is regenerated on
## purpose with `tests/export_ffbrain_encode_golden.gd`.
func _test_matches_native_golden() -> void:
	if not FileAccess.file_exists(GOLDEN):
		print("SKIP: no golden at %s -- run tests/export_ffbrain_encode_golden.gd" % GOLDEN)
		return
	var f := FileAccess.open(GOLDEN, FileAccess.READ)
	if f == null:
		_check(false, "the native golden opens")
		return
	var fields: Dictionary = {}
	for line in f.get_as_text().split("
", false):
		var parts: PackedStringArray = String(line).strip_edges().split(" ", false)
		if parts.size() >= 2:
			fields[parts[0]] = parts.slice(1)
	f.close()
	if not (fields.has("input") and fields.has("golden_rates") and fields.has("frames")):
		_check(false, "the native golden has input/golden_rates/frames")
		return

	var ref: FlyConnectomeRefScript = _make_ref()
	if ref == null:
		return
	var input: PackedFloat32Array = _f32_from_hex(fields["input"])
	var golden: PackedFloat32Array = _f32_from_hex(fields["golden_rates"])
	var frames: int = int(String(fields["frames"][0]))
	_check(input.size() == int(ref.n), "the golden's drive is the toy network's width")

	var runtime: MnnRuntimeScript = MnnRuntimeScript.new()
	var rates: PackedFloat32Array = runtime.ffbrain_encode(ref, input, frames, ENCODE_DT_MS)
	var exact: bool = rates.size() == golden.size() and golden.size() > 0
	if exact:
		for i in range(golden.size()):
			if rates[i] != golden[i]:
				exact = false
				break
	_check(exact, "ffbrain_encode reproduces the golden the native test is held to, to the float")


## Bit patterns back into float32, the same way the C++ side reads them.
static func _f32_from_hex(tokens: Variant) -> PackedFloat32Array:
	var arr: Array = tokens as Array
	var bytes: PackedByteArray = PackedByteArray()
	bytes.resize(arr.size() * 4)
	for i in range(arr.size()):
		bytes.encode_u32(i * 4, String(arr[i]).hex_to_int())
	return bytes.to_float32_array()
