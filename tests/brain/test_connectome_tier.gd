extends SceneTree

## N7 -- THE DOOR IS ONE DOOR.
##
## The whole promise of tier two is that nothing above Character can tell which
## tier ran. This test holds that promise to three things:
##
##   a. NO PACK, NO TIER. why_unavailable() names what is missing, Character
##      builds the sketch, and the boot line says so.
##   b. A PACK, THE TIER. Point override_pack_dir at the toy pack and the same
##      Character comes up real.
##   c. THE SURFACES MATCH. Every method FlyBrain's script declares exists on
##      FlyConnectome's script with the SAME NUMBER OF ARGUMENTS, and every key
##      state() returns on one is returned by the other. Reflection, not a
##      hand-kept list, because a hand-kept list is the thing that rots.

const FlyBrainScript := preload("res://scripts/logic/brain/fly_brain.gd")
const FlyConnectomeScript := preload("res://scripts/logic/brain/fly_connectome.gd")
const CharacterScript := preload("res://scripts/logic/brain/character.gd")

const PACK := "res://tests/golden/ffbrain-toy-pack"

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
	print("\n--- TEST CONNECTOME TIER (one door, two tiers) ---")
	_test_no_pack()
	_test_with_pack()
	_test_corrupt_pack()
	_test_surfaces_match()
	_test_state_keys_match()
	_test_skill_reward_table()
	_test_bundled_precedence()
	FlyConnectomeScript.override_pack_dir = ""
	print("\nPassed: %d, Failed: %d" % [passes, failures])
	print("=== %s ===" % ("ALL PASS" if failures == 0 else "FAILURES"))
	quit(0 if failures == 0 else 1)


func _test_skill_reward_table() -> void:
	print("\n[e] skill reward names on both tiers")
	check(FlyBrainScript.REWARDS.has("skill_recognized")
		and absf(float(FlyBrainScript.REWARDS.get("skill_recognized", 0.0)) - 0.5) < 1e-6,
		"FlyBrain.REWARDS.skill_recognized is 0.5")
	check(FlyBrainScript.REWARDS.has("skill_taught")
		and absf(float(FlyBrainScript.REWARDS.get("skill_taught", 0.0)) - 0.3) < 1e-6,
		"FlyBrain.REWARDS.skill_taught is 0.3")
	check(FlyConnectomeScript.REWARDS.has("skill_recognized")
		and FlyConnectomeScript.REWARDS.has("skill_taught"),
		"the connectome tier has both skill reward names")
	var brain: RefCounted = FlyBrainScript.new()
	brain.feed({"accel": Vector3(0.1, 0.2, 9.7), "gyro": Vector3(0.02, 0.0, 0.01),
		"lux": 120.0, "solar_hour": 10.0, "touch": 0.4}, 0.1)
	check(absf(float(brain.reward_event("skill_recognized")) - 0.5) < 1e-6,
		"reward_event('skill_recognized') applies 0.5")
	check(absf(float(brain.reward_event("skill_taught")) - 0.3) < 1e-6,
		"reward_event('skill_taught') applies 0.3")
	check(float(brain.reward_event("skill_invented")) == 0.0,
		"an unknown reward name pays nothing")
	FlyConnectomeScript.override_pack_dir = "res://tests/no-pack"
	var ch: RefCounted = CharacterScript.new()
	check(absf(float(ch.reward_event("skill_recognized")) - 0.5) < 1e-6,
		"Character.reward_event forwards the skill reward")
	FlyConnectomeScript.override_pack_dir = ""


