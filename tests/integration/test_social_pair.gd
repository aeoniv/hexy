extends "res://tests/integration/test_wiring_mesh.gd"
## (gd6, owner GO 2026-10-29) a social skill between two real rings over the signed air:
## WHO = that peer saved, the peer near, Hexy asks "<name> is near, start our rhythm?",
## a yes starts the shared act on both phones; alone, nothing is asked; a stranger's
## matching advert is said once per day.
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Social = preload("res://scripts/logic/journal/social_skill.gd")
const SenseCard = preload("res://ui/sense_card.gd")
const Trigger = preload("res://scripts/integration/model/trigger.gd")
const SongStore = preload("res://scripts/logic/journal/song_store.gd")


## The phone's speaker (a headless run has none): plays when asked.
class Player:
	extends "res://scripts/integration/song_player.gd"
	var on: bool = false
	func play_from(_ms: float) -> bool:
		if _stream == null:
			return false
		on = true
		return true
	func playing() -> bool:
		return on
	func stop() -> void:
		on = false


## A phone's music picker that opens and never answers.
class SilentPicker:
	extends Object
	signal audio_picked(path: String, name: String, size_bytes: int)
	signal audio_pick_failed(reason: String)
	func pick_audio() -> void:
		pass
const ProofScript = preload("res://scripts/logic/floor/proof.gd")

func _drops(m: Object, text_has: String) -> Array:
	return m._said.filter(func(d: Variant) -> bool: return d is Dictionary and String((d as Dictionary).get("text", "")).contains(text_has) and not bool((d as Dictionary).get("done", false)))


func _said_line(m: Object, has: String) -> String:
	for d: Variant in m._said:
		if d is Dictionary and String((d as Dictionary).get("text", "")).contains(has):
			return String((d as Dictionary).text)
	return ""


func run_case() -> void:
	# the song door writes the baked song into the profile's songs folder: left as it was found
	var songs_before: PackedStringArray = DirAccess.get_files_at("user://songs") if DirAccess.dir_exists_absolute("user://songs") else PackedStringArray()
	_run_case()
	if DirAccess.dir_exists_absolute("user://songs"):
		for f: String in DirAccess.get_files_at("user://songs"):
			if not songs_before.has(f):
				DirAccess.remove_absolute("user://songs".path_join(f))


