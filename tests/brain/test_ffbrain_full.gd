extends SceneTree
## (batch1 fix 2) A SceneTree, so the file run alone ends with quit(code): exit
## 1 when any check failed, the same answer the runner reads from its FAIL lines
## (a MainLoop that returns true from _process always exits 0).

const FlyMushroomBodyScript := preload("res://scripts/logic/brain/fly_mushroom_body.gd")
const FlyGiantFiberScript := preload("res://scripts/logic/brain/fly_giant_fiber.gd")
const FlyCentralComplexScript := preload("res://scripts/logic/brain/fly_central_complex.gd")
const CharacterScript := preload("res://scripts/logic/brain/character.gd")
const FlyConnectomeScript := preload("res://scripts/logic/brain/fly_connectome.gd")
## (B1, fix-pack) The rebuilt pack inside the app. The sketch circuits above
## load no pack; _test_character_on_real_pack runs the same Character on it.
const REAL_PACK := "res://packs/ffbrain-flywire-v2"
const LINE_WORDS: Array[String] = ["reward", "seeking", "arousal", "calm", "heading", "company"]

var passes := 0
var failures := 0


func check(condition: bool, msg: String) -> void:
	if condition:
		passes += 1
		print("  PASS: %s" % msg)
	else:
		failures += 1
		printerr("  FAIL: %s" % msg)


func _initialize() -> void:
	print("HEXY_TEST: Running Full Drosophila Connectome Test Suite...")
	_test_mushroom_body()
	_test_giant_fiber()
	_test_central_complex_goal_vector()
	_test_character_integration()
	_test_character_on_real_pack()

	print("\n=== CONNECTOME TEST RESULTS ===")
	print("Passed: %d, Failed: %d" % [passes, failures])
	if failures == 0:
		print("=== ALL PASS === (Full Fly Brain Verified)")
	else:
		print("=== FAILURES === (%d failed checks: exit 1)" % failures)
	quit(0 if failures == 0 else 1)


func _test_mushroom_body() -> void:
	print("\n• Testing FlyMushroomBody (Kenyon Cells & Associative Hebbian Learning)...")
	var mb: RefCounted = FlyMushroomBodyScript.new()
	
	# Test 1: 16-input sensory context encoding into 256 KCs
	var sensory_a := [0.1, 0.8, 0.2, 0.9, 0.0, 0.5, 0.3, 0.4, 0.7, 0.6, 0.2, 0.1, 0.9, 0.8, 0.5, 0.3]
	var kcs_a: PackedInt32Array = mb.encode_context(sensory_a)
	check(kcs_a.size() == 16, "Mushroom body produces exact top-16 sparse Kenyon cell activations")
	
	# Context hash check
	var hash_a: PackedInt32Array = mb.context_hash.duplicate()
	check(hash_a.size() == 8, "Context hash has 8 x 32-bit words (256-bit hash)")
	
	# Test 2: Similar sensory state yields low Hamming distance (LSH property)
	var sensory_similar := [0.12, 0.78, 0.22, 0.88, 0.0, 0.52, 0.31, 0.41, 0.69, 0.61, 0.21, 0.11, 0.89, 0.81, 0.51, 0.29]
	var _kcs_sim: PackedInt32Array = mb.encode_context(sensory_similar)
	var hash_sim: PackedInt32Array = mb.context_hash.duplicate()
	var dist_similar: int = FlyMushroomBodyScript.hamming_distance(hash_a, hash_sim)
	check(dist_similar <= 12, "Similar sensory context has small Hamming distance (%d <= 12)" % dist_similar)
	
	# Test 3: Very different sensory state yields large Hamming distance
	var sensory_diff := [0.9, 0.0, 0.8, 0.1, 0.9, 0.1, 0.8, 0.9, 0.0, 0.1, 0.9, 0.9, 0.0, 0.1, 0.1, 0.9]
	var _kcs_diff: PackedInt32Array = mb.encode_context(sensory_diff)
	var hash_diff: PackedInt32Array = mb.context_hash.duplicate()
	var dist_diff: int = FlyMushroomBodyScript.hamming_distance(hash_a, hash_diff)
	check(dist_diff >= 18, "Divergent sensory context has large Hamming distance (%d >= 18)" % dist_diff)
	
	# Test 4: Associative Hebbian Learning
	# Reinforce sensory_a with positive Dopamine reward on Focus (channel 4)
	mb.encode_context(sensory_a)
	var init_bias: Array[float] = mb.predict_habit_bias()
	check(absf(init_bias[4]) < 0.001, "Initial habit bias is 0.0 before training")
	
	for epoch in range(10):
		mb.learn([0.0, 0.0, 0.0, 0.0, 0.8, 0.0])  # +0.8 reward on Focus
	
	var learned_bias: Array[float] = mb.predict_habit_bias()
	check(learned_bias[4] > 0.15, "Associative Hebbian plasticity learned positive Focus habit (got %.3f > 0.15)" % learned_bias[4])
	
	# Present different context - habit bias should not bleed heavily
	mb.encode_context(sensory_diff)
	var diff_bias: Array[float] = mb.predict_habit_bias()
	check(diff_bias[4] < learned_bias[4] * 0.6, "Habit bias is context-selective (got %.3f < %.3f)" % [diff_bias[4], learned_bias[4] * 0.6])


