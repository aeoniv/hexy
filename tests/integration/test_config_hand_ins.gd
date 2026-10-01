extends SceneTree
## OWN TEST (s2 learning): the config drawer reaches its four readers the way
## the frozen HexyConfig.peek() did. HandIns.wire() never builds a drawer;
## a built drawer hands itself to Pacing, Qwen and Senses (hand_ins.gd
## wire_config); a forgotten one leaves them (null); Wmn.config_peek peeks.

const HandIns = preload("res://scripts/integration/hand_ins.gd")
const ConfigScript = preload("res://scripts/integration/config.gd")
const PacingScript = preload("res://scripts/logic/q6/pacing.gd")
const QwenScript = preload("res://scripts/logic/voice/qwen.gd")
const SensesScript = preload("res://scripts/logic/senses/senses.gd")
const WmnScript = preload("res://scripts/logic/mesh/wmn.gd")

var failed: bool = false


func _initialize() -> void:
	ConfigScript.forget()
	HandIns.wire()
	check(ConfigScript.peek() == null, "wire() builds no drawer")
	check(_readers_hold(null), "with no drawer every reader holds null (its own defaults)")
	check(WmnScript.config_peek.is_valid() and WmnScript.config_peek.call() == null,
		"Wmn.config_peek peeks, and finds nothing")

	var cfg = ConfigScript.instance()
	cfg.autosave = false
	check(_readers_hold(cfg), "a built drawer hands itself to Pacing, Qwen and Senses")
	check(WmnScript.config_peek.call() == cfg, "and Wmn.config_peek finds it")
	HandIns.wire()
	check(_readers_hold(cfg), "a later wire() keeps the drawer that exists")

	cfg.set_value("pacing.civil_fire_s", 0.5)
	var p = PacingScript.new()
	check(is_equal_approx(p.civil_fire_s, 0.5), "a Pacing born under it reads its value")

	ConfigScript.forget()
	check(_readers_hold(null), "a forgotten drawer is taken back from every reader")
	check(WmnScript.config_peek.call() == null, "and Wmn.config_peek finds nothing again")
	cfg.free()

	# A drawer freed WITHOUT forget(): every reader still answers its default.
	var gone = ConfigScript.instance()
	gone.autosave = false
	gone.set_value("qwen.max_tokens", 200)
	gone.set_value("senses.period_ms", 1200)
	gone.set_value("pacing.civil_fire_s", 0.5)
	gone.free()
	check(ConfigScript.peek() == null, "a freed drawer is no drawer to peek()")
	var q = QwenScript.new()
	check(q.max_tokens() == 80 and q.clip("One. Two.") == "One.",
		"Qwen answers its defaults after the drawer is freed")
	q.free()
	var s = SensesScript.new()
	check(int(s.get("period_ms")) == 3500, "a Senses built after it keeps 3500")
	s.free()
	var p2 = PacingScript.new()
	check(is_equal_approx(p2.civil_fire_s, PacingScript.CIVIL_FIRE_THRESHOLD),
		"a Pacing built after it keeps its consts")
	check(WmnScript.config_peek.call() == null, "Wmn.config_peek finds nothing")
	quit(1 if failed else 0)


func _readers_hold(want: Object) -> bool:
	return (load("res://scripts/logic/q6/pacing.gd") as Script).get("_config") == want and QwenScript.config == want \
		and SensesScript.config == want


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
