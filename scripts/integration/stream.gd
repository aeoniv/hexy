extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
## Pure stream rules. Time and candidate order come from the caller.

const Cards = preload("res://scripts/logic/voice/cards.gd")
const MENU_KINDS: Array[String] = ["line", "ask", "permission", "step", "name", "person", "offer", "keep", "reading", "choice", "add-on", "together"]
const MENU_DEFAULT: Dictionary = {
	"line": [], "ask": ["Do it", "Later"], "permission": ["Allow all"],
	"step": ["Done", "Skip"], "name": ["Save", "Discard"],
	"person": ["Offer", "Ask for it", "Do it together", "Wave"],
	"offer": ["Send", "Keep"], "keep": ["Keep", "Refuse"],
	"reading": ["Tell"], "choice": ["Keep", "Reset"],
	"add-on": ["Open", "Install"], "together": ["Join", "Do it", "Leave"],
}
const HELD: Array[String] = ["Keep going", "Stop"]
const SELF_DROP_KINDS: Array[String] = ["add-on", "person", "reading", "together"]
const STREAM_MAX: int = 20
const GATE_MS: int = Cards.HOUR_MS
const MAX_CHARS: int = Cards.MAX_SENTENCE_LEN
const LATER_MS: int = 20 * 60 * 1000
const ACTS: Dictionary = {
	Spine.LINE_LABELS[0]: "walk 10 min", Spine.LINE_LABELS[1]: "replay a meal skill", Spine.LINE_LABELS[2]: "breathe slowly 2 min",
	Spine.LINE_LABELS[3]: "bedside mode tonight", Spine.LINE_LABELS[4]: "sit still 20 min", Spine.LINE_LABELS[5]: "a shared task with an ally",
}

## Draw order, with every open permission at the end.
static func stream_order(drops: Array) -> Array:
	var out: Array = []
	var pinned: Array = []
	for d in drops:
		if d is Dictionary and String(d.get("kind", "")) == "permission" and not bool(d.get("done", false)) and (d.get("buttons", []) as Array).has("Allow all"):
			pinned.append(d)
		else:
			out.append(d)
	out.append_array(pinned)
	return out


## Keep the session's last twenty before ordering it for the view.
static func keep_last(drops: Array) -> Array:
	return drops.slice(maxi(0, drops.size() - STREAM_MAX))


## Return one candidate, or an empty dictionary. A live key and the shared self-drop gate exclude candidates.
static func pick_drop(candidates: Array, live: Array, last_self: Variant, now_ms: int) -> Dictionary:
	for c in candidates:
		if not c is Dictionary or live.has(c.get("key", null)):
			continue
		if bool(c.get("self", false)) and SELF_DROP_KINDS.has(String(c.get("kind", ""))) and last_self != null and now_ms - int(last_self) < Cards.HOUR_MS:
			continue
		return c
	return {}


## App wire cards retain their strict Cards.validate contract. Stream drops use the union menu.
static func valid_drop(d: Dictionary) -> bool:
	if d.has("type") and d.has("sentence"):
		return not Cards.validate(d).is_empty()
	var kind: String = String(d.get("kind", ""))
	var body: String = String(d.get("text", ""))
	if body.strip_edges().is_empty() or body.length() > Cards.MAX_SENTENCE_LEN:
		return false
	var buttons: Array = d.get("buttons", [])
	if not buttons is Array:
		return false
	if kind == "me":
		return buttons.is_empty()
	var menu: Array = MENU_DEFAULT.get(kind, Cards.CHIPS_BY_TYPE.get(kind, []))
	if not MENU_DEFAULT.has(kind) and not Cards.CHIPS_BY_TYPE.has(kind):
		return false
	var allowed: Array = menu.duplicate()
	if kind == "ask":
		allowed.append_array(HELD)
	for button in buttons:
		if not allowed.has(button):
			return false
	return true


static func clip(value: String, limit: int = Cards.MAX_SENTENCE_LEN) -> String:
	if value.length() <= limit:
		return value
	if limit <= 0:
		return ""
	return value.substr(0, limit - 1) + "…"


static func ask_text(need: String) -> String:
	return "%s is fading · %s" % [need, String(ACTS.get(need, "an act a sense can confirm"))]
