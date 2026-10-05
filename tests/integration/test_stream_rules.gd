extends SceneTree
## Console stream cases 23 and 24 (interface.test.ts:1169-1224).

const Stream = preload("res://scripts/integration/stream.gd")
const Cards = preload("res://scripts/logic/voice/cards.gd")
var failed: bool = false


func _initialize() -> void:
	_check(Stream.MENU_KINDS.size() == 12, "24 twelve drawing kinds")
	for kind in Stream.MENU_KINDS:
		_check(Stream.valid_drop({"kind": kind, "text": "x", "buttons": Stream.MENU_DEFAULT[kind]}), "24 own buttons " + kind)
	_check(not Stream.valid_drop({"kind": "poll", "text": "x", "buttons": []}), "24 closed menu")
	_check(not Stream.valid_drop({"kind": "ask", "text": "x", "buttons": ["Buy"]}), "24 foreign button")
	_check(not Stream.valid_drop({"kind": "line", "text": "x".repeat(121), "buttons": []}), "24 length")
	_check(Stream.valid_drop({"kind": "ask", "text": "body is fading · walk 10 min", "buttons": ["Do it", "Later"]}), "24 ask")
	_check(Stream.valid_drop({"kind": "ask-name", "text": "Name?", "buttons": ["name", "later"]}), "24 app kind")
	_check(Stream.clip("x".repeat(121)).length() == Cards.MAX_SENTENCE_LEN, "24 clip")
	_check(Stream.ask_text("body") == "body is fading · walk 10 min", "24 ask words")
	var c: Array = [{"key": "a", "self": true}, {"key": "b", "self": true}, {"key": "c"}]
	_check(Stream.pick_drop(c, [], null, 0).get("key") == "a", "24 first pass")
	_check(Stream.pick_drop(c, ["a"], 0, 1000).get("key") == "c", "24 live and gate")
	_check(Stream.pick_drop(c, ["a"], 0, Cards.HOUR_MS).get("key") == "b", "24 hour boundary")
	_check(Stream.pick_drop(c, ["a", "b", "c"], null, 0).is_empty(), "24 none")
	var many: Array = []
	for i in range(25):
		many.append({"id": i, "kind": "line"})
	_check(Stream.keep_last(many).size() == Stream.STREAM_MAX, "24 last twenty")
	_check(Stream.keep_last(many)[0].id == 5, "24 oldest kept")
	var ordered: Array = Stream.stream_order([{"id": 1, "kind": "permission"}, {"id": 2, "kind": "me"}])
	_check(ordered[0].id == 2 and ordered[1].id == 1, "23 open Allow all last")
	_check(Stream.LATER_MS == 20 * 60 * 1000, "23 Later gate")
	quit(1 if failed else 0)


func _check(ok: bool, name: String) -> void:
	if not ok:
		failed = true
		push_error(name)
