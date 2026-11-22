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
	for w in ["profile", "signs"]:
		check(m.send(w, 100) and g.got.has(w), "with a friend chat open, %s reaches the game" % w)
	m.birth_ask.start()
	check(m.birth_ask.active(), "the birth is asked")
	check(m.send("quest", 200) and g.got.has("quest") and m.birth_ask.active(), "with the birth asked, quest reaches the game, the ask stays")
	g.got.clear()
	m.send("hello there", 300)
	check(g.got.is_empty(), "a plain line does not reach the game while the birth is asked")
	quit(1 if failed else 0)