func _test_giant_fiber() -> void:
	print("\n• Testing FlyGiantFiber (Escape & Shock Reflex)...")
	var gf: RefCounted = FlyGiantFiberScript.new()
	
	# Test 1: Normal steady gravity produces no startle
	var intensity: float = gf.step(0.016, Vector3(0.0, -9.8, 0.0))
	check(not gf.is_startled and intensity == 0.0, "Normal 1g gravity produces no startle")
	
	# Test 2: Freefall (0g) triggers immediate startle
	intensity = gf.step(0.016, Vector3(0.0, -0.5, 0.0))
	check(gf.is_startled and intensity == 1.0, "0g freefall triggers maximum startle (intensity = 1.0)")
	check(gf.get_curl_factor() == 1.0, "Startle curl factor is 1.0 for shock absorption")
	
	# Test 3: Exponential recovery
	for step in range(60): # 1 second at 60 FPS
		gf.step(0.016, Vector3(0.0, -9.8, 0.0))
	check(gf.startle_intensity < 0.6, "Startle decays back toward baseline during recovery (got %.3f)" % gf.startle_intensity)


func _test_central_complex_goal_vector() -> void:
	print("\n• Testing FlyCentralComplex Fan-Shaped Body (FB) 2D Goal Vector...")
	var cx: RefCounted = FlyCentralComplexScript.new()
	
	# Set current heading to 0.0 rad
	cx.current_heading = 0.0
	
	# Set target to Heaven (trigram 7: angle 7 * TAU / 8 = 7 * PI / 4 = -PI / 4)
	cx.set_target_trigram(7)
	var err: float = cx.steering_error()
	check(absf(err - (-PI * 0.25)) < 0.01, "Steering error calculates signed shortest angle (got %.3f)" % err)
	
	# Alignment with target
	cx.set_target_hexagram(1) # Hexagram 1 -> angle 0.0 rad
	var align: float = cx.target_alignment()
	check(align > 0.999, "Target alignment is 1.0 when heading matches target")
	
	var vec: Vector2 = cx.compute_steering_vector()
	check(vec.x > 0.99 and absf(vec.y) < 0.01, "Steering vector points full forward with zero turn")


func _test_character_integration() -> void:
	print("\n• Testing Character Integration with Connectome Subsystems...")
	var ch: RefCounted = CharacterScript.new()
	check(ch.mushroom_body != null, "Character instantiates FlyMushroomBody")
	check(ch.giant_fiber != null, "Character instantiates FlyGiantFiber")
	
	# Test Giant Fiber startle excitation
	var init_oa: Variant = ch.get_fullness(ch.LINE_BREATH)
	ch.giant_fiber._trigger_startle(1.0, "test_shock")
	var post_oa: Variant = ch.get_fullness(ch.LINE_BREATH)
	check(post_oa == init_oa, "startle signal cannot write a line outside its cells")
	
	# Test to_q6_bias habit blending
	var bias_clean: PackedFloat64Array = ch.to_q6_bias(false)
	var bias_habit: PackedFloat64Array = ch.to_q6_bias(true)
	check(bias_clean.size() == 6 and bias_habit.size() == 6, "to_q6_bias returns 6-element bias vector")


