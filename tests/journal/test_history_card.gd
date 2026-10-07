extends SceneTree
## (hx1) The history card's contract and its check (history_card.gd), and the
## received histories' store (peer_histories.gd): seven days, oldest dropped.
const Card = preload("res://scripts/logic/journal/history_card.gd")
const Peers = preload("res://scripts/logic/journal/peer_histories.gd")
const History = preload("res://scripts/logic/journal/lines_history.gd")
const Forecast = preload("res://scripts/logic/q6/oracle_forecast.gd")
const Scratch = preload("res://tests/support/scratch.gd")
var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	failed = failed or not ok


func _initialize() -> void:
	var dir: String = Scratch.make("history_card")
	var h = History.new(dir.path_join("lines.json"), false)
	var day: int = 20000
	var now_t: int = day * 24 + 10
	for hour in [3, 4, 9, 10]:
		h.record([0.9, 0.1, 0.6, 0.0, 0.5, 0.2], day, hour)
	var lived: Array = []
	for k in 12:
		lived.append({"figure": 21, "lines": []} if k < 5 else null)
	var card: Dictionary = Card.make("alpha", now_t, h, {"day": day, "present": 5, "lived": lived})
	var fig: int = Forecast.figure([0.9, 0.1, 0.6, 0.0, 0.5, 0.2])
	check(card.kind == Card.KIND and card.v == 1 and card.hexy == "alpha" and card.t == now_t, "a card names its kind, version, Hexy and hour")
	check(card.figures.size() == 24 and card.figures[23] == fig and card.figures[22] == fig and card.figures[18] == null and card.figures[16] == fig
		and card.figures[17] == fig, "24 hourly figures, oldest first, a hole stays null")
	check(card.periods.day == day and card.periods.figures.size() == 12 and card.periods.figures[4] == 21
		and card.periods.figures[5] == null, "the day's twelve periods as figures")
	check(Card.check(card, "alpha", now_t) == "", "a made card holds")
	var wire: Dictionary = JSON.parse_string(JSON.stringify(card))
	check(Card.check(wire, "alpha", now_t) == "" and Card.clean(wire) == card, "it survives JSON and comes back whole")
	check(JSON.stringify(card).to_utf8_buffer().size() <= Card.MAX_BYTES, "a full card is under the size bound")
	check(Card.make("", now_t, h, {}).is_empty(), "no id, no card")
	# The check, case by case.
	check(Card.check(card, "bravo", now_t) != "", "an id not the signer's is refused")
	check(Card.check(card, "", now_t) != "", "an unsigned card is refused")
	var bad: Dictionary = card.duplicate(true); bad.figures[0] = 64
	check(Card.check(bad, "alpha", now_t) != "", "a figure over 6 bits is refused")
	bad = card.duplicate(true); bad.figures[1] = 2.5
	check(Card.check(bad, "alpha", now_t) != "", "a figure not whole is refused")
	bad = card.duplicate(true); bad.figures.pop_back()
	check(Card.check(bad, "alpha", now_t) != "", "23 hours is refused")
	bad = card.duplicate(true); bad.periods.figures.append(1)
	check(Card.check(bad, "alpha", now_t) != "", "13 periods is refused")
	bad = card.duplicate(true); bad["pad"] = "x".repeat(2000)
	check(Card.check(bad, "alpha", now_t) == "too big", "an oversized card is refused")
	bad = card.duplicate(true); bad["extra"] = 1
	check(Card.check(bad, "alpha", now_t) != "", "an unknown key is refused")
	check(Card.check(card, "alpha", now_t + Card.KEEP_HOURS + 1) != "", "a card older than seven days is refused")
	check(Card.check(card, "alpha", now_t - 2) != "", "a card two hours ahead is refused")
	bad = card.duplicate(true); bad.kind = History.KIND
	check(Card.check(bad, "alpha", now_t) != "" and not Card.is_card(bad), "the rows' kind is not a card")
	check(Card.check([], "alpha", now_t) != "" and Card.check(null, "alpha", now_t) != "", "not a dictionary is refused")
	# A phone one zone east: its card is stamped in UTC, its rows read locally.
	var east: Dictionary = Card.make("east", now_t, h, {}, now_t + 1)
	check(east.t == now_t and Card.check(east, "east", now_t) == "" and east.figures[22] == fig and east.figures[23] == null,
		"a card from a phone a zone east is accepted (UTC hour), its rows read at its local hours")
	# The store: per Hexy, on disk, seven days.
	var path: String = dir.path_join("peers.json")
	var s = Peers.new(path)
	check(s.view(now_t) == {"count": 0, "peers": []} and not s.dirty(), "an empty store has no peers")
	var old: Dictionary = card.duplicate(true); old.t = now_t - Card.KEEP_HOURS
	check(s.take(old, now_t) and s.take(card, now_t) and s.flush(), "two hours of one Hexy kept")
	var stamp: String = FileAccess.get_file_as_string(path)
	s.take(JSON.parse_string(JSON.stringify(card)), now_t)
	check(not s.dirty() and s.flush() and FileAccess.get_file_as_string(path) == stamp, "a replayed card in the same hour costs no write")
	var other: Dictionary = card.duplicate(true); other.hexy = "bravo"; other.figures[23] = null
	s.take(other, now_t)
	var v: Dictionary = s.view(now_t)
	s.flush()
	check(v.count == 2 and v.peers[0].hexy == "alpha" and v.peers[0].figure == fig and v.peers[0].t == now_t
		and v.peers[1].hexy == "bravo" and v.peers[1].figure == null, "the view: count and each Hexy's latest figure")
	var again = Peers.new(path)
	check(again.cards("alpha").size() == 2 and again.cards("bravo") == [other] and again.heard_at("alpha") == now_t, "the store survives a reload")
	v = again.view(now_t + 1)
	again.flush()
	check(again.cards("alpha").size() == 1 and again.cards("alpha")[0].t == now_t and v.count == 2, "an hour later the oldest is dropped")
	check(Peers.new(path).cards("alpha").size() == 1, "and the drop is on disk")
	check(again.view(now_t + 48).count == 0 and again.ids().size() == 2, "a Hexy last heard two days ago is kept but not in the key")
	check(again.view(now_t + Card.KEEP_HOURS + 1).count == 0 and again.flush() and Peers.new(path).ids().is_empty(), "after seven days nothing is kept")
	# At most 32 Hexys: the least recently heard goes.
	var cap = Peers.new(dir.path_join("cap.json"))
	for i in range(Peers.MAX_PEERS + 1):
		var c: Dictionary = card.duplicate(true); c.hexy = "h%02d" % i
		cap.take(c, now_t + (1 if i == 0 else 0))
	check(cap.ids().size() == Peers.MAX_PEERS and cap.ids().has("h00") and not cap.ids().has("h01"),
		"33 Hexys: the least recently heard is dropped, the cap holds at 32")
	Scratch.remove(dir)
	quit(1 if failed else 0)
