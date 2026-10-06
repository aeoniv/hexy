extends SceneTree
## THE VOICE HAND-INS (this repo's own test, not a frozen one).
##
## Q6 and brain may not load voice, so the points they left open for the
## voice tech are handed in by the shell (scripts/integration/hand_ins.gd).
## This proves:
##   1. with nothing handed in, Q6Core and FlySkillMemory have no native source
##      and FlyConnectome has no external models dir;
##   2. HandIns.wire() hands in the seam's singleton (null headless) to both
##      Q6Core and FlySkillMemory, and ModelStore's models dir;
##   3. a plugin standing in for IxMnn at the seam reaches Q6Core and
##      FlySkillMemory through the wiring, and a stale one never does;
##   4. FlyConnectome.REQUIRED_PLUGIN_VERSION (a literal in brain) equals
##      MnnRuntime.REQUIRES;
##   5. FlySkillMemory._encode_rates reproduces the native encode golden
##      (tests/voice/fixtures/ffbrain_encode_golden.txt, the file the C++
##      FFBrain::encode test is held to) on the toy pack, with nothing handed
##      in and after wire() (headless: the same ref path);
##   6. Qwen.config (HexyConfig; since s2 learning wired by hand_ins.gd
##      wire_config, which hands in whatever HexyConfig.peek() answers): null
##      is the frozen config defaults (80 tokens, one sentence), a handed-in
##      config overrides them;
##   7. (B6c) the encode FlySkillMemory now makes itself on a handed-in plugin
##      gives what MnnRuntime.ffbrain_encode gave on the same plugin, window
##      for window: the lease check (ffbrain_count == ref.n), the ref path
##      when the lease holds another network, the runtime is not ready, the
##      aar is too old (and the latch), or the answer has the wrong width; and
##      a whole encode() through a bit-exact plugin is the code the ref path
##      gives.

