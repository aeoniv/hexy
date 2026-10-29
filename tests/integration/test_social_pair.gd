extends "res://tests/integration/test_wiring_mesh.gd"
## (gd6, owner GO 2026-10-29) a social skill between two real rings over the signed air:
## WHO = that peer saved, the peer near, Hexy asks "<name> is near, start our rhythm?",
## a yes starts the shared act on both phones; alone, nothing is asked; a stranger's
## matching advert is said once per day.
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Social = preload("res://scripts/logic/journal/social_skill.gd")
const SenseCard = preload("res://ui/sense_card.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")

func _drops(m: Object, text_has: String) -> Array:
	return m._said.filter(func(d: Variant) -> bool: return d is Dictionary and String((d as Dictionary).get("text", "")).contains(text_has) and not bool((d as Dictionary).get("done", false)))


func run_case() -> void:
	var a = new_ring(0, true)
	var b = new_ring(1, true)
	var ma = ScreenModel.new()
	ma.ring = a
	var mb = ScreenModel.new()
	mb.ring = b
	beat(4)
	ma.update(a.tick(clock.ticks_ms()), clock.ticks_ms())
	# (build 736) the peer card, as drawn: its WHO chips are the card's handles (real hit
	# rects, hit_at as the cube taps them), and a WHO plus a THEN saves at once
	ma.go(4, clock.ticks_ms())
	ma.turn_until_ms = 0
	ma.face_tap({"do": "sense", "sense": "peer"}, clock.ticks_ms())
	var card = SenseCard.new()
	root.add_child(card)
	card.size = Vector2(400, 890)
	card.show_card(ma.sense_card_view(), 1.0)
	var who_hits: Array = card.hits.filter(func(h: Dictionary) -> bool: return String(h.action.get("do", "")) == "social_who" and String(h.action.get("kind", "")) == "peer")
	check(who_hits.size() == 1, "the card draws one WHO chip for the Hexy near (%s)" % str(card.hits.map(func(h: Dictionary) -> String: return String(h.action.get("do", "")))))
	check(not card.hits.any(func(h: Dictionary) -> bool: return String(h.action.get("do", "")) == "rule_try") and (ma.sense_card_view().dots as Array).is_empty(), "no tries and no dots on the peer card")
	check(not ma.chat_view(clock.ticks_ms()).bubbles.any(func(b: Dictionary) -> bool: return (b.get("chips", []) as Array).any(func(c: Dictionary) -> bool: return String(c.label).begins_with("any Hexy"))), "no WHO chips in the chat")
	ProofScript.tail.clear()
	if not who_hits.is_empty():
		ma.face_tap(card.hit_at((who_hits[0].rect as Rect2).get_center()), clock.ticks_ms())
	card.show_card(ma.sense_card_view(), 1.0)
	var lit: Array = ma.sense_card_view().show.chips.filter(func(c: Dictionary) -> bool: return bool(c.lit))
	check(lit.size() == 1 and String(lit[0].action.get("kind", "")) == "peer", "the picked WHO is lit")
	var song_hits: Array = card.hits.filter(func(h: Dictionary) -> bool: return String(h.action.get("do", "")) == "rule_then" and String(h.action.get("key", "")) == "rhythm")
	if not song_hits.is_empty():
		ma.face_tap(card.hit_at((song_hits[0].rect as Rect2).get_center()), clock.ticks_ms())
	check(ProofScript.tail.any(func(l: String) -> bool: return l.begins_with("hexy proof: skill_save who=peer:") and l.ends_with("then=rhythm level=1")), "WHO tapped, then rhythm tapped: skill_save at once %s" % str(ProofScript.tail.filter(func(l: String) -> bool: return l.contains("skill_save"))))
	check(String(ma.sense_card_view().rule.social_words).ends_with("→ rhythm · L1"), "the card's line: '<who> → rhythm · L1' (%s)" % str(ma.sense_card_view().rule))
	card.queue_free()
	ma.face_tap({"do": "sense_close"}, clock.ticks_ms())
	check(not bool(a.actions.act("social_save", {"who": {"kind": "any", "ids": []}, "then": "quiet"}).get("ok", true)), "THEN quiet is refused: a shared act only")
	for i in 3:
		ma.update(a.tick(clock.ticks_ms()), clock.ticks_ms())
		mb.update(b.tick(clock.ticks_ms()), clock.ticks_ms())
	var asks: Array = _drops(ma, "is near, start our rhythm?")
	check(asks.size() == 1, "Fold is near: A22 asks once (%s)" % str(ma._said.map(func(d: Dictionary) -> String: return String(d.get("text", "")))))
	check(_drops(mb, "start our").is_empty(), "the Fold, with no skill for A22, asks nothing")
	var rows: Array = a.last_tick.get("social", [])
	check(rows.size() == 1 and int(rows[0].level) == 1, "the skill is on the cells at level 1")
	if not asks.is_empty():
		ma.drop_pressed(String(asks[0].id), "yes", clock.ticks_ms())
	beat(2)
	var ta: Dictionary = a.tick(clock.ticks_ms()).get("together", {})
	var tb: Dictionary = b.tick(clock.ticks_ms()).get("together", {})
	check(String(ta.get("kind", "")) == "rhythm" and String(tb.get("kind", "")) == "rhythm", "the yes starts the shared rhythm on both phones (%s / %s)" % [str(ta.get("kind")), str(tb.get("kind"))])
	check(int(a.actions.social_rows()[0].level) == 1, "one yes: still level 1")
	# a stranger's advert that matches: said once per peer per day
	a.actions._fix_ll = {"lat": 38.7223, "lon": -9.1393}
	b.actions._fix_ll = {"lat": 38.72232, "lon": -9.1393}
	check(bool(a.actions.act("social_save", {"name": "here", "who": {"kind": "any", "ids": []}, "then": "song", "where": true}).get("ok", false)), "A22 saves a song skill here")
	check(bool(b.actions.act("social_save", {"name": "spot", "who": {"kind": "any", "ids": []}, "then": "shot", "where": true}).get("ok", false)), "the Fold saves a shot skill 2 m away")
	for i in 6:
		beat(1)
	var matches: Array = a.last_tick.get("social_matches", [])
	check(matches.size() == 1 and String(matches[0].text).contains("also takes a shot, say hi?"), "A22 hears the Fold also takes a shot here, once (%s)" % str(matches))
	beat(4)
	check((a.last_tick.get("social_matches", []) as Array).size() == 1, "said once per peer per day")
	var mine: Dictionary = Social.make("crew", {"kind": "any", "ids": []}, "song", {"lat": 1.0, "lon": 1.0}, -1, "", clock.ticks_ms(), 0)
	check(Social.matches(mine, Social.parse_advert("song||1.0002,1.0")), "a near Hexy's song at my place matches mine")