func _test_bundled_precedence() -> void:
	var scratch = preload("res://tests/support/scratch.gd")
	var root: String = scratch.make("pack-precedence")
	check(root != "", "pack precedence has an isolated scratch directory")
	if root == "": return
	var prior_bundle: String = FlyConnectomeScript.bundled_install_root
	var prior_external: String = FlyConnectomeScript.external_models_dir
	FlyConnectomeScript.override_pack_dir = ""
	FlyConnectomeScript.bundled_install_root = root.path_join("bundled")
	FlyConnectomeScript.external_models_dir = root.path_join("external")
	var installed: Dictionary = FlyConnectomeScript.install_bundled_pack("res://packs/ffbrain-flywire-v2")
	check(bool(installed.ok), "the current real pack installs for the precedence check")
	var external: String = FlyConnectomeScript.external_models_dir.path_join(FlyConnectomeScript.PACK_DIR_NAME)
	DirAccess.make_dir_recursive_absolute(external)
	for name in ["weights.csr", "config.json", "manifest.json"]:
		var out := FileAccess.open(external.path_join(name), FileAccess.WRITE)
		out.store_buffer(FileAccess.get_file_as_bytes(PACK.path_join(name)))
		out.close()
	check(FileAccess.get_sha256(external.path_join("weights.csr")) != FileAccess.get_sha256(String(installed.dir).path_join("weights.csr")), "the external copy really has a different hash")
	check(FlyConnectomeScript.resolve_pack_dir() == String(installed.dir), "a differently hashed external pack cannot shadow the installed bundle")
	var live: RefCounted = FlyConnectomeScript.new()
	check(live.is_loaded() and live.n == 2300 and live.pack_dir == String(installed.dir), "the resolved brain actually loads the bundled 2300 cells")
	FlyConnectomeScript.override_pack_dir = external
	check(FlyConnectomeScript.resolve_pack_dir() == external, "an explicit test/development override still wins")
	FlyConnectomeScript.override_pack_dir = ""
	FlyConnectomeScript.bundled_install_root = prior_bundle
	FlyConnectomeScript.external_models_dir = prior_external
	check(scratch.remove(root), "pack precedence scratch is removed")


func _test_no_pack() -> void:
	print("\n[a] no pack on this machine")
	FlyConnectomeScript.override_pack_dir = "res://tests/golden/there-is-no-pack-here"
	var why: String = FlyConnectomeScript.why_unavailable()
	# A developer with a real pack pushed to user://models would legitimately
	# come up real; say so rather than fail, because that is not a bug.
	if why == "":
		print("SKIP: a real %s pack is installed on this machine, so the empty case cannot run"
			% FlyConnectomeScript.PACK_DIR_NAME)
		return
	check(why.begins_with("weights:"), "why_unavailable() names the missing weights (%s)" % why)
	var ch: RefCounted = CharacterScript.new()
	check(ch.ffbrain_tier() == "sketch", "Character falls back to the sketch tier")
	check(ch.ffbrain_why() == why, "and reports the same reason (%s)" % ch.ffbrain_why())
	check(ch.fly_brain.get_script() == FlyBrainScript, "and the brain really is a FlyBrain")
	var line: String = "ffbrain=%s" % ("real" if ch.ffbrain_why() == "" else "sketch(%s)" % ch.ffbrain_why())
	check(line.begins_with("ffbrain=sketch(weights:"), "the boot line reads `%s`" % line)
	# The sketch tier is still a whole brain.
	ch.feed_senses({"gyro_yaw_rate": 0.2}, 0.016)
	check(ch.get_fly_state().has("heading_rad"), "and it still answers get_fly_state()")


func _test_with_pack() -> void:
	print("\n[b] the toy pack is on the path")
	FlyConnectomeScript.override_pack_dir = PACK
	check(FlyConnectomeScript.why_unavailable() == "", "why_unavailable() is empty")
	var ch: RefCounted = CharacterScript.new()
	check(ch.ffbrain_tier() == "real", "Character comes up on the real tier")
	check(ch.ffbrain_why() == "", "with nothing to explain")
	check(ch.fly_brain.get_script() == FlyConnectomeScript, "and the brain is a FlyConnectome")
	check(ch.central_complex != null, "character.central_complex still resolves")
	check(ch.optic_lobe != null, "character.optic_lobe still resolves")
	check(ch.mushroom_body != null, "character.mushroom_body still resolves")
	ch.feed_senses({"gyro_yaw_rate": 0.2}, 0.016)
	var st: Dictionary = ch.get_fly_state()
	check(String(st.get("tier", "")) == "real", "get_fly_state() carries tier=real")
	check(not st.has("dopamine") and ch.readout().figure() == null, "toy pack lacks line populations: no fabricated six-line readout")
	check(absf(float(ch.reward_event("cast_confirmed")) - 1.0) < 1e-6,
		"reward_event() still returns the table's valence")
	check(ch.fly_stage != null and typeof(ch.stage()) == TYPE_STRING,
		"and FlyStage is still the one that names the stage")


