extends SceneTree
## THE VOICE HAND-INS (this repo's own test, not a frozen one).
##
## Q6 and brain may not load voice, so the points they left open for the
## voice tech are handed in by the shell (scripts/integration/hand_ins.gd).
## This proves:
##   1. with nothing handed in, Q6Core has no native source, FlySkillMemory has
##      no encoder and FlyConnectome has no external models dir;
##   2. HandIns.wire() hands in the seam's singleton (null headless), the voice
##      runtime as the skill-memory encoder, and ModelStore's models dir;
##   3. a plugin standing in for IxMnn at the seam reaches Q6Core through the
##      wiring, and a stale one never does;
##   4. FlyConnectome.REQUIRED_PLUGIN_VERSION (a literal in brain) equals
##      MnnRuntime.REQUIRES;
##   5. FlySkillMemory._encode_rates reproduces the native encode golden
##      (tests/voice/fixtures/ffbrain_encode_golden.txt, the file the C++
##      FFBrain::encode test is held to) on the toy pack, with nothing handed
##      in (the brain's own ref path) and with the voice runtime handed in.
##   6. Qwen.config (HexyConfig; since s2 learning wired by hand_ins.gd
##      wire_config, which hands in whatever HexyConfig.peek() answers): null
##      is the frozen config defaults (80 tokens, one sentence), a handed-in
##      config overrides them.

const Q6CoreScript = preload("res://scripts/logic/q6/q6_core.gd")
const FlySkillMemoryScript = preload("res://scripts/logic/brain/fly_skill_memory.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const SeamScript = preload("res://scripts/logic/voice/seam.gd")
const MnnRuntimeScript = preload("res://scripts/logic/voice/mnn_runtime.gd")
const ModelStoreScript = preload("res://scripts/logic/voice/model_store.gd")
const HandIns = preload("res://scripts/integration/hand_ins.gd")

const TOY_PACK := "res://tests/golden/ffbrain-toy-pack"
const GOLDEN := "res://tests/voice/fixtures/ffbrain_encode_golden.txt"
const ENCODE_DT_MS := 4.0

var failed: bool = false


class FakeIxMnn extends RefCounted:
	var version := "ixmnn/9"
	func plugin_version() -> String:
		return version


func _initialize() -> void:
	_reset()

	# 1. Nothing handed in.
	check(Q6CoreScript._singleton() == null, "no hand-in: Q6Core has no native source")
	check(not FlySkillMemoryScript.encoder_factory.is_valid(), "no hand-in: FlySkillMemory has no encoder")
	check(FlyConnectomeScript.external_models_dir == "", "no hand-in: FlyConnectome has no external models dir")

	# 2. The shell's wiring, headless.
	HandIns.wire()
	check(SeamScript.ixmnn() == null and Q6CoreScript._singleton() == null,
		"headless: the seam answers null and Q6Core is handed null (desktop arithmetic)")
	check(FlySkillMemoryScript.encoder_factory.is_valid(), "the encoder factory is handed in")
	var rt: Object = FlySkillMemoryScript.encoder_factory.call()
	check(rt != null and rt.get_script() == MnnRuntimeScript, "and it builds the voice MnnRuntime")
	check(FlyConnectomeScript.external_models_dir == ModelStoreScript.get_external_storage_dir()
		and FlyConnectomeScript.external_models_dir != "",
		"FlyConnectome.external_models_dir is ModelStore's dir (%s)" % FlyConnectomeScript.external_models_dir)
	HandIns.wire()
	check(Q6CoreScript._singleton() == null and FlySkillMemoryScript.encoder_factory.is_valid(),
		"wire() is idempotent")

	# 3. A plugin at the seam reaches the cube through the wiring.
	var fake := FakeIxMnn.new()
	check(SeamScript._attach_for_test(fake), "a fake at REQUIRES passes the seam's handshake")
	HandIns.wire()
	check(Q6CoreScript._singleton() == fake, "and wire() hands that singleton to Q6Core.attach_native")
	var stale := FakeIxMnn.new()
	stale.version = "ixmnn/7"
	check(not SeamScript._attach_for_test(stale), "a stale fake fails the handshake")
	HandIns.wire()
	check(Q6CoreScript._singleton() == null, "and Q6Core is handed null, never the stale plugin")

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
		check(wired._mnn != null and wired._mnn.get_script() == MnnRuntimeScript,
			"wired: the encode goes through the handed-in MnnRuntime")
		check(_same(rates2, g["golden_rates"]),
			"wired: FlySkillMemory._encode_rates == the native golden, to the float")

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

	_reset()
	quit(1 if failed else 0)


class ConfigStub extends RefCounted:
	func get_value(key: String) -> Variant:
		return {"qwen.max_tokens": 40, "qwen.one_line_only": true, "qwen.max_sentences": 2}.get(key)


func _reset() -> void:
	SeamScript.reset_for_test()
	Q6CoreScript.attach_native(null)
	Q6CoreScript.release_lease_for_test()
	FlySkillMemoryScript.encoder_factory = Callable()
	FlyConnectomeScript.external_models_dir = ""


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
