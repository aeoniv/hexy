class_name NeedsEdge
extends RefCounted

## TRIGGER EDGES FOR NEEDS (N15 §4, N12 §5/§7). Pure state machine, no Nodes,
## no timers, no signals: app.gd feeds it one rig `result` per window and one
## `on_tapped(type)` per finger, and it answers with the card to push (or {}).
##
## LAWS: the fly decides -- a need crossing its threshold OFFERS a card, the
## keeper touches it or not; never on a clock -- every call here rides the
## window the rig already cast; qwen speaks only through cards -- the sentence
## comes from qwen's own few-shot voice for that need (cards_fewshot.json),
## never free text; one reward path -- a tap lowers the need's threshold, an
## ignored card raises it (habituation), nothing else moves it.
##
## Habituation: threshold per need starts at THRESHOLD_START; a pushed card
## nobody tapped by the next window -> +THRESHOLD_STEP (cap THRESHOLD_MAX);
## a tap on a card of that need's type -> -THRESHOLD_STEP (floor THRESHOLD_MIN).

const THRESHOLD_START: float = 0.5
const THRESHOLD_STEP: float = 0.1
const THRESHOLD_MAX: float = 0.95
const THRESHOLD_MIN: float = 0.3
## Novelty running mean over windows (a slow EMA, ~64 windows).
const NOVELTY_EMA: float = 1.0 / 64.0

var thresholds: Dictionary = {}    # need -> float
var last_level: Dictionary = {}    # need -> level seen last window (0 when absent)
var pending: Dictionary = {}       # need -> card type pushed, awaiting a tap
var novelty_mean: float = -1.0     # -1 until the first window
var last_picked: Dictionary = {}   # the need picked this window ({} when none)

## N15 growth / N12 §7 events -- COUNTERS AND LATCHES (additive, all read-only
## from outside except through the on_*/note_* calls):
##   pushed / tapped     every card offered / every chip touched (reply_rate)
##   pushed_by_type / tapped_by_type   the same, per card type
##   ask_pending         an ask-name card is on the glass, awaiting a tap
##   ask_refused         an ask-name card met the next window untouched
##                       (Journey `refused`); cleared by the next ask-name tap
##   rewarded_windows    windows left in which Journey sees `rewarded` (an
##                       ask-name or line tap; REWARD_WINDOWS long)
##   peer_seen_ms        wall ms a peer was last heard, -1 never (nobody_near)
const REWARD_WINDOWS: int = 3
const DAY_MS: float = 86_400_000.0

var pushed: int = 0
var tapped: int = 0
var pushed_by_type: Dictionary = {}
var tapped_by_type: Dictionary = {}
var ask_pending: bool = false
var ask_refused: bool = false
var rewarded_windows: int = 0
var peer_seen_ms: int = -1
var windows: int = 0
## Set by app.gd around a debug-only lab poke (Studio taps, lab_fire_*) and
## around a `later`/`ignore` chip. While true, pushed/tapped do not move, so
## a lab chip can never inflate reply_rate into a real growth gate.
var lab_mode: bool = false


func threshold_of(need: String) -> float:
	return float(thresholds.get(need, THRESHOLD_START))


## Fold one rig result into the slow meters (novelty mean). Call once per window.
func observe(result: Dictionary) -> void:
	var nov: float = clampf(float(result.get("novelty", 0.0)), 0.0, 1.0)
	novelty_mean = nov if novelty_mean < 0.0 else lerpf(novelty_mean, nov, NOVELTY_EMA)


## Start a window: every card still pending from the last window was ignored
## -> habituate (threshold up). An ask-name still pending is a REFUSAL. Call
## BEFORE pick() each window.
func begin_window() -> void:
	windows += 1
	for need in pending.keys():
		thresholds[need] = minf(THRESHOLD_MAX, threshold_of(String(need)) + THRESHOLD_STEP)
	pending.clear()
	if ask_pending:
		ask_refused = true
		ask_pending = false
	if rewarded_windows > 0:
		rewarded_windows -= 1


## An ask-name card went onto the glass (app.gd pushes it ungated).
func note_ask_pushed() -> void:
	ask_pending = true
	if lab_mode:
		return
	_count(pushed_by_type, Cards.TYPE_ASK_NAME)
	pushed += 1


## Any other card pushed outside pick() (the forecast rider): counted only.
func note_pushed(card_type: String) -> void:
	if lab_mode:
		return
	_count(pushed_by_type, card_type)
	pushed += 1


## A peer was heard on the wire at `now_ms` (wall clock).
func note_peer(now_ms: int) -> void:
	peer_seen_ms = maxi(peer_seen_ms, now_ms)


## Days since a peer was heard, -1.0 when never.
func peer_days_ago(now_ms: int) -> float:
	if peer_seen_ms < 0:
		return -1.0
	return maxf(0.0, float(now_ms - peer_seen_ms) / DAY_MS)