func _run_case() -> void:
	# the toy pack: the same character on a small brain (nothing here reads the fly's numbers;
	# the FlyWire brain's 1 s steps made this file run past the runner's 120 s)
	var a = new_ring(0, true, "res://tests/golden/ffbrain-toy-pack")
	var b = new_ring(1, true, "res://tests/golden/ffbrain-toy-pack")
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
	var song_hits: Array = card.hits.filter(func(h: Dictionary) -> bool: return String(h.action.get("do", "")) == "rule_then" and String(h.action.get("key", "")) == "song")
	if not song_hits.is_empty():
		ma.face_tap(card.hit_at((song_hits[0].rect as Rect2).get_center()), clock.ticks_ms())
	check(ProofScript.tail.any(func(l: String) -> bool: return l.begins_with("hexy proof: skill_save who=peer:") and l.ends_with("then=hi level=1")) and ProofScript.tail.any(func(l: String) -> bool: return l.begins_with("hexy proof: skill_update ") and l.ends_with("then=song level=1")), "WHO tapped (saved with the default hi), then song tapped: the same skill updated to song %s" % str(ProofScript.tail))
	check(String(ma.sense_card_view().rule.social_words).begins_with("hexy-") and String(ma.sense_card_view().rule.social_words).ends_with("→ song · L1"), "the card's line names the Hexy: 'hexy-.. → song · L1' (%s)" % str(ma.sense_card_view().rule))
	check(_said_line(ma, "→ song · L1").begins_with("hexy-"), "the chat says it with the name, not 'a Hexy near' (%s)" % _said_line(ma, "→ song · L1"))
	card.queue_free()
	ma.face_tap({"do": "sense_close"}, clock.ticks_ms())
	check(not bool(a.actions.act("social_save", {"who": {"kind": "any", "ids": []}, "then": "quiet"}).get("ok", true)), "THEN quiet is refused: a shared act only")
	# (build 738) saved with the Fold already near: no ask until it leaves and comes back
	for i in 3:
		beat(1)
		ma.update(a.last_tick, clock.ticks_ms())
		mb.update(b.last_tick, clock.ticks_ms())
	check(_drops(ma, "start our song?").is_empty(), "saved with the Fold near: no ask")
	var again: Dictionary = a.actions.act("social_save", {"who": {"kind": "peer", "ids": [b.mesh.my_id()], "names": [String(b.mesh.my_name()) if b.mesh.has_method("my_name") else "Fold"]}, "then": "song", "name": String(a.actions.social_rows()[0].name)})
	check(bool(again.get("ok", false)) and a.actions.social_rows().size() == 1, "a repeat save updates the skill quietly (%s)" % str(again))
	# (build 746: one arrival asked song, shot, shot, rhythm) two more skills for the Fold
	check(bool(a.actions.act("social_save", {"name": "fold shot", "who": {"kind": "peer", "ids": [b.mesh.my_id()], "names": ["Fold"]}, "then": "shot"}).get("ok", false))
		and bool(a.actions.act("social_save", {"name": "fold rhythm", "who": {"kind": "peer", "ids": [b.mesh.my_id()], "names": ["Fold"]}, "then": "rhythm"}).get("ok", false)), "two more skills for the Fold")
	for sk: Dictionary in a.actions._social:
		if String(sk.name) in ["fold shot", "fold rhythm"]:
			sk["saved_ms"] = 0  # older than the song skill: the song is the one asked
	air.reach(a.mesh.link, b.mesh.link, false)
	var gone: bool = false
	for i in 40:
		beat(1)
		ma.update(a.last_tick, clock.ticks_ms())
		if not Trigger.peer_near(ma):
			gone = true
			break
	check(gone, "the Fold leaves")
	air.reach(a.mesh.link, b.mesh.link, true)
	for i in 40:
		beat(1)
		ma.update(a.last_tick, clock.ticks_ms())
		mb.update(b.last_tick, clock.ticks_ms())
		if not _drops(ma, "start our song?").is_empty():
			break
	for i in 3:
		beat(1)
		ma.update(a.last_tick, clock.ticks_ms())
		mb.update(b.last_tick, clock.ticks_ms())
	var asks: Array = _drops(ma, "is near, start our")
	check(asks.size() == 1, "the Fold comes back: ONE ask for its three skills (%s)" % str(ma._said.map(func(d: Dictionary) -> String: return String(d.get("text", "")))))
	asks = _drops(ma, "is near, start our song?")
	check(asks.size() == 1, "of one level the newest is asked: the song (%s)" % str(asks.map(func(d: Dictionary) -> String: return String(d.text))))
	check(_drops(mb, "start our").is_empty(), "the Fold, with no skill for A22, asks nothing")
	var rows: Array = a.last_tick.get("social", [])
	check(rows.size() == 3 and rows.all(func(r: Dictionary) -> bool: return int(r.level) == 1), "the skills are on the cells at level 1")
	ProofScript.tail.clear()
	# (build 740) as on the phones: a music picker that opens and never answers (behind Learn),
	# and the person on Learn, not on Share
	SongStore.native = SilentPicker.new()
	a.together.player = Player.new()
	b.together.player = Player.new()
	check(int(ma.state) == 4, "the person is on Learn, Share is not open")
	if not asks.is_empty():
		ma.drop_pressed(String(asks[0].id), "yes", clock.ticks_ms())
	check(ProofScript.tail.any(func(l: String) -> bool: return l.begins_with("hexy proof: skill_door song peer=")), "the yes taps Share's song door with the Fold picked %s" % str(ProofScript.tail.filter(func(l: String) -> bool: return l.contains("skill_") or l.contains("song"))))
	var baked: String = String(a.together.baked().get("hash", ""))
	var joined: bool = false
	for i in 12:
		beat(1)
		mb.update(b.last_tick, clock.ticks_ms())
		var cb: Dictionary = b.together.session.current(b.together.room_now())
		if not joined and String(cb.get("kind", "")) == "song" and String(cb.get("state", "")) == "offered":
			joined = bool(b.together.join(a.mesh.my_id()).get("ok", false))
	var now_a: Variant = a.together.room_now()
	var now_b: Variant = b.together.room_now()
	var ca: Dictionary = a.together.session.current(now_a)
	var cb2: Dictionary = b.together.session.current(now_b)
	check(baked != "" and String(ca.get("kind", "")) == "song" and String((ca.get("args", {}) as Dictionary).get("track", "")) == baked
		and String((cb2.get("args", {}) as Dictionary).get("track", "")) == baked, "the yes starts the shared song: the baked Eight Steps of Qi on both (%s / %s)" % [str(ca.get("args")), str(cb2.get("args"))])
	check(bool(a.together.session.plays(now_a)) and bool(b.together.session.plays(now_b)), "both phones play it (A22 %s, Fold %s)" % [a.together.session.phase(now_a), b.together.session.phase(now_b)])
	check(not ma.chat_view(clock.ticks_ms()).bubbles.any(func(bb: Dictionary) -> bool: return String(bb.text).contains("hexy_tune")), "never Hexy's tune")
	check(ProofScript.tail.filter(func(l: String) -> bool: return l.begins_with("hexy proof: act_start kind=song")).size() == 1, "one song start for one yes")
	SongStore.native = null
	var seq: Array = ["song_now", "act_start kind=song", "song_offer", "song_join", "song_start"]
	var tail: Array = ProofScript.tail.duplicate()
	check(seq.all(func(k: String) -> bool: return tail.any(func(l: String) -> bool: return l.begins_with("hexy proof: " + k))),
		"the door's own sequence: song_now -> act_start -> song_offer -> song_join -> song_start, both phones playing (%s)" % str(tail.filter(func(l: String) -> bool: return l.contains("song"))))
	# (build 742: the song stopped at ~60 s, why=act_over) the act lasts as long as its track
	var track_ms: float = float(a.together.song_seam().get("length_ms", 0.0))
	var act_a: Dictionary = a.together.session.current(a.together.room_now())
	check(track_ms > 200000.0 and int(act_a.get("end_at", 0)) - int(act_a.get("at", 0)) >= int(track_ms),
		"the song act holds the room for its whole track (%d ms for a %d ms track)" % [int(act_a.get("end_at", 0)) - int(act_a.get("at", 0)), int(track_ms)])
	# the songs' own clock, ticked alone (the rest of the rings is not under test here)
	for k in range(8):
		clock.advance_ms(10000)
		for r: Object in rings: r.together.tick(clock.ticks_ms())
		air.flush()
	check(bool(a.together.session.plays(a.together.room_now())) and bool(b.together.session.plays(b.together.room_now())), "80 s in: both phones still play it")
	check(not ProofScript.tail.any(func(l: String) -> bool: return l.contains("song_stop why=act_over")), "no act_over stop past 60 s")
	# (build 742) the Fold's own song skill fires during the A22's song: it is in it already
	ProofScript.tail.clear()
	var fold_yes: Dictionary = b.together.song_now(a.mesh.my_id())
	check(bool(fold_yes.get("ok", false)) and ProofScript.tail.any(func(l: String) -> bool: return l.begins_with("hexy proof: song_now joined already"))
		and not ProofScript.tail.any(func(l: String) -> bool: return l.begins_with("hexy proof: act_start")), "a second song yes during the song starts nothing and says nothing")
	ProofScript.tail.clear()
	var at_song: int = int(act_a.get("at", 0))
	var guard: int = 0
	while float(a.together.room_now()) < float(at_song) + track_ms + 30000.0 and guard < 200:
		guard += 1
		clock.advance_ms(20000)
		for r: Object in rings: r.together.tick(clock.ticks_ms())
		air.flush()
	var stops: Array = ProofScript.tail.filter(func(l: String) -> bool: return l.begins_with("hexy proof: song_stop why="))
	check(stops.size() == 2 and stops.all(func(l: String) -> bool: return l.contains("why=track_end")), "at the track's end the song stops on both: why=track_end %s" % str(stops))
	check(a.together.session.phase(a.together.room_now()) in ["ended", "idle"], "and the act is over (%s)" % a.together.session.phase(a.together.room_now()))
	# (song_baked is the guest's line when it did not hold the song yet; the two rings here
	# share one profile's songs folder, so the Fold already holds it)
	check(int(a.actions.social_rows()[0].level) == 1, "one yes: still level 1")
	# a stranger's advert that matches: said once per peer per day
	a.actions._fix_ll = {"lat": 38.7223, "lon": -9.1393}
	b.actions._fix_ll = {"lat": 38.72232, "lon": -9.1393}
	check(bool(a.actions.act("social_save", {"name": "here", "who": {"kind": "any", "ids": []}, "then": "song", "where": true}).get("ok", false)), "A22 saves a song skill here")
	check(bool(b.actions.act("social_save", {"name": "spot", "who": {"kind": "any", "ids": []}, "then": "shot", "where": true}).get("ok", false)), "the Fold saves a shot skill 2 m away")
	for i in 6:
		beat(1)
	# (build 752) the Fold is known here (a WHO of A22's skills, a song played together): it is
	# no stranger, so no "also takes a shot, say hi?" line
	var matches: Array = a.last_tick.get("social_matches", [])
	check(matches.is_empty(), "a known Hexy is no stranger: no 'say hi?' line (%s)" % str(matches))
	var mine: Dictionary = Social.make("crew", {"kind": "any", "ids": []}, "song", {"lat": 1.0, "lon": 1.0}, -1, "", clock.ticks_ms(), 0)
	check(Social.matches(mine, Social.parse_advert("song||1.0002,1.0")), "a near Hexy's song at my place matches mine")