const Q6CoreScript = preload("res://scripts/logic/q6/q6_core.gd")
const FlySkillMemoryScript = preload("res://scripts/logic/brain/fly_skill_memory.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const FlyConnectomeRefScript = preload("res://scripts/logic/brain/fly_connectome_ref.gd")
const SeamScript = preload("res://scripts/logic/voice/seam.gd")
const MnnRuntimeScript = preload("res://scripts/logic/voice/mnn_runtime.gd")
const ModelStoreScript = preload("res://scripts/logic/voice/model_store.gd")
const HandIns = preload("res://scripts/integration/hand_ins.gd")

const TOY_PACK := "res://tests/golden/ffbrain-toy-pack"
const GOLDEN := "res://tests/voice/fixtures/ffbrain_encode_golden.txt"
const ENCODE_DT_MS := 4.0

var failed: bool = false


class FakeIxMnn extends RefCounted:
	var version := "ixmnn/10"
	func plugin_version() -> String:
		return version


## A plugin that owns the native encode, as far as the encode seam asks: the
## handshake, `runtime_ready`, the lease's neuron count and `ffbrain_encode`.
## `answer` is what the post returns (null = an aar older than the op); when
## `exact` holds a loaded ref, the answer is that ref's own reset-and-step, the
## bit-exact contract of FFBrain::encode. `posts` counts the posts.
class FakeNative extends RefCounted:
	var version := "ixmnn/10"
	var ready := true
	var count := 0
	var answer: Variant = null
	var exact: RefCounted = null
	var posts := 0
	func plugin_version() -> String:
		return version
	func runtime_ready() -> bool:
		return ready
	func ffbrain_count() -> int:
		return count
	func ffbrain_encode(input: PackedFloat32Array, frames: int, dt_ms: float) -> Variant:
		posts += 1
		if exact != null:
			exact.reset()
			var rates := PackedFloat32Array()
			for _f in range(frames):
				rates = exact.step(input, dt_ms)
			return rates
		return answer


func _initialize() -> void:
	_reset()

	# 1. Nothing handed in.
	check(Q6CoreScript._singleton() == null, "no hand-in: Q6Core has no native source")
	check(FlySkillMemoryScript._native_source == null, "no hand-in: FlySkillMemory has no native source")
	check(FlyConnectomeScript.external_models_dir == "", "no hand-in: FlyConnectome has no external models dir")

	# 2. The shell's wiring, headless.
	HandIns.wire()
	check(SeamScript.ixmnn() == null and Q6CoreScript._singleton() == null and FlySkillMemoryScript._native_source == null,
		"headless: the seam answers null and Q6Core and FlySkillMemory are handed null (the ref path)")
	check(FlyConnectomeScript.external_models_dir == ModelStoreScript.get_external_storage_dir()
		and FlyConnectomeScript.external_models_dir != "",
		"FlyConnectome.external_models_dir is ModelStore's dir (%s)" % FlyConnectomeScript.external_models_dir)
	HandIns.wire()
	check(Q6CoreScript._singleton() == null and FlySkillMemoryScript._native_source == null,
		"wire() is idempotent")

	# 3. A plugin at the seam reaches the cube and the skill memory through the wiring.
	var fake := FakeIxMnn.new()
	check(SeamScript._attach_for_test(fake), "a fake at REQUIRES passes the seam's handshake")
	HandIns.wire()
	check(Q6CoreScript._singleton() == fake, "and wire() hands that singleton to Q6Core.attach_native")
	check(FlySkillMemoryScript._native_source == fake, "and to FlySkillMemory.attach_native")
	var stale := FakeIxMnn.new()
	stale.version = "ixmnn/7"
	check(not SeamScript._attach_for_test(stale), "a stale fake fails the handshake")
	HandIns.wire()
	check(Q6CoreScript._singleton() == null and FlySkillMemoryScript._native_source == null,
		"and both are handed null, never the stale plugin")

	# 4. One version string for brain and voice.
	check(FlyConnectomeScript.REQUIRED_PLUGIN_VERSION == MnnRuntimeScript.REQUIRES,
		"FlyConnectome.REQUIRED_PLUGIN_VERSION == MnnRuntime.REQUIRES (%s)" % MnnRuntimeScript.REQUIRES)

	# 5. The brain's encode against the native golden.
	_reset()
	var g: Dictionary = _golden()
	check(not g.is_empty(), "the native golden reads (input, golden_rates, frames)")
	if not g.is_empty():
		var bare: RefCounted = FlySkillMemoryScript.new()
		check(bare.load_pack(TOY_PACK), "the toy pack loads for FlySkillMemory")
		var input: PackedFloat32Array = g["input"]
		check(input.size() == int(bare._ref.n), "the golden's drive is the toy network's width")
		var rates: PackedFloat32Array = bare._encode_rates(input, int(g["frames"]), ENCODE_DT_MS)
		check(_same(rates, g["golden_rates"]),
			"no hand-in: FlySkillMemory._encode_rates == the native golden, to the float")
		HandIns.wire()
		var wired: RefCounted = FlySkillMemoryScript.new()
		wired.load_pack(TOY_PACK)
		var rates2: PackedFloat32Array = wired._encode_rates(input, int(g["frames"]), ENCODE_DT_MS)
		check(_same(rates2, g["golden_rates"]),
			"wired (headless, no plugin): FlySkillMemory._encode_rates == the native golden, to the float")

	# 6. Qwen.config (HexyConfig; null until a drawer is built).
	_reset()
	var q: Qwen = Qwen.new()
	check(Qwen.config == null and q.max_tokens() == 80
		and q.clip("One. Two. Three.") == "One.",
		"no config handed in: the frozen config defaults (80 tokens, one line, one sentence)")
	Qwen.config = ConfigStub.new()
	check(q.max_tokens() == 40 and q.clip("One. Two. Three.") == "One. Two.",
		"a handed-in config overrides the budget and the sentence count")
	Qwen.config = null
	q.free()

	# 7. (B6c) The encode on a handed-in plugin, the old seam against the new.
	_reset()
	_native_encode_both_ways()

	_reset()
	quit(1 if failed else 0)


class ConfigStub extends RefCounted:
	func get_value(key: String) -> Variant:
		return {"qwen.max_tokens": 40, "qwen.one_line_only": true, "qwen.max_sentences": 2}.get(key)


func _reset() -> void:
	SeamScript.reset_for_test()
	Q6CoreScript.attach_native(null)
	Q6CoreScript.release_lease_for_test()
	FlySkillMemoryScript.attach_native(null)
	FlyConnectomeScript.external_models_dir = ""


## (B6c) What MnnRuntime.ffbrain_encode answered on a plugin and what
## FlySkillMemory._encode_rates answers on the same plugin handed in must be the
## same floats, scenario by scenario. The toy network is the golden's, so the
## ref path's answer is known (the golden) and the plugin's answer is made to
## differ from it: which half ran is then read from the values and from the
## posts the plugin counted.
func _native_encode_both_ways() -> void:
	var g: Dictionary = _golden()
	if g.is_empty():
		check(false, "the native golden reads for the plugin scenarios")
		return
	var input: PackedFloat32Array = g["input"]
	var frames: int = int(g["frames"])
	var golden: PackedFloat32Array = g["golden_rates"]
	var other: PackedFloat32Array = PackedFloat32Array()
	other.resize(golden.size())
	for i in range(golden.size()):
		other[i] = golden[i] * 0.5 + 1.0
	check(not _same(other, golden), "the plugin's stand-in answer differs from the ref path's")
	var n: int = golden.size()

	# The lease holds this network and the plugin answers: both trust the post.
	var held: Dictionary = _through_both(_native(true, n, other), input, frames, 2)
	check(_same(held.old_rates, other) and _same(held.new_rates, other),
		"lease holds this network: old and new both return the plugin's answer")
	check(held.old_posts == 2 and held.new_posts == 2, "and each posted once per window (%d, %d)" % [held.old_posts, held.new_posts])

	# The lease holds another network: no post, the ref path.
	var other_net: Dictionary = _through_both(_native(true, n + 1, other), input, frames, 2)
	check(_same(other_net.old_rates, golden) and _same(other_net.new_rates, golden),
		"lease holds another network (count != ref.n): old and new both take the ref path")
	check(other_net.old_posts == 0 and other_net.new_posts == 0, "and neither posted")

	# The runtime is not ready: no post, the ref path.
	var cold: Dictionary = _through_both(_native(false, n, other), input, frames, 2)
	check(_same(cold.old_rates, golden) and _same(cold.new_rates, golden) and cold.old_posts == 0 and cold.new_posts == 0,
		"runtime not ready: old and new both take the ref path, no post")

	# An aar older than the op answers null: the ref path, and no second ask.
	var old_aar: Dictionary = _through_both(_native(true, n, null), input, frames, 2)
	check(_same(old_aar.old_rates, golden) and _same(old_aar.new_rates, golden),
		"aar without ffbrain_encode (null): old and new both take the ref path")
	check(old_aar.old_posts == 1 and old_aar.new_posts == 1,
		"and both latch off after the first ask (%d, %d posts for two windows)" % [old_aar.old_posts, old_aar.new_posts])

	# An answer of the wrong width is not trusted.
	var short: PackedFloat32Array = other.slice(0, n - 1)
	var wrong: Dictionary = _through_both(_native(true, n, short), input, frames, 1)
	check(_same(wrong.old_rates, golden) and _same(wrong.new_rates, golden),
		"an answer of the wrong width: old and new both take the ref path")

	# A whole encode() through a bit-exact plugin is the code the ref path gives.
	var window: PackedFloat32Array = PackedFloat32Array()
	var ref_code: PackedInt32Array = PackedInt32Array()
	var bare: RefCounted = FlySkillMemoryScript.new()
	bare.load_pack(TOY_PACK)
	bare.configure(2, 32, 8)
	window.resize(2 * 32)
	for t in range(32):
		for c in range(2):
			window[t * 2 + c] = sin(float(t) * 0.35 + float(c) * 0.7)
	ref_code = bare.encode(window)
	var exact: FakeNative = _native(true, n, null)
	var twin: RefCounted = FlyConnectomeRefScript.new()
	twin.load_from_pack(TOY_PACK)
	exact.exact = twin
	FlySkillMemoryScript.attach_native(exact)
	var native_mem: RefCounted = FlySkillMemoryScript.new()
	native_mem.load_pack(TOY_PACK)
	native_mem.configure(2, 32, 8)
	var native_code: PackedInt32Array = native_mem.encode(window)
	FlySkillMemoryScript.attach_native(null)
	check(ref_code.size() > 0 and exact.posts == 1,
		"encode() on the plugin posted once and the ref path made a code (%d cells)" % ref_code.size())
	check(native_code == ref_code, "encode() through a bit-exact plugin is the ref path's code, cell for cell")


func _native(ready: bool, count: int, answer: Variant) -> FakeNative:
	var f: FakeNative = FakeNative.new()
	f.ready = ready
	f.count = count
	f.answer = answer
	return f


## One plugin, two windows through each seam: the old (MnnRuntime with the
## plugin attached, on a ref loaded from the toy pack) and the new (a
## FlySkillMemory handed the plugin). Returns each seam's first answer and how
## many posts it made over `windows` windows.
func _through_both(fake: FakeNative, input: PackedFloat32Array, frames: int, windows: int) -> Dictionary:
	var out: Dictionary = {}
	var ref: RefCounted = FlyConnectomeRefScript.new()
	ref.load_from_pack(TOY_PACK)
	var rt: MnnRuntimeScript = MnnRuntimeScript.new()
	rt._attach_plugin_for_test(fake)
	fake.posts = 0
	for w in range(windows):
		var r: PackedFloat32Array = rt.ffbrain_encode(ref, input, frames, ENCODE_DT_MS)
		if w == 0:
			out["old_rates"] = r
	out["old_posts"] = fake.posts
	var mem: RefCounted = FlySkillMemoryScript.new()
	mem.load_pack(TOY_PACK)
	FlySkillMemoryScript.attach_native(fake)
	fake.posts = 0
	for w in range(windows):
		var r2: PackedFloat32Array = mem._encode_rates(input, frames, ENCODE_DT_MS)
		if w == 0:
			out["new_rates"] = r2
	out["new_posts"] = fake.posts
	FlySkillMemoryScript.attach_native(null)
	return out


func _golden() -> Dictionary:
	var text: String = FileAccess.get_file_as_string(GOLDEN)
	var fields: Dictionary = {}
	for line in text.split("\n", false):
		var parts: PackedStringArray = String(line).strip_edges().split(" ", false)
		if parts.size() >= 2:
			fields[parts[0]] = parts.slice(1)
	if not (fields.has("input") and fields.has("golden_rates") and fields.has("frames")):
		return {}
	return {
		"input": _f32_from_hex(fields["input"]),
		"golden_rates": _f32_from_hex(fields["golden_rates"]),
		"frames": int(String(fields["frames"][0])),
	}


static func _same(a: PackedFloat32Array, b: PackedFloat32Array) -> bool:
	if a.size() != b.size() or a.is_empty():
		return false
	for i in range(a.size()):
		if a[i] != b[i]:
			return false
	return true


## Bit patterns back into float32, the way the C++ side reads them.
static func _f32_from_hex(tokens: Variant) -> PackedFloat32Array:
	var arr: Array = Array(tokens)
	var bytes: PackedByteArray = PackedByteArray()
	bytes.resize(arr.size() * 4)
	for i in range(arr.size()):
		bytes.encode_u32(i * 4, String(arr[i]).hex_to_int())
	return bytes.to_float32_array()


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
