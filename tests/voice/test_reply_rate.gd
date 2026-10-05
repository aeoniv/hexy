extends SceneTree
const ReplyRate = preload("res://scripts/logic/voice/reply_rate.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
class CounterRing extends RefCounted:
	var rate = preload("res://scripts/logic/voice/reply_rate.gd").new()
	func card_offered() -> void:
		rate.offered()
	func card_answered() -> void:
		rate.answered()
var failures: int = 0

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok:
		failures += 1

func _initialize() -> void:
	var rate = ReplyRate.new()
	check(rate.reply_rate() == null, "no offered card leaves the rate absent")
	rate.offered(true)
	rate.answered(true)
	check(rate.pushed == 0 and rate.tapped == 0, "lab cards change no count")
	rate.offered()
	check(rate.reply_rate() == 0.0, "first offered card gives a held zero")
	rate.answered()
	rate.offered()
	check(rate.pushed == 2 and rate.tapped == 1 and rate.reply_rate() == 0.5, "one reply to two offers")
	var saved: Dictionary = rate.state()
	var restored = ReplyRate.new()
	check(restored.load_state(saved) and restored.reply_rate() == 0.5, "state survives restoration")
	check(not restored.load_state({"v": 1, "pushed": 1, "tapped": 2}) and restored.state() == saved,
		"invalid state changes nothing")
	var backend := CounterRing.new()
	var model = ScreenModel.new()
	model.ring = backend
	model.override = {"kind": "choice", "text": "choose", "accept": "yes", "dismiss": "no", "yes_line": "kept"}
	model.stream_view(1)
	model.stream_view(1)
	check(backend.rate.pushed == 1, "redrawing one card drop does not offer a second card")
	model.drop_pressed("card:1", "yes", 2)
	check(backend.rate.tapped == 1, "pressing the drop's accept counts one reply")
	model.override = {"kind": "choice", "text": "choose", "accept": "yes", "dismiss": "no", "yes_line": "kept"}
	model.stream_view(3)
	check(backend.rate.pushed == 2, "a later card with the same words is a new offer")
	quit(1 if failures else 0)