## (B1, fix-pack) THE SAME CHARACTER ON THE REBUILT PACK. The checks above run
## the sketch circuits and load no pack; here the pack inside the app is put on
## the path and the Character the app builds must come up on it, read every
## line's cells from its manifest, keep the sketch's integration promises and
## step the real network.
func _test_character_on_real_pack() -> void:
	print("\n• Testing Character on the rebuilt pack (%s)..." % REAL_PACK)
	var cfg: Variant = JSON.parse_string(FileAccess.get_file_as_string(REAL_PACK.path_join("config.json")))
	check(cfg is Dictionary, "the rebuilt pack is inside the app")
	if not (cfg is Dictionary):
		return
	FlyConnectomeScript.override_pack_dir = REAL_PACK
	check(FlyConnectomeScript.why_unavailable() == "", "the rebuilt pack resolves")
	var ch: RefCounted = CharacterScript.new()
	var fb: RefCounted = ch.fly_brain
	check(ch.ffbrain_tier() == "real" and fb.get_script() == FlyConnectomeScript,
		"Character comes up on the real tier (%s)" % ch.ffbrain_why())
	if ch.ffbrain_tier() != "real":
		FlyConnectomeScript.override_pack_dir = ""
		return
	check(int(fb.n) == int((cfg as Dictionary).get("n", -1)) and int(fb.n) == 2300,
		"its network is the pack's %d cells" % int(fb.n))
	var lines: Array = (cfg as Dictionary).get("lines", [])
	var counted: Array[String] = []
	var ok: bool = lines.size() == 6
	for i in range(mini(6, lines.size())):
		var w: String = LINE_WORDS[i]
		var got: int = (fb.roles.get("readout_line_" + w, PackedInt32Array()) as PackedInt32Array).size()
		var inj: int = (fb.roles.get("sensory_line_" + w, PackedInt32Array()) as PackedInt32Array).size()
		ok = ok and got > 0 and got == int((lines[i] as Dictionary).get("count", -1)) and inj == got
		counted.append("%s %d" % [w, got])
	check(ok, "the app's tier reads the six lines' cells from the pack's manifest (%s)" % ", ".join(counted))
	check(ch.mushroom_body != null and ch.giant_fiber != null, "Character still has its mushroom body and giant fiber")
	check(ch.to_q6_bias(false).size() == 6 and ch.to_q6_bias(true).size() == 6, "to_q6_bias still returns 6 values")
	# The startle on this tier is the pack's giant fibre read-out, not the
	# sketch's: a looming ramp is fed through the senses, as the escape probe does.
	var fired: Array = []
	fb.startled.connect(func(i: float, why: String) -> void: fired.append([i, why]))
	var init_oa: Variant = ch.get_fullness(ch.LINE_BREATH)
	for i in range(40):
		ch.feed_senses({"looming": minf(1.0, 0.05 * float(i + 1))}, 0.016)
	check(not fired.is_empty(), "looming still startles the pack giant fibre")
	check(ch.get_fullness(ch.LINE_BREATH) == fb.line_readout.levels[2], "arousal is the readout of its cells after looming")
	var before: int = int(ch.brain_steps())
	for i in range(30):
		ch.feed_senses({"gyro_yaw_rate": 0.3}, 0.016)
	var st: Dictionary = ch.get_fly_state()
	check(int(ch.brain_steps()) - before == 30 and String(st.get("tier", "")) == "real",
		"30 frames step the real network 30 times (tier %s)" % str(st.get("tier")))
	check(st.get("heading_rad") == null, "gyro without a compass leaves the app's absolute heading absent")
	var finite: bool = is_finite(float(fb.state().get("heading_rad", NAN)))
	var levels: Array[String] = []
	for w in LINE_WORDS:
		var lv: float = fb._mean_of(fb.roles.get("readout_line_" + w, PackedInt32Array()))
		finite = finite and is_finite(lv) and lv >= 0.0
		levels.append("%s %.3f" % [w, lv])
	check(finite, "its internal ring angle and the six line read-outs are finite numbers (%s)" % ", ".join(levels))
	check(fb._mean_of(fb.roles.get("readout_line_heading", PackedInt32Array())) > 0.0,
		"the heading ring is alive on the real pack: its line reads above zero")
	FlyConnectomeScript.override_pack_dir = ""
