extends SceneTree

## NEEDS WIRING SMOKE -- scripts/core/needs_edge.gd (N15 §4, N12 §5/§7).
##   1. pick: only a need that CROSSES its threshold this window fires; once
##   2. habituation: ignored -> +0.1 (cap 0.95); tapped -> -0.1 (floor 0.3)
##   3. cards: card_for / ask_card / forecast_card all pass Cards.validate,
##      sentence comes from the need-tagged few-shot, refs from the result
##   4. wants_forecast: forecast need or ask, nothing else
## Prints === ALL PASS === or fails.

const NeedsEdge = preload("res://scripts/logic/voice/needs_edge.gd")
const Needs = preload("res://scripts/logic/brain/needs.gd")

var _fails: int = 0


func _init() -> void:
	_pick_crossing()
	_habituation()
	_cards()
	_forecast_gate()
	_counters_and_events()
	_persistence()
	print("\n=== ALL PASS ===" if _fails == 0 else "\n=== %d FAIL ===" % _fails)
	quit(0 if _fails == 0 else 1)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_fails += 1


func _need(name: String, level: float, t: String = "line") -> Dictionary:
	return {"need": name, "level": level, "door": "tarsi", "card_type": t, "stage": "TRIALS"}


func _pick_crossing() -> void:
	print("\n- pick fires on the crossing only")
	var e = NeedsEdge.new()
	e.begin_window()
	_check(e.pick([_need("a", 0.4)]).is_empty(), "below threshold: nothing")
	e.begin_window()
	var p: Dictionary = e.pick([_need("a", 0.6), _need("b", 0.9)])
	_check(String(p.get("need", "")) == "a", "top need in the given order crossing 0.5 -> a (got %s)" % str(p.get("need")))
	e.begin_window()
	_check(e.pick([_need("a", 0.7)]).is_empty(), "still above: no second card")
	e.begin_window()
	_check(e.pick([]).is_empty() and float(e.last_level.get("a", 0.0)) == 0.0, "absent need falls to 0")
	e.begin_window()
	_check(String(e.pick([_need("a", 0.6)]).get("need", "")) == "a", "re-crosses -> fires again")


func _habituation() -> void:
	print("\n- habituation")
	var e = NeedsEdge.new()
	e.begin_window()
	e.pick([_need("a", 0.6)])
	e.on_pushed("a", "line")
	e.begin_window()  # nobody tapped
	_check(is_equal_approx(e.threshold_of("a"), 0.6), "ignored: 0.5 -> 0.6 (%.2f)" % e.threshold_of("a"))
	_check(e.pending.is_empty(), "pending cleared")
	for i in range(10):
		e.on_pushed("a", "line")
		e.begin_window()
	_check(is_equal_approx(e.threshold_of("a"), 0.95), "cap 0.95 (%.2f)" % e.threshold_of("a"))
	var f = NeedsEdge.new()
	f.on_pushed("b", "forecast")
	_check(f.on_tapped("line") == "", "tap of another type answers nothing")
	_check(f.on_tapped("forecast") == "b", "tap of the pushed type answers b")
	_check(is_equal_approx(f.threshold_of("b"), 0.4), "tapped: 0.5 -> 0.4 (%.2f)" % f.threshold_of("b"))
	f.begin_window()
	_check(is_equal_approx(f.threshold_of("b"), 0.4), "answered card is not also habituated")
	for i in range(10):
		f.on_pushed("b", "forecast")
		f.on_tapped("forecast")
	_check(is_equal_approx(f.threshold_of("b"), 0.3), "floor 0.3 (%.2f)" % f.threshold_of("b"))


func _cards() -> void:
	print("\n- cards")
	var result := {"h": 0, "king_wen": 2, "moving": 0b000100, "novelty": 0.3, "ask": false,
		"forecast": [{"h": 63, "p": 0.42}, {"h": 1, "p": 0.1}]}
	var fewshot: Array = CardPrompt.load_fewshot()
	var needs: Array = Needs.read({"skills": [{"id": "w", "name": "wave", "last_scored_days": 4.0, "confirmed": true}], "peer_days_ago": 1.0})
	_check(needs.size() == 1 and needs[0]["need"] == "motion_fading", "one motion_fading need")
	var card: Dictionary = NeedsEdge.card_for(needs[0], result, fewshot)
	_check(not card.is_empty() and card["type"] == "line", "line card validates")
	_check(card.get("line_ref", null) == 3 and card.get("hex", null) == 2, "line_ref = lowest moving (3), hex = king_wen (2)")
	_check(String(card.get("sentence", "")).contains("fading"), "sentence from the motion_fading few-shot: %s" % card.get("sentence"))
	var door: Dictionary = NeedsEdge.card_for({"need": "door_closed:ear", "level": 0.3, "door": "ear", "card_type": "door", "stage": "MENTOR"}, result, fewshot)
	_check(not door.is_empty() and door["chips"] == ["open door", "install"], "door card validates with its fixed chips")
	var peer: Dictionary = NeedsEdge.card_for({"need": "nobody_near", "level": 1.0, "door": "wire", "card_type": "peer", "stage": "MENTOR"}, result, [])
	_check(not peer.is_empty() and peer["line_ref"] == null and peer["hex"] == null, "peer card without fewshot still validates")
	var ask: Dictionary = NeedsEdge.ask_card()
	_check(not ask.is_empty() and ask["type"] == "ask-name", "ask-name card validates")
	var fc: Dictionary = NeedsEdge.forecast_card(result)
	_check(not fc.is_empty() and int(fc["hex"]) == KingWen.number(63) and String(fc["sentence"]).contains("42%"), "forecast top-1 -> hex %s, p 42%%" % str(fc.get("hex")))
	_check(NeedsEdge.forecast_card({}).is_empty(), "no forecast -> {}")
	var stream = Cards.CardStream.new()
	_check(stream.push(card, 0) and stream.push(ask, 0), "line + ask never gated")
	_check(stream.push(fc, 0) and not stream.push(door, 1000), "one unsolicited per hour")