## tapped / pushed, 0.0 before the first card.
func reply_rate() -> float:
	return float(tapped) / float(pushed) if pushed > 0 else 0.0


## The two Journey events this edge can vouch for (N12 §7 E1/E2).
func journey_events() -> Dictionary:
	return {"refused": ask_refused, "rewarded": rewarded_windows > 0}


static func _count(table: Dictionary, key: String) -> void:
	table[key] = int(table.get(key, 0)) + 1


## The top need (needs is level-desc from Needs.read) whose level crossed its
## threshold THIS window (was below last window, is at/above now). Updates
## last_level for every need; a need not read this window falls to 0.
func pick(needs: Array) -> Dictionary:
	var seen: Dictionary = {}
	var chosen: Dictionary = {}
	for raw in needs:
		var n: Dictionary = raw
		var name: String = String(n.get("need", ""))
		var lvl: float = float(n.get("level", 0.0))
		seen[name] = lvl
		if chosen.is_empty():
			var th: float = threshold_of(name)
			var before: float = float(last_level.get(name, 0.0))
			if lvl >= th and before < th:
				chosen = n
	last_level = seen
	last_picked = chosen
	return chosen


## A card was pushed for `need`: remember it so the next window can judge
## whether it was ignored.
func on_pushed(need: String, card_type: String) -> void:
	pending[need] = card_type
	if lab_mode:
		return
	_count(pushed_by_type, card_type)
	pushed += 1


## A finger touched a card of `card_type`: the first pending need of that
## type is answered -> threshold down. Returns the need answered, "" if none.
## ONE REWARD PATH: this is also where Journey's `rewarded` is latched -- an
## ask-name or line tap is the answer that reaches SkillLesson (N12 §7 E2) --
## and where an ask-name tap clears `ask_refused`.
func on_tapped(card_type: String) -> String:
	if not lab_mode:
		tapped += 1
		_count(tapped_by_type, card_type)
	if card_type == Cards.TYPE_ASK_NAME:
		ask_pending = false
		ask_refused = false
	if card_type == Cards.TYPE_ASK_NAME or card_type == Cards.TYPE_LINE:
		rewarded_windows = REWARD_WINDOWS
	for need in pending.keys():
		if String(pending[need]) == card_type:
			thresholds[need] = maxf(THRESHOLD_MIN, threshold_of(String(need)) - THRESHOLD_STEP)
			pending.erase(need)
			return String(need)
	return ""


# --- persistence (counters, thresholds, peer stamp) ------------------------------

## Everything worth keeping across a boot, as plain JSON-able data.
func to_dict() -> Dictionary:
	return {"v": 1, "thresholds": thresholds.duplicate(), "pushed": pushed, "tapped": tapped,
		"pushed_by_type": pushed_by_type.duplicate(), "tapped_by_type": tapped_by_type.duplicate(),
		"peer_seen_ms": peer_seen_ms, "windows": windows}


func from_dict(d: Dictionary) -> void:
	thresholds = {}
	for k in (d.get("thresholds", {}) as Dictionary):
		thresholds[String(k)] = float(d["thresholds"][k])
	pushed = int(d.get("pushed", 0))
	tapped = int(d.get("tapped", 0))
	pushed_by_type = (d.get("pushed_by_type", {}) as Dictionary).duplicate()
	tapped_by_type = (d.get("tapped_by_type", {}) as Dictionary).duplicate()
	peer_seen_ms = int(d.get("peer_seen_ms", -1))
	windows = int(d.get("windows", 0))


# --- lab isolation (F2) -----------------------------------------------------

## A full deep copy of every field a Lab call could touch (counters, latches,
## per-window state), so app.gd can run a lab_* call against real logic and
## then put the world back exactly as it was.
func snapshot() -> Dictionary:
	return {
		"thresholds": thresholds.duplicate(true), "last_level": last_level.duplicate(true),
		"pending": pending.duplicate(true), "novelty_mean": novelty_mean,
		"last_picked": last_picked.duplicate(true), "pushed": pushed, "tapped": tapped,
		"pushed_by_type": pushed_by_type.duplicate(true), "tapped_by_type": tapped_by_type.duplicate(true),
		"ask_pending": ask_pending, "ask_refused": ask_refused,
		"rewarded_windows": rewarded_windows, "peer_seen_ms": peer_seen_ms, "windows": windows,
	}


