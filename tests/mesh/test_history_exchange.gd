extends "res://tests/integration/test_wiring_mesh.gd"
## (hx1; B6/B8) Two stand-in Hexys (two real rings over the signed test air):
## each sends its history card once per hour of link, after the wallet's
## entries; received cards kept seven days per Hexy, oldest dropped; the tick
## carries peer_histories; a malformed card is dropped, one log line, no chat.
const Card = preload("res://scripts/logic/journal/history_card.gd")
const Forecast = preload("res://scripts/logic/q6/oracle_forecast.gd")


func run_case() -> void:
	var a = new_ring(0)
	var b = new_ring(1)
	var heard: Array = []
	b.mesh.history_heard.connect(func(id: String, items: Array) -> void:
		for it: Variant in items:
			if Card.is_card(it):
				heard.append([id, it]))
	# A ring with no brain levels records no hour: give a held hour, as a feed would.
	var t0: int = a.actions._local_hour_now()
	a.history.record([0.9, 0.1, 0.6, 0.0, 0.5, 0.2], t0 / 24, t0 % 24)
	beat(4)
	var a_id: String = a.mesh.my_id()
	var b_id: String = b.mesh.my_id()
	check(b.last_tick.peers is Array and b.last_tick.peers.size() == 1 and b.last_tick.peers[0].linked, "the two Hexys are linked directly")
	check(heard.size() == 1 and heard[0][0] == a_id and heard[0][1].hexy == a_id, "one card from the other Hexy on linking")
	var now_t: int = a.actions._hour_now()
	var lt: int = a.actions._local_hour_now()
	var levels: Array = a.history.levels_at(lt / 24, lt % 24)
	check(not levels.is_empty() and heard[0][1].figures[22] == null and heard[0][1].figures[23] == Forecast.figure(levels), "the card carries this hour's figure")
	check(heard[0][1].periods.figures.size() == 12, "and the day's periods")
	check(b.actions.peer_histories.cards(a_id).size() == 1 and a.actions.peer_histories.cards(b_id).size() == 1,
		"each Hexy keeps the other's card")
	beat()
	var pv: Variant = b.last_tick.peer_histories
	check(pv is Dictionary and pv.count == 1 and pv.peers[0].hexy == a_id and pv.peers[0].figure == heard[0][1].figures[23],
		"the tick carries the count and the latest figure per Hexy")
	beat(5)
	check(heard.size() == 1, "no second card in the same hour")
	clock.advance_ms(3_600_000)
	beat(2)
	check(heard.size() == 2 and int(heard[1][1].t) == now_t + 1, "one more card the next hour")
	check(b.actions.peer_histories.cards(a_id).size() == 2, "kept per hour")
	# A malformed card: dropped, nothing kept, no chat line.
	var before: Array = b.actions.peer_histories.cards(a_id)
	var bad: Dictionary = heard[1][1].duplicate(true)
	bad.figures[0] = 99
	b.actions._history_heard(a_id, [bad])
	var forged: Dictionary = heard[1][1].duplicate(true)
	forged.hexy = "someone-else"
	b.actions._history_heard(a_id, [forged])
	b.actions._history_heard(a_id, [{"kind": Card.KIND}])
	check(b.actions.peer_histories.cards(a_id) == before and not b.actions.peer_histories.ids().has("someone-else"),
		"malformed or forged cards are dropped")
	# Seven days: an old card goes, oldest first.
	var old: Dictionary = heard[0][1].duplicate(true)
	old.t = int(old.t) - 10
	b.actions.peer_histories.take(old, int(old.t))
	b.actions.peer_histories.flush()
	check(b.actions.peer_histories.cards(a_id).size() == 3, "an older hour kept while within seven days")
	clock.advance_ms((Card.KEEP_HOURS - 9) * 3_600_000)
	beat(2)
	var kept: Array = b.actions.peer_histories.cards(a_id)
	check(kept.size() >= 1 and kept.all(func(c: Dictionary) -> bool: return int(c.t) != int(old.t))
		and kept[0].t >= a.actions._hour_now() - Card.KEEP_HOURS, "past seven days the oldest is dropped")
	check(b.last_tick.peer_histories.count == 1, "the tick still counts the linked Hexy")
	# Unlinked: nothing goes, and a re-link sends again within the hour.
	air.reach(a.mesh.link, b.mesh.link, false)
	beat(3)
	var n: int = heard.size()
	beat(2)
	check(heard.size() == n, "no card without the link")
	air.reach(a.mesh.link, b.mesh.link, true)
	beat(4)
	check(b.last_tick.peers is Array and b.last_tick.peers.size() == 1 and b.last_tick.peers[0].linked, "linked again")
	check(heard.size() == n, "a relink inside the hour sends no card again")
	clock.advance_ms(3_600_000)
	beat(2)
	check(heard.size() == n + 1, "the next hour of link sends one")
