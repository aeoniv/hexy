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

const FlyConnectomeRefScript := preload("res://scripts/logic/brain/fly_connectome_ref.gd")
## PORT SPLIT (s1 brain): gates 1-3 call MnnRuntime.ffbrain_encode
## (scripts/logic/voice/mnn_runtime.gd); they are the part
## tests/voice/test_ffbrain_encode_ref_parity_voice.gd (ported s2 voice), and
## the golden moved with them to tests/voice/fixtures/ffbrain_encode_golden.txt
## (GOLDEN below is unused here). Gate 4 -- the
## FlySkillMemory.encode call site, which with no runtime handed in runs the ref
## path itself -- runs here unchanged.
const FlySkillMemoryScript := preload("res://scripts/logic/brain/fly_skill_memory.gd")

const TOY_PACK := "res://tests/golden/ffbrain-toy-pack"
## The FlyWire pack, when this machine has one. Absent is a SKIP, not a FAIL.
const REAL_PACK := "res://packs/ffbrain-flywire-v2"  # The bundled v2 pack; B4 recalibrates its EPG weights and time constants
## What `tests/export_ffbrain_encode_golden.gd` wrote and what
## `tests/native/ffbrain_encode_test.cpp` measures the C++ against. Checking it
## here too is what keeps the two halves of the parity from drifting apart in
## opposite directions with nobody noticing.
const GOLDEN := "res://tests/fixtures/ffbrain_encode_golden.txt"
const ENCODE_DT_MS := 4.0
const FRAMES := 32
## The window shape `tests/test_skill_memory.gd` teaches on.
const CHANNELS := 2
const SAMPLES := 32

var _failures := 0


func _initialize() -> void:
	_test_skill_memory_call_site(TOY_PACK, "toy pack")
	if DirAccess.dir_exists_absolute(REAL_PACK):
		_test_skill_memory_call_site(REAL_PACK, "real FlyWire pack")
	else:
		print("SKIP: no real pack at %s" % REAL_PACK)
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


## N10 step 4 -- THE CALL SITE ITSELF. `FlySkillMemory.encode` no longer loops
## over `_ref` by hand: it asks `MnnRuntime.ffbrain_encode` for the rates. On
## this desktop there is no plugin, so that is the ref path, and the code it
## produces must be EXACTLY the code the old hand-rolled loop produced. The
## check is the whole encode, not just the rate vector: featurise, project,
## inject, FRAMES steps, top-k -- because it is the code a skill is taught on.
func _test_skill_memory_call_site(pack: String, label: String) -> void:
	var mem: RefCounted = FlySkillMemoryScript.new()
	if not mem.load_pack(pack):
		_check(false, "%s loads for FlySkillMemory (%s)" % [label, mem.load_error])
		return
	_check(true, "%s loads for FlySkillMemory" % label)

	# The claws only exist after configure(); an unconfigured memory encodes
	# nothing at all, and "both sides answered nothing" is not a parity check.
	mem.configure(CHANNELS, SAMPLES, 8)

	var values: PackedFloat32Array = _window(mem)
	var got: PackedInt32Array = mem.encode(values)
	_check(got.size() > 0, "%s: the call site produced a sparse code (%d cells)" % [label, got.size()])

	# The same window, stepped by hand on a SECOND ref loaded from the same
	# pack -- the loop that used to stand inside `encode`.
	var manual: PackedInt32Array = _encode_by_hand(mem, values, pack)
	var same: bool = got.size() == manual.size()
	if same:
		for i in range(got.size()):
			if got[i] != manual[i]:
				same = false
				break
	_check(same, "%s: the ref-path fallback through the call site is bit-exact with a manual FlyConnectomeRef loop" % label)

	# And it is stable: the same window twice is the same code, so nothing the
	# seam does leaks state between windows.
	var again: PackedInt32Array = mem.encode(values)
	var stable: bool = again.size() == got.size()
	if stable:
		for i in range(got.size()):
			if again[i] != got[i]:
				stable = false
				break
	_check(stable, "%s: encoding the same window twice gives the same code" % label)


## The old loop, spelled out: drive the memory's own featuriser/projection, then
## step a fresh ref FRAMES times and take the same top-k the memory takes.
func _encode_by_hand(mem: RefCounted, values: PackedFloat32Array, pack: String) -> PackedInt32Array:
	var ref: FlyConnectomeRefScript = FlyConnectomeRefScript.new()
	if not ref.load_from_pack(pack):
		return PackedInt32Array()
	mem._featurize(values)
	mem._project()
	var input: PackedFloat32Array = PackedFloat32Array()
	input.resize(int(ref.n))
	input.fill(0.0)
	var kc_in: PackedInt32Array = mem._kc_in
	for i in range(kc_in.size()):
		input[kc_in[i]] = mem.INJECT_GAIN * mem._drive[i]
	ref.reset()
	var rates: PackedFloat32Array = PackedFloat32Array()
	for _f in range(int(mem.FRAMES)):
		rates = ref.step(input, mem.ENCODE_DT_MS)
	var out: PackedInt32Array = mem._sparse_code_of(rates)
	out.sort()
	return out


## A window with something in it: a wave on every channel, phase-shifted, so the
## featuriser has a level, a velocity and a trace to work with.
func _window(mem: RefCounted) -> PackedFloat32Array:
	var ch: int = int(mem.channels)
	var sm: int = int(mem.samples)
	var v: PackedFloat32Array = PackedFloat32Array()
	v.resize(ch * sm)
	for t in range(sm):
		for c in range(ch):
			v[t * ch + c] = sin(float(t) * 0.35 + float(c) * 0.7)
	return v


## Bit patterns back into float32, the same way the C++ side reads them.
static func _f32_from_hex(tokens: Variant) -> PackedFloat32Array:
	var arr: Array = tokens as Array
	var bytes: PackedByteArray = PackedByteArray()
	bytes.resize(arr.size() * 4)
	for i in range(arr.size()):
		bytes.encode_u32(i * 4, String(arr[i]).hex_to_int())
	return bytes.to_float32_array()