func restore(d: Dictionary) -> void:
	thresholds = (d.get("thresholds", {}) as Dictionary).duplicate(true)
	last_level = (d.get("last_level", {}) as Dictionary).duplicate(true)
	pending = (d.get("pending", {}) as Dictionary).duplicate(true)
	novelty_mean = float(d.get("novelty_mean", -1.0))
	last_picked = (d.get("last_picked", {}) as Dictionary).duplicate(true)
	pushed = int(d.get("pushed", 0))
	tapped = int(d.get("tapped", 0))
	pushed_by_type = (d.get("pushed_by_type", {}) as Dictionary).duplicate(true)
	tapped_by_type = (d.get("tapped_by_type", {}) as Dictionary).duplicate(true)
	ask_pending = bool(d.get("ask_pending", false))
	ask_refused = bool(d.get("ask_refused", false))
	rewarded_windows = int(d.get("rewarded_windows", 0))
	peer_seen_ms = int(d.get("peer_seen_ms", -1))
	windows = int(d.get("windows", 0))


func save(path: String) -> bool:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(to_dict()))
	f.close()
	return true


func load(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	from_dict(parsed)
	return true


## N12 §7: the forecast card only rides a forecast-type need or a fired ask.
static func wants_forecast(picked: Dictionary, ask: bool) -> bool:
	return ask or String(picked.get("card_type", "")) == Cards.TYPE_FORECAST


# --- card builders (every one passes Cards.validate) ----------------------------

## The lowest moving line (1..6) of the cast, 1 when none moves.
static func line_ref_of(result: Dictionary) -> int:
	var moving: int = int(result.get("moving", 0)) & 63
	for i in range(6):
		if moving & (1 << i):
			return i + 1
	return 1


## King Wen number 1..64 of the cast, 1 when the result carries none.
static func hex_of(result: Dictionary) -> int:
	var kw: int = int(result.get("king_wen", 0))
	if kw < 1 or kw > 64:
		kw = KingWen.number(int(result.get("h", 0)) & 63)
	return clampi(kw, 1, 64)


## qwen's own voice for this need: the first few-shot example tagged with the
## need and of the need's card type (then any tagged one), else the need's
## label as a plain clause.
static func sentence_for(need: Dictionary, fewshot: Array) -> String:
	var name: String = String(need.get("need", ""))
	var want_type: String = String(need.get("card_type", Cards.TYPE_LINE))
	var any_tagged: String = ""
	for e in fewshot:
		if typeof(e) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = e
		var tags: Variant = d.get("needs", null)
		if typeof(tags) != TYPE_ARRAY or not (tags as Array).has(name):
			continue
		var s: String = String(d.get("sentence", ""))
		if s == "":
			continue
		if String(d.get("type", "")) == want_type:
			return s
		if any_tagged == "":
			any_tagged = s
	if any_tagged != "":
		return any_tagged
	if name.begins_with("door_closed:"):
		return "%s is closed; open it?" % name.substr("door_closed:".length())
	return name.replace("_", " ")


## The card a need speaks through, clean (Cards.validate) or {}.
static func card_for(need: Dictionary, result: Dictionary, fewshot: Array = []) -> Dictionary:
	var t: String = String(need.get("card_type", Cards.TYPE_LINE))
	if not Cards.CHIPS_BY_TYPE.has(t):
		return {}
	var line_ref: Variant = line_ref_of(result) if bool(Cards.LINE_REF_REQUIRED_BY_TYPE[t]) else null
	var hex: Variant = hex_of(result) if bool(Cards.HEX_REQUIRED_BY_TYPE[t]) else null
	var raw: Dictionary = {
		"type": t,
		"sentence": sentence_for(need, fewshot),
		"chips": (Cards.CHIPS_BY_TYPE[t] as Array).duplicate(),
		"line_ref": line_ref,
		"hex": hex,
	}
	var name: String = String(need.get("need", ""))
	if t == Cards.TYPE_DOOR and name.begins_with("door_closed:"):
		raw["door"] = name.substr("door_closed:".length())
	return Cards.validate(raw)


## N12 §5: the ask-name card (ungated by Cards).
static func ask_card() -> Dictionary:
	return Cards.validate({
		"type": Cards.TYPE_ASK_NAME,
		"sentence": "name this gesture?",
		"chips": (Cards.CHIPS_BY_TYPE[Cards.TYPE_ASK_NAME] as Array).duplicate(),
		"line_ref": null,
		"hex": null,
	})


## N12 §7: forecast top-1 as a card, {} when the result has no forecast.
## p is spoken as a percent (a "." mid-sentence fails the one-sentence rule).
static func forecast_card(result: Dictionary) -> Dictionary:
	var fc: Array = result.get("forecast", []) as Array
	if fc.is_empty() or typeof(fc[0]) != TYPE_DICTIONARY:
		return {}
	var top: Dictionary = fc[0]
	var hex: int = clampi(KingWen.number(int(top.get("h", 0)) & 63), 1, 64)
	var pct: int = clampi(int(roundf(float(top.get("p", 0.0)) * 100.0)), 0, 100)
	return Cards.validate({
		"type": Cards.TYPE_FORECAST,
		"sentence": "usually, the next posture is hexagram %d (p %d%%)" % [hex, pct],
		"chips": [],
		"line_ref": null,
		"hex": hex,
	})
