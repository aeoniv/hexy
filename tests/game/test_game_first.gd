extends SceneTree
## (b186, b185 duo: "profile" and "signs" went to the friend as chat) a game command by name
## reaches the game first, with a friend chat open or the birth asked; a plain line still goes
## to the friend.
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Game := preload("res://scripts/integration/hexy_game.gd")
var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


class FakeGame extends "res://scripts/integration/hexy_game.gd":
	var got: Array = []
	func typed(text: String) -> bool:
		got.append(text)
		return true


func _initialize() -> void:
	for w in ["profile", "signs", "quest", "cast", "explore", "goal", "path", "meridian", "today", "gemini key x"]:
		check(Game.is_command(w), "%s is a game command" % w)
	check(not Game.is_command("are you there?") and not Game.is_command("hello"), "a plain line is not a command")
	var m = ScreenModel.new()
	m.set_meta("connect_birth_asked", true)
	var g := FakeGame.new()
	m.set_meta("hexy_game", g)
	# a friend chat open
	m.tick["together_chat"] = {"since_ms": 0}
	check(m.together_open(), "the friend chat is open")
	# (b194, owner) with a friend chat open plain words go to the friend; "hexy <cmd>" or "/<cmd>" to the game
	m.send("profile", 100)
	check(not g.got.has("profile"), "with a friend chat open, a plain \"profile\" goes to the friend")
	check(m.send("hexy profile", 100) and g.got.has("profile"), "\"hexy profile\" reaches the game")
	check(m.send("/signs", 100) and g.got.has("signs"), "\"/signs\" reaches the game")
	# (b201, b200 A22: "hexy what should I eat tonight?" went to the friend) a line addressed to
	# Hexy that is no command is asked of Hexy (the game's typed, then the model), not the friend
	g.got.clear()
	check(m.send("hexy what should I eat tonight?", 100) and g.got.has("what should I eat tonight?"),
		"\"hexy <question>\" with a friend chat open is asked of Hexy %s" % str(g.got))
	var mine: int = (m.stream_view() as Array).filter(func(d): return String(d.get("text", "")) == "/signs").size()
	check(mine == 1, "the line's bubble is added once (%d)" % mine)
	m.tick["together_chat"] = {}
	m.birth_ask.start()
	check(m.birth_ask.active(), "the birth is asked")
	check(m.send("quest", 200) and g.got.has("quest") and m.birth_ask.active(), "with the birth asked, quest reaches the game, the ask stays")
	# (b203, b202 A22: the rhythm/song/shot chips under the song's result line did nothing) a chip
	# whose offer is gone and whose act is not offered now answers in a line, never nothing
	m.chip_pressed("act|act_start:rhythm", 250)
	var line: String = String(m.chat_line(250).get("text", ""))
	check(line.contains("rhythm: not now"),
		"a stale rhythm chip says \"rhythm: not now\" (%s)" % line)
	g.got.clear()
	m.send("hello there", 300)
	check(g.got.is_empty(), "a plain line does not reach the game while the birth is asked")
	quit(1 if failed else 0)
