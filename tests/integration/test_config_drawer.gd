extends SceneTree
## OWN TEST (s5 ring): the shell builds the config drawer. The frozen app had
## an autoload Config (scripts/core/config.gd) reading user://hexy.cfg; here
## the Ring builds HexyConfig (scripts/integration/config.gd) after
## HandIns.wire() and before any tech, so a value in the drawer's file
## (user://hexy.cfg in the app; a test file here, via HexyConfig.save_path) reaches
## its readers (Senses.period_ms, Qwen.max_tokens, Pacing.civil_fire_s)
## through HandIns.wire_config. Closing the ring frees the drawer it built
## and takes it back from every reader; a drawer that already existed is
## used and left alone.

const Ring = preload("res://scripts/integration/ring.gd")
const ConfigScript = preload("res://scripts/integration/config.gd")
const SensesScript = preload("res://scripts/logic/senses/senses.gd")
const QwenScript = preload("res://scripts/logic/voice/qwen.gd")
const PacingScript = preload("res://scripts/logic/q6/pacing.gd")
## The test's own drawer file, handed in through HexyConfig.save_path: the
## person's user://hexy.cfg is never read, written or deleted here.
const CFG: String = "user://test_config_drawer.cfg"
const RECEIPTS: String = "user://test_config_drawer_receipts.json"

var failed: bool = false


func _initialize() -> void:
	ConfigScript.forget()
	ConfigScript.save_path = CFG
	var real_cfg_before: bool = FileAccess.file_exists(ConfigScript.SAVE_PATH)
	var real_bytes_before: PackedByteArray = FileAccess.get_file_as_bytes(ConfigScript.SAVE_PATH) if real_cfg_before else PackedByteArray()

	var cf := ConfigFile.new()
	cf.set_value("senses", "senses.period_ms", 1200)
	cf.set_value("qwen", "qwen.max_tokens", 200)
	cf.set_value("pacing", "pacing.civil_fire_s", 0.5)
	check(cf.save(CFG) == OK, "a drawer file with three tunables is written (the test's own path)")

	var ring = Ring.new(RECEIPTS)
	check(ring.config != null and ring.config == ConfigScript.peek(), "the Ring built the drawer")
	check(int(ring.senses.period_ms) == 1200, "senses.period_ms 1200 from the file reaches the ring's Senses")
	check(QwenScript.config == ring.config, "the drawer is handed to Qwen")
	var q = QwenScript.new()
	check(q.max_tokens() == 200, "qwen.max_tokens 200 from the file reaches a Qwen")
	q.free()
	check(is_equal_approx(PacingScript.new().civil_fire_s, 0.5), "pacing.civil_fire_s 0.5 from the file reaches a Pacing")
	var drawer: Object = ring.config
	ring.close()
	check(not is_instance_valid(drawer), "close() frees the drawer the ring built")
	check(ConfigScript.peek() == null and SensesScript.config == null and QwenScript.config == null,
		"and every reader is back to none")
	var s = SensesScript.new()
	check(int(s.period_ms) == 3500, "a Senses built after it keeps 3500")
	s.free()

	# A drawer someone else built is used and left alone.
	var mine = ConfigScript.instance()
	mine.autosave = false
	var ring2 = Ring.new(RECEIPTS)
	check(ring2.config == mine, "an existing drawer is used")
	ring2.close()
	check(is_instance_valid(mine) and ConfigScript.peek() == mine, "and left alive by close()")
	ConfigScript.forget()
	mine.free()

	DirAccess.remove_absolute(ProjectSettings.globalize_path(CFG))
	ConfigScript.save_path = ConfigScript.SAVE_PATH
	var real_after: bool = FileAccess.file_exists(ConfigScript.SAVE_PATH)
	check(real_after == real_cfg_before and (not real_after
		or FileAccess.get_file_as_bytes(ConfigScript.SAVE_PATH) == real_bytes_before),
		"the person's user://hexy.cfg is untouched")
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
