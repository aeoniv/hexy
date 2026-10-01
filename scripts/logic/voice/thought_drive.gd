class_name ThoughtDrive
extends RefCounted

## THE UNPROMPTED VOICE. Qwen only ever thought when a hub was tapped; this is
## the one place the creature may speak up on its own. Pure: no Node, no Time.
## The caller hands `facts` and `now_ms` each tick, and the drive answers with
## the name of the ACTION it ran ("" when silent). Actions are named Callables
## (a tiny bounded registry): "daily" (character's daily line) and "thought"
## (qwen.ask(THOUGHT_QUESTION)). Each returns true when it actually spoke/was
## accepted; only then is the shared rate limit stamped.
##
## Every line still reaches the glass through the existing card path (front's
## beat -> app._on_composer_card -> CardStream + UnsolicitedGate); the drive
## decides only WHEN, never HOW a card is shown.
##
## facts keys (missing = permissive default):
##   qwen_busy: bool, card_showing: bool, typing: bool,
##   screen_on: bool (default true), mood: String, stillness: float 0..1,
##   startled: bool

const MIN_GAP_MS: int = 20 * 60 * 1000
const REST_STILL_MS: int = 10 * 60 * 1000
const REST_STILLNESS: float = 0.95
const REST_MOOD: String = "sluggish"

## Order is priority: the daily line first, the free thought otherwise.
const ACTION_ORDER: Array[String] = ["daily", "thought"]

var _actions: Dictionary = {}  # name -> Callable() -> bool
var _last_spoke_ms: int = -1
var _still_since_ms: int = -1
## Why the last step stayed silent ("" after it spoke). For tests and the Lab.
var last_block: String = ""


func register(name: String, action: Callable) -> void:
	if ACTION_ORDER.has(name):
		_actions[name] = action


## The reason the drive may not speak now, "" when it may.
func blocked(now_ms: int, facts: Dictionary) -> String:
	_track_stillness(now_ms, float(facts.get("stillness", 0.0)))
	if bool(facts.get("qwen_busy", false)):
		return "busy"
	if bool(facts.get("card_showing", false)):
		return "card"
	if bool(facts.get("typing", false)):
		return "typing"
	if bool(facts.get("startled", false)):
		return "startle"
	if not bool(facts.get("screen_on", true)) or String(facts.get("mood", "")) == REST_MOOD:
		return "rest"
	if _still_since_ms >= 0 and now_ms - _still_since_ms >= REST_STILL_MS:
		return "rest"
	if _last_spoke_ms >= 0 and now_ms - _last_spoke_ms < MIN_GAP_MS:
		return "rate"
	return ""


func step(now_ms: int, facts: Dictionary) -> String:
	last_block = blocked(now_ms, facts)
	if last_block != "":
		return ""
	for name in ACTION_ORDER:
		var a: Variant = _actions.get(name, null)
		if a == null or not (a as Callable).is_valid():
			continue
		if bool((a as Callable).call()):
			_last_spoke_ms = now_ms
			return name
	last_block = "silent"
	return ""


func last_spoke_ms() -> int:
	return _last_spoke_ms


func _track_stillness(now_ms: int, stillness: float) -> void:
	if stillness >= REST_STILLNESS:
		if _still_since_ms < 0:
			_still_since_ms = now_ms
	else:
		_still_since_ms = -1
