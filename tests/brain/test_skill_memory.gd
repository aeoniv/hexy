extends SceneTree

## N8 -- THE MUSHROOM BODY LEARNS A SKILL, AND TEACHES IT.
##
## Two creatures on the same toy pack. The first is taught "wave" from three
## noisy windows and told "no" on two background windows, then taught "tap".
## It must:
##   a. encode deterministically (same window -> same code, twice)
##   b. give distinct codes to distinct shapes
##   c. recognise a fresh "wave", reject background, not confuse "tap"
##   d. hand back a prototype that scores as "wave" (teach-back)
##   e. export "wave" so the SECOND creature recognises it without being
##      taught, and refuse the import on a different pack hash
##
## The toy pack has 32 KCs; the real pack has 498. Same code, same contract.
## N8 step 7: the code is set by the APL scalar (knob 7), the columns are
## opponent (knob 6), the step is a prediction error (knob 5) and the twin is
## stepped in 4 ms slices (knob 1). See tests/test_skill_memory_knobs.gd.

const FlySkillMemoryScript := preload("res://scripts/logic/brain/fly_skill_memory.gd")

const TOY_PACK := "res://tests/golden/ffbrain-toy-pack"
const REAL_PACK := "res://packs/ffbrain-flywire-v2"  # The bundled v2 pack; B4 recalibrates its EPG weights and time constants
const C := 2
const T := 32

var passes: int = 0
var failures: int = 0


func check(ok: bool, label: String) -> void:
	if ok:
		passes += 1
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _window(shape: String, rng: RandomNumberGenerator, noise: float, speed: float = 1.0) -> PackedFloat32Array:
	var v: PackedFloat32Array = PackedFloat32Array()
	v.resize(C * T)
	for t in range(T):
		# speed > 1: the gesture finishes early and the tail is rest.
		var x: float = clampf(float(t) / float(T - 1) * speed, 0.0, 1.0)
		var a: float = 0.0
		var b: float = 0.0
		match shape:
			"wave":
				a = sin(x * TAU)
				b = cos(x * TAU) * 0.5
			"tap":
				a = 1.0 if (t > 10 and t < 14) else 0.0
				b = -1.0 if (t > 20 and t < 24) else 0.0
			"background":
				a = 0.05 * x
				b = -0.02 * x
		v[t] = a + rng.randfn(0.0, noise)
		v[T + t] = b + rng.randfn(0.0, noise)
	return v


func _same(a: PackedInt32Array, b: PackedInt32Array) -> bool:
	if a.size() != b.size():
		return false
	for i in range(a.size()):
		if a[i] != b[i]:
			return false
	return true


func _overlap(a: PackedInt32Array, b: PackedInt32Array) -> float:
	var hit: int = 0
	for x in a:
		if b.has(x):
			hit += 1
	return float(hit) / float(maxi(1, a.size()))


func _initialize() -> void:
	print("--- TEST SKILL MEMORY (mushroom body as a skill engine) ---")
	_test_earlier_pack_names()
	_run_pack(TOY_PACK, 32, "toy")
	if DirAccess.dir_exists_absolute(REAL_PACK):
		_run_pack(REAL_PACK, 498, "real FlyWire")
	else:
		print("SKIP: no real pack at %s" % REAL_PACK)
	print("Passed: %d, Failed: %d" % [passes, failures])
	print("=== ALL PASS ===" if failures == 0 else "=== FAILURES ===")
	quit(0 if failures == 0 else 1)


func _test_earlier_pack_names() -> void:
	var skills = preload("res://scripts/logic/brain/skills.gd")
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(REAL_PACK.path_join("config.json")))
	var facade: RefCounted = skills.new()
	facade._pack_dir = REAL_PACK
	for pair in [
		["sha256:417c098370a7d9e2b1ba1d4ec8f99b299596fb914601f6bd93bde89ae5a98a30", "B1, before heading calibration"],
		["sha256:436be450e86b1c82c88ee830fbb20dfe176078d2974b9816ef28c587ed1a758e", "B4 heading calibration"]]:
		var why: String = skills.pack_refusal(pair[0], String(cfg.hash), "ffbrain-flywire-v2")
		check(String(skills.KNOWN_PACKS.get(pair[0], "")).contains(String(pair[1])) and why == skills.PACK_REFUSAL and not why.contains("ffbrain"),
			"(bg1) saved pack hash names its historical v2 calibration in the log; the screen reads plain: " + why)
		if pair[0] != cfg.hash:
			var record: Dictionary = {"engine": FlySkillMemoryScript.ENGINE, "version": FlySkillMemoryScript.SKILL_RECORD_VERSION, "pack_hash": pair[0]}
			var restored: Dictionary = facade.restore([record], 2)
			check(not bool(restored.ok) and String(restored.reason) == why, "restore reports the named earlier pack, rather than a bare mismatch")