func _test_corrupt_pack() -> void:
	print("
[b2] a pack on disk that does not load")
	var dir: String = "user://test_corrupt_ffbrain_pack"
	DirAccess.make_dir_recursive_absolute(dir)
	for fname in ["config.json", "manifest.json", "weights.csr"]:
		var src := FileAccess.open(PACK.path_join(fname), FileAccess.READ)
		var bytes: PackedByteArray = src.get_buffer(src.get_length())
		src.close()
		if fname == "weights.csr":
			bytes = bytes.slice(0, mini(bytes.size(), 12))  # truncated
		var dst := FileAccess.open(dir.path_join(fname), FileAccess.WRITE)
		dst.store_buffer(bytes)
		dst.close()
	FlyConnectomeScript.override_pack_dir = dir
	check(FlyConnectomeScript.why_unavailable() == "", "the file is there, so why_unavailable() is empty")
	var ch: RefCounted = CharacterScript.new()
	check(ch.ffbrain_tier() == "sketch", "but Character falls back to sketch")
	check(ch.ffbrain_why().begins_with("load-failed:") and ch.ffbrain_why().length() > 12,
		"and says why (%s)" % ch.ffbrain_why())
	check(ch.fly_brain.get_script() == FlyBrainScript, "and the brain really is a FlyBrain")
	check(ch.fly_brain.startled.is_connected(ch._on_giant_fiber_startled), "startled is wired to the survivor")
	for fname in ["config.json", "manifest.json", "weights.csr"]:
		DirAccess.remove_absolute(dir.path_join(fname))
	DirAccess.remove_absolute(dir)


func _test_surfaces_match() -> void:
	print("\n[c] every FlyBrain method, on FlyConnectome, with the same arity")
	var want: Dictionary = _declared(FlyBrainScript)
	var have: Dictionary = _declared(FlyConnectomeScript)
	var missing: Array[String] = []
	var wrong: Array[String] = []
	for name in want:
		if not have.has(name):
			missing.append(name)
		elif int(have[name]) != int(want[name]):
			wrong.append("%s(%d vs %d)" % [name, int(have[name]), int(want[name])])
	check(want.size() >= 10, "FlyBrain declares %d methods to mirror" % want.size())
	check(missing.is_empty(), "none are missing%s" % ("" if missing.is_empty() else ": " + ", ".join(missing)))
	check(wrong.is_empty(), "and every arity matches%s" % ("" if wrong.is_empty() else ": " + ", ".join(wrong)))

	# get_script_signal_list() is not static, so the comparison runs over two
	# live instances. The toy pack is on the path here, so both build.
	FlyConnectomeScript.override_pack_dir = PACK
	var sketch_inst: RefCounted = FlyBrainScript.new()
	var real_inst: RefCounted = FlyConnectomeScript.new()
	var sigs: Array[String] = []
	for sg in sketch_inst.get_script().get_script_signal_list():
		sigs.append(String(sg["name"]))
	var miss_sig: Array[String] = []
	for sg in sigs:
		if not real_inst.has_signal(sg):
			miss_sig.append(sg)
	check(not sigs.is_empty() and miss_sig.is_empty(),
		"and every signal too (%s)" % ", ".join(sigs))


## name -> argument count, for the methods a SCRIPT declares. Inherited Object
## methods are not part of the promise and are not compared.
static func _declared(script: Script) -> Dictionary:
	var out: Dictionary = {}
	for m in script.get_script_method_list():
		var name: String = String(m["name"])
		if name.begins_with("@"):
			continue
		out[name] = (m["args"] as Array).size()
	return out


func _test_state_keys_match() -> void:
	print("\n[d] state() says the same things")
	FlyConnectomeScript.override_pack_dir = PACK
	var sketch: RefCounted = FlyBrainScript.new()
	var real: RefCounted = FlyConnectomeScript.new()
	sketch.feed({"gyro_yaw_rate": 0.1}, 0.016)
	real.feed({"gyro_yaw_rate": 0.1}, 0.016)
	var a: Dictionary = sketch.state()
	var b: Dictionary = real.state()
	var missing: Array[String] = []
	var typed: Array[String] = []
	for key in a:
		if not b.has(key):
			missing.append(String(key))
		elif typeof(b[key]) != typeof(a[key]):
			typed.append("%s(%d vs %d)" % [key, typeof(b[key]), typeof(a[key])])
	check(missing.is_empty(), "every sketch key is on the real tier%s"
		% ("" if missing.is_empty() else ": " + ", ".join(missing)))
	check(typed.is_empty(), "and each is the same type%s"
		% ("" if typed.is_empty() else ": " + ", ".join(typed)))
	var extra: Array[String] = []
	for key in b:
		if not a.has(key):
			extra.append(String(key))
	check(extra.size() == 1 and extra[0] == "tier",
		"and the only new key is `tier` (%s)" % ", ".join(extra))
	check((b["habit_bias"] as Array).size() == 6, "habit_bias is still six numbers")
	check(typeof(b["kc_active"]) == TYPE_ARRAY, "kc_active is still an Array")
