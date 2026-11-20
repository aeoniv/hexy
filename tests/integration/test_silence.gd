extends SceneTree
## (cl2, owner via coordinator: silence over refusal) No chat line says a reading is absent
## or refused, and no machine text ("Figure N becomes figure M. k lines change.") reaches the
## chat; a chip that cannot act is hidden. A headless run of 200 ticks with no sensors and no
## peer produces zero chat lines.
const Model = preload("res://scripts/integration/screen_model.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
var failed: bool = false


func _initialize() -> void:
	var m = Model.new()
	m.set_meta("connect_birth_asked", true)  # (gd6) the birth question is asked once at open: its own tests (test_connect_compat); this one is about readings
	var lines: Dictionary = {}
	for i in range(200):
		var t: int = 1000 * (i + 1)
		m.update(Fakes.nothing(), t)
		for b in m.chat_view(t)["bubbles"]:
			lines[String(b.get("text", ""))] = true
		var cl: String = String(m.chat_line(t)["text"])
		if cl != "":
			lines[cl] = true
	check(lines.is_empty(), "200 ticks, no sensors, no peer: zero chat lines (%s)" % str(lines.keys().slice(0, 4)))
	for t: String in ["sight: absent", "Figure 0 becomes figure 8.\n1 lines change.", "Figure 3 to 9: 2 lines differ", "teach: not now",
			"the six lines cannot be sensed", "no line cells are loaded", "No earlier figure", "history goes when a Hexy links", "Figure 12 becomes figure 40.", "None."]:
		check(Model.silent(t), "silent: %s" % t.replace("\n", " "))
	m.say("Figure 0 becomes figure 8.\n1 lines change.", 300000)
	check(m.chat_view(300000)["bubbles"].is_empty(), "a machine line said is kept out of the chat")
	# (build 533) the Fold's log still carried the refusal: silent in the chat AND in the log road.
	var ask: String = "company is lowest: cannot be sensed: gatherings and teaching each other are not sensed in this build"
	m.say(ask, 300500)
	check(m.chat_view(300500)["bubbles"].is_empty() and String(m.chat_line(300500)["text"]).find("company") < 0, "the lowest line that cannot be sensed is not in the chat")
	check(not m.printed.any(func(t: String) -> bool: return t.contains("cannot be sensed")) and m.logged.has(ask), "and not printed to the log (kept in logged)")
	m.say("Our chat together is open.", 301000)
	check(m.chat_view(301000)["bubbles"].size() == 1, "a real line still reaches the chat")
	var any_dead: bool = false
	for b in m.chat_view(302000)["bubbles"]:
		for c in b.get("chips", []):
			any_dead = any_dead or not bool(c.get("live", false))
	check(not any_dead, "no chip that cannot act is shown")
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
