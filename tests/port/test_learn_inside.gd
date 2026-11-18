extends SceneTree
## (port batch 6) 04 LEARN: WHAT HEXY KNOWS, the original inside dashboard wired into the port.
## Pins:
##   1. Learn coming to the front opens the dashboard (inside_shown), another face closes it
##      (inside_closed); [ back ] closes it and it stays closed until Learn comes back;
##   2. every row is fed from the port's state handed in (needs from the tick, the voice
##      model from tick.chat.model, peers from presence.visitors, the cast from the Reflect
##      oracle) and a value with no source is left out, so the panel draws it as missing;
##   3. inside_section proof lines: each section's source and real vs empty counts;
##   4. a consent tap is remembered in consents.json (and vision reaches WorldSense);
##   5. the wiring, by grep: (gd6) hexy_view no longer mounts learn_inside.gd (owner).
const LearnInside = preload("res://scripts/integration/learn_inside.gd")
const Inside = preload("res://scripts/integration/inside_dashboard.gd")
const Consents = preload("res://scripts/logic/senses/consents.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")

const CONSENTS := "user://learn_inside_test_consents.json"

var failed: bool = false
var _checks: int = 0


class FakeModel extends RefCounted:
	var state: int = 1
	var tick: Dictionary = {
		"needs": [0.75, 0.5, null, 0.25, 1.0, 0.1],
		"mic_open": false,
		"chat": {"model": {"state": "loaded", "tier": "floor"}},
	}


class FakePresence extends RefCounted:
	var visitors: Dictionary = {"0123456789abcdef": {"name": "hexy-a1b2"}}


class FakeWorld extends RefCounted:
	var on: bool = false
	func consented() -> bool:
		return on
	func set_consent(v: bool) -> void:
		on = v
	func available() -> bool:
		return true
	func lens_open() -> bool:
		return false
	func find_armed() -> bool:
		return false
	func find_target() -> String:
		return ""


class FakeShell extends RefCounted:
	var presence = FakePresence.new()
	var world = FakeWorld.new()
	var chirp_sync = null
	var ear = null


func check(ok: bool, label: String) -> void:
	_checks += 1
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	_run.call_deferred()


func _proof(prefix: String) -> String:
	for i in range(ProofScript.tail.size() - 1, -1, -1):
		var l: String = ProofScript.tail[i]
		if l.begins_with(ProofScript.PREFIX + prefix):
			return l
	return ""


func _run() -> void:
	Consents.store = load("res://scripts/logic/journal/safe_write.gd")  # the shell hands the store in (hand_ins.gd); so does this test
	Consents.use_path(CONSENTS)
	Consents.clear()
	var model := FakeModel.new()
	var shell := FakeShell.new()
	var g: Node = LearnInside.new()
	g.model_of = func() -> Object: return model
	g.shell_of = func() -> Object: return shell
	root.add_child(g)
	await process_frame

	# 1. Learn in front opens it
	check(g.inside != null and not g.inside.is_open(), "the dashboard is built, down while another face is in front")
	model.state = 4
	g._process(0.0)
	check(g.inside.is_open(), "Learn in front opens the dashboard")
	check(_proof("inside_shown").contains("face=learn rows=%d" % Inside.row_keys().size()), "inside_shown says so: " + _proof("inside_shown"))

	# 2. the rows, from the port's state
	var rows: Dictionary = g.inside.get("_rows")
	check(rows["need.body"].text == "0.75" and rows["need.focus"].text == "1.00", "the needs are the tick's six levels by the six names")
	check(rows["need.breath"].text == "unknown", "...and a need with no level says unknown (missing, not faked)")
	check(rows["fact.model"].text == "qwen3-0.6b-mnn · loaded yes", "the model row is the loaded voice's pack: " + rows["fact.model"].text)
	check(rows["fact.peers"].text == "1 · hexy-a1b2", "the peers row is presence.visitors by name")
	check(rows["fact.cast"].text == "none yet", "no Reflect oracle: no cast, drawn as the original draws none")
	check(rows["fact.clock"].text == "+0 ms · synced no", "no chirp clock: +0 ms, not synced")
	check(rows["sense.vision"].text == "plugin yes · lens closed · no consent", "the vision row is the shell's WorldSense")
	check(rows["sense.place"].text == "plugin no · no fix", "no ring: no place reader, no fix")
	model.tick["chat"] = {"model": {"state": "absent", "tier": null}}
	g.refresh_inside()
	check(rows["fact.model"].text == "unknown · loaded no", "no voice picked: the model is unknown and not loaded")
	model.tick.erase("chat")
	g.refresh_inside()
	check(rows["fact.model"].text == "unknown", "no voice state at all: the model row is missing")

	# 3. proof lines per section
	var needs_line := _proof("inside_section name=needs")
	check(needs_line.contains("source=ring.tick.needs real=5 empty=1"), "inside_section needs: " + needs_line)
	var facts_line := _proof("inside_section name=facts")
	check(facts_line.contains("real=") and facts_line.contains("empty="), "inside_section facts: " + facts_line)
	var counts: Array = LearnInside.section_counts(g.inside_snapshot())
	check(counts.size() == 5, "five sections are counted (needs, senses, consents, facts, addons)")

	# 4. consents
	g.inside.get("_switches")["consent.vision"].emit_signal("pressed")
	check(shell.world.on and Consents.resolve(Consents.VISION, false), "a vision tap reaches WorldSense and is remembered")
	g.inside.get("_switches")["consent.agent"].emit_signal("pressed")
	check(not Consents.resolve(Consents.AGENT, true), "an agent tap is remembered (the agent defaults ON, main.gd L560: a tap turns it off)")

	# 1b. back, and another face
	g.inside.find_child("Back", true, false).emit_signal("pressed")
	check(not g.inside.is_open() and _proof("inside_closed") != "", "[ back ] closes it (inside_closed)")
	g._process(0.0)
	check(not g.inside.is_open(), "...and it stays closed while Learn stays in front")
	model.state = 3
	g._process(0.0)
	model.state = 4
	g._process(0.0)
	check(g.inside.is_open(), "Learn coming back opens it again")
	model.state = 7
	g._process(0.0)
	check(not g.inside.is_open(), "another face takes it down")

	# 5. the wiring
	var view := FileAccess.get_file_as_string("res://scripts/integration/hexy_view.gd")
	# (gd6, owner: "remove the rectangle inside dashboard; six skill slots only") no longer mounted
	check(not view.contains("_attach_learn_inside()") and view.contains("_attach_learn_pipes()"),
		"hexy_view no longer mounts the Learn inside dashboard (six skill slots instead)")
	g.queue_free()
	Consents.clear()
	Consents.use_path("")
	Consents.store = null
	print("checks: %d" % _checks)
	print("=== ALL PASS ===" if not failed else "=== FAILED ===")
	quit(1 if failed else 0)