func _forecast_gate() -> void:
	print("\n- wants_forecast")
	_check(NeedsEdge.wants_forecast({}, true), "ask -> yes")
	_check(NeedsEdge.wants_forecast(_need("dawn_unknown", 1.0, "forecast"), false), "forecast need -> yes")
	_check(not NeedsEdge.wants_forecast(_need("a", 1.0, "line"), false), "line need -> no")
	_check(not NeedsEdge.wants_forecast({}, false), "nothing -> no")


func _counters_and_events() -> void:
	print("\n- counters, reply_rate, journey events")
	var e = NeedsEdge.new()
	_check(is_zero_approx(e.reply_rate()), "reply_rate 0 before any card")
	e.begin_window()
	e.on_pushed("a", "line")
	e.note_pushed("forecast")
	e.on_tapped("line")
	_check(e.pushed == 2 and e.tapped == 1, "pushed 2 / tapped 1 (%d/%d)" % [e.pushed, e.tapped])
	_check(is_equal_approx(e.reply_rate(), 0.5), "reply_rate 0.5 (%.2f)" % e.reply_rate())
	_check(int(e.pushed_by_type.get("forecast", 0)) == 1 and int(e.tapped_by_type.get("line", 0)) == 1, "per-type counters")
	var ev: Dictionary = e.journey_events()
	_check(bool(ev["rewarded"]) and not bool(ev["refused"]), "line tap -> rewarded, not refused")
	for i in range(NeedsEdge.REWARD_WINDOWS):
		e.begin_window()
	_check(not bool(e.journey_events()["rewarded"]), "rewarded fades after %d windows" % NeedsEdge.REWARD_WINDOWS)
	# an ask-name nobody touched by the next window is a refusal
	e.note_ask_pushed()
	_check(e.ask_pending and e.pushed == 3, "ask pending, counted")
	e.begin_window()
	_check(bool(e.journey_events()["refused"]), "ask untouched -> refused")
	e.note_ask_pushed()
	e.on_tapped("ask-name")
	ev = e.journey_events()
	_check(not bool(ev["refused"]) and bool(ev["rewarded"]), "ask tapped -> refusal cleared, rewarded")
	_check(e.on_tapped("peer") == "" and not bool(e.journey_events()["refused"]), "peer tap: counted, no reward latch change")
	# peers
	var f = NeedsEdge.new()
	_check(f.peer_days_ago(1000) < 0.0, "peer never -> -1")
	f.note_peer(1_000_000)
	f.note_peer(500)  # older stamp never wins
	_check(is_equal_approx(f.peer_days_ago(1_000_000 + 86_400_000 * 2), 2.0), "peer 2 days ago (%.2f)" % f.peer_days_ago(1_000_000 + 86_400_000 * 2))


func _persistence() -> void:
	print("\n- persistence")
	var path := "user://_needs_edge_smoke.json"
	var e = NeedsEdge.new()
	e.begin_window()
	e.on_pushed("a", "line")
	e.begin_window()  # habituated -> 0.6
	e.on_pushed("b", "peer")
	e.on_tapped("peer")
	e.note_peer(123456)
	_check(e.save(path), "save ok")
	var u = NeedsEdge.new()
	_check(u.load(path), "load ok")
	_check(is_equal_approx(u.threshold_of("a"), 0.6) and is_equal_approx(u.threshold_of("b"), 0.4), "thresholds roundtrip")
	_check(u.pushed == 2 and u.tapped == 1 and u.peer_seen_ms == 123456 and u.windows == 2, "counters + peer stamp + windows roundtrip")
	_check(u.pending.is_empty() and not u.ask_refused, "pending/latches start clean after a load")
	_check(not NeedsEdge.new().load("user://_no_such_edge.json"), "missing file -> false")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