func _run_pack(PACK: String, want_kc: int, label: String) -> void:
	print("[%s] %s" % [label, PACK])
	var rng := RandomNumberGenerator.new()
	rng.seed = 11

	var mb: RefCounted = FlySkillMemoryScript.new()
	check(mb.load_pack(PACK), "the pack loads into the skill memory (%s)" % mb.load_error)
	mb.configure(C, T, 8)
	check(mb.ready(), "and it is ready")
	check(mb.kc_count() == want_kc, "it has %d Kenyon cells (got %d)" % [want_kc, mb.kc_count()])
	print("REPORT: streaming=%s (KC >= %d)" % [mb.streaming, mb.STREAM_MIN_KC])

	# a. determinism
	var w0: PackedFloat32Array = _window("wave", rng, 0.0)
	var c1: PackedInt32Array = mb.encode(w0)
	var c2: PackedInt32Array = mb.encode(w0)
	# knob 7: the APL, not a fixed k, decides how many cells survive.
	check(c1.size() > 0 and c1.size() <= mb.sparsity() * 2,
		"a window yields a sparse code (%d active of %d)" % [c1.size(), mb.kc_count()])
	check(_same(c1, c2), "the same window yields the same code twice")
	var b1: PackedInt32Array = mb.bag_code(mb.encode_stream(w0))
	var b2: PackedInt32Array = mb.bag_code(mb.encode_stream(w0))
	check(not b1.is_empty() and _same(b1, b2), "the streamed bag is deterministic too (%d cells)" % b1.size())
	print("REPORT: bag sizes wave=%d tap=%d background=%d" % [b1.size(), mb.bag_code(mb.encode_stream(_window("tap", rng, 0.0))).size(), mb.bag_code(mb.encode_stream(_window("background", rng, 0.0))).size()])

	# b. distinct shapes, distinct codes
	var ct: PackedInt32Array = mb.encode(_window("tap", rng, 0.0))
	var cb: PackedInt32Array = mb.encode(_window("background", rng, 0.0))
	print("REPORT: wave/tap overlap %.2f, wave/background overlap %.2f" % [_overlap(c1, ct), _overlap(c1, cb)])
	check(_overlap(c1, ct) < 0.75, "wave and tap do not share most of their code")

	# c. teach, then recognise
	var first: Dictionary = mb.teach("wave", _window("wave", rng, 0.1), "yes")
	check(bool(first.get("ok", false)), "teach returns ok")
	check(String(first["score"]["verdict"]) != "recognized", "and scored BEFORE absorbing (first yes was not already recognized)")
	for _i in range(3):
		mb.teach("wave", _window("wave", rng, 0.1), "yes")
	for _i in range(2):
		mb.teach("wave", _window("background", rng, 0.1), "no")
	# knob 5: the step shrinks as the prediction error does.
	var late: Dictionary = mb.teach("wave", _window("wave", rng, 0.1), "yes")
	check(float(late["dan"]) < mb.eta * 0.75,
		"a late YES moves less than an early one (dan=%.3f of eta=%.2f)" % [late["dan"], mb.eta])
	for _i in range(4):
		mb.teach("tap", _window("tap", rng, 0.1), "yes")

	var s_wave: Dictionary = mb.score("wave", _window("wave", rng, 0.1))
	var s_bg: Dictionary = mb.score("wave", _window("background", rng, 0.1))
	var s_tap_as_wave: Dictionary = mb.score("wave", _window("tap", rng, 0.1))
	var s_tap: Dictionary = mb.score("tap", _window("tap", rng, 0.1))
	print("REPORT: wave->wave s=%.2f %s | bg->wave s=%.2f %s | tap->wave s=%.2f %s | tap->tap s=%.2f %s" % [
		s_wave["s"], s_wave["verdict"], s_bg["s"], s_bg["verdict"],
		s_tap_as_wave["s"], s_tap_as_wave["verdict"], s_tap["s"], s_tap["verdict"]])
	check(String(s_wave["verdict"]) == "recognized", "a fresh wave is recognized as wave")
	check(String(s_bg["verdict"]) == "background", "background is rejected")
	check(String(s_tap_as_wave["verdict"]) != "recognized", "a tap is not mistaken for a wave")
	check(String(s_tap["verdict"]) == "recognized", "a fresh tap is recognized as tap")

	# c2. the brain saw time: a faster and a slower wave still land on the cells
	if mb.streaming:
		var s_fast: Dictionary = mb.score("wave", _window("wave", rng, 0.1, 1.4))
		var s_slow: Dictionary = mb.score("wave", _window("wave", rng, 0.1, 0.7))
		print("REPORT: wave x1.4 s=%.2f %s | wave x0.7 s=%.2f %s" % [s_fast["s"], s_fast["verdict"], s_slow["s"], s_slow["verdict"]])
		# the clean knob-1 gate (no counterexamples in the column) is in
		# tests/test_skill_memory_knobs.gd; here the skill also carries two NOs.
		check(String(s_fast["verdict"]) != "background", "a wave 1.4x faster is not background")
		check(String(s_slow["verdict"]) == "recognized", "a wave 0.7x slower is recognized (knob 1)")
		check(float(s_fast["s"]) + float(s_slow["s"]) > float(s_tap_as_wave["s"]) * 2.0 + 0.3, "and both sit well above a tap")

	check(s_wave.has("s_plus") and s_wave.has("s_minus") and s_wave.has("raw"),
		"score() carries the opponent axes (knob 6)")
	check(float(s_bg["s"]) >= 0.0 and float(s_bg["s"]) <= 1.0,
		"the public s stays in [0,1] for fusion callers (bg %.2f)" % s_bg["s"])
	check(int(mb.export_skill("wave")["kc_index_minus"].size()) > 0,
		"the NOs landed in the avoid column")
	var why: Dictionary = mb.explain("wave", _window("wave", rng, 0.1))
	check(float(why["overlap"]) >= 0.5, "explain() shows most active KCs carry the skill (%.2f)" % why["overlap"])

	# d. teach-back
	var proto: PackedFloat32Array = mb.teach_back("wave")
	check(proto.size() == C * T, "teach_back hands back a full window")
	var s_proto: Dictionary = mb.score("wave", proto)
	check(String(s_proto["verdict"]) == "recognized", "and the prototype itself scores as wave (s=%.2f)" % s_proto["s"])
	check(mb.teach_back("nothing").is_empty(), "an untaught skill has nothing to teach back")

	# e. one creature teaches another
	var rec: Dictionary = mb.export_skill("wave")
	check(String(rec.get("version", "")) == FlySkillMemoryScript.SKILL_RECORD_VERSION,
		"export is a versioned record (%s)" % rec.get("version", ""))
	check(int(rec.get("format", 0)) == 3 and rec.has("kc_index_minus"),
		"format 3 carries the avoid column (knob 6)")
	check(rec.has("proto_q") and not rec.has("proto"),
		"and the prototype window travels quantised, not as raw floats")
	var proto_back: PackedFloat32Array = FlySkillMemoryScript.dequantize_proto(rec, C, T)
	var worst: float = 0.0
	for i in range(proto.size()):
		worst = maxf(worst, absf(proto_back[i] - proto[i]))
	check(proto_back.size() == proto.size() and worst <= 0.02,
		"the quantised prototype decodes within a step (worst %.4f)" % worst)
	check(int(rec["kc_index"].size()) < want_kc, "and it is sparse (%d non-zero of %d)" % [rec["kc_index"].size(), want_kc])

	var pupil: RefCounted = FlySkillMemoryScript.new()
	pupil.load_pack(PACK)
	pupil.configure(C, T, 8)
	check(not pupil.has_skill("wave"), "the pupil starts without wave")
	var imp: Dictionary = pupil.import_skill(rec)
	check(bool(imp.get("ok", false)), "the pupil imports wave (%s)" % imp.get("error", ""))
	var s_pupil: Dictionary = pupil.score("wave", _window("wave", rng, 0.1))
	check(String(s_pupil["verdict"]) == "recognized", "and recognises a wave it was never shown (s=%.2f)" % s_pupil["s"])
	var s_pupil_bg: Dictionary = pupil.score("wave", _window("background", rng, 0.1))
	check(String(s_pupil_bg["verdict"]) == "background", "while still rejecting background")

	var wrong: Dictionary = rec.duplicate(true)
	wrong["pack_hash"] = "sha256:not-this-brain"
	check(not bool(pupil.import_skill(wrong).get("ok", false)), "a record from another pack is refused")
	var wrong2: Dictionary = rec.duplicate(true)
	wrong2["seed"] = 9
	check(String(pupil.import_skill(wrong2).get("error", "")) == "contract_mismatch", "and so is another seed")

	# state
	var st: Dictionary = mb.state()
	check(st["skills"].has("wave") and st["skills"].has("tap"), "state() lists both skills")
