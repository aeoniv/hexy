extends "res://tests/integration/test_wiring_mesh.gd"
## (gd6, build 744) PLACE MEMORY: "whoever is near at this place -> shot". The loc card carries
## the WHO chips (none picked: any Hexy), "save here" + shot saves at once; the Fold leaving
## and coming back inside the circle is asked once; a yes runs Share's shot door: a take on
## both phones. And at boot no chat line says "six lines are absent" or "reward is lowest".
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const SenseCard = preload("res://ui/sense_card.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const Trigger = preload("res://scripts/integration/model/trigger.gd")
const IxCap = preload("res://scripts/logic/senses/adapters/ixcap_adapter.gd")
const TogetherScript = preload("res://scripts/integration/together.gd")
const HERE: Dictionary = {"lat": 38.7223, "lon": -9.1393}

class FakeCap:
	extends RefCounted
	signal cap_ready()
	signal cap_started(path: String, t_first_ns: int)
	signal cap_done(path: String, bytes: int, duration_ms: int, t_first_ns: int)
	signal cap_exported(take: String, where: String)
	signal cap_frame_exported(sid: String, path: String, presentation_ms: int, ok: bool)
	signal cap_fault(why: String)
	var rolling: bool = false
	var permission: bool = true
	var path: String = ""
	var first_ns: int = 0
	var now: Callable
	var dir: String
	var tag: String = ""
	var frames: Dictionary = {}
	var pending_finish: bool = false
	var pending_export: Dictionary = {}
	var order: Array = []
	var stop_at: int = -1
	var tick_no: int = 0
	func plugin_version() -> String: return "ixcap/7"
	func available() -> bool: return true
	func has_permission() -> bool: return permission
	func recording() -> bool: return rolling
	func prepare_lens(_lens: String) -> void: cap_ready.emit()
	func record(sid: String) -> void:
		rolling = true
		path = dir.path_join(sid + ".mp4")
		var bytes := PackedByteArray()
		while bytes.size() < 2048:
			bytes.append_array((tag + " " + sid + " real capture fixture ").to_utf8_buffer())
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_buffer(bytes.slice(0, 2048))
		file.close()
		first_ns = int(now.call()) * 1000000
		cap_started.emit(path, first_ns)
	func stop_record() -> void:
		if not rolling: return
		rolling = false
		pending_finish = true
		stop_at = tick_no
		order.append("stop")
	func release() -> void: order.append("release")
	func tick() -> void:
		tick_no += 1
		if pending_finish:
			pending_finish = false
			order.append("finalize")
			cap_done.emit(path, 2048, 3000, first_ns)
		elif not pending_export.is_empty():
			var request: Dictionary = pending_export
			pending_export = {}
			var image := _representative_image()
			var target: String = String(request.path)
			var quality: float = 0.9
			while quality >= 0.3:
				image.save_jpg(target, quality)
				if FileAccess.get_file_as_bytes(target).size() <= 48 * 1024: break
				quality -= 0.1
			frames[String(request.sid)] = target
			order.append("frame")
			cap_frame_exported.emit(String(request.sid), target, int(request.at_ms), FileAccess.file_exists(target))
	func take_dir() -> String: return dir
	func export_take(_sid: String, _target: String) -> void: pass
	func export_frame(sid: String, at_ms: int, target: String) -> bool:
		if not FileAccess.file_exists(dir.path_join(sid + ".mp4")) or at_ms < 0:
			return false
		order.append("export")
		pending_export = {"sid": sid, "at_ms": at_ms, "path": target}
		return true
	func _representative_image() -> Image:
		var image := Image.create(320, 240, false, Image.FORMAT_RGB8)
		var rng := RandomNumberGenerator.new()
		rng.seed = 12031 if tag == "a" else 93017
		for y in range(240):
			for x in range(320):
				image.set_pixel(x, y, Color(rng.randf(), rng.randf(), rng.randf()))
		return image


func _drops(m: Object, has: String) -> Array:
	return m._said.filter(func(d: Variant) -> bool: return d is Dictionary and String((d as Dictionary).get("text", "")).contains(has) and not bool((d as Dictionary).get("done", false)))


func _texts(m: Object) -> Array:
	return m._said.map(func(d: Dictionary) -> String: return String(d.get("text", "")))


var caps: Array = []


func _pump(n: int, models: Array) -> void:
	for i in n:
		beat(1)
		for c: Object in caps:
			c.tick()
		for pair: Array in models:
			pair[0].update(pair[1].last_tick, clock.ticks_ms())


func run_case() -> void:
	# the toy pack for the two that only meet (the runner's 120 s); the strangers below keep
	# the FlyWire brain: their adverts ride the heartbeat, which carries the Body it publishes
	var a = new_ring(0, true, "res://tests/golden/ffbrain-toy-pack")
	var b = new_ring(1, true, "res://tests/golden/ffbrain-toy-pack")
	var ma = ScreenModel.new()
	ma.ring = a
	var mb = ScreenModel.new()
	mb.ring = b
	var models: Array = [[ma, a], [mb, b]]
	_pump(4, models)
	# boot: the lowest line's words are never a chat line
	var boot: Array = _texts(ma) + _texts(mb) + Array(ma.printed) + Array(mb.printed)
	check(not boot.any(func(t: String) -> bool: return t.contains("six lines are absent") or t.contains("is lowest")), "at boot no chat line says 'six lines are absent' or 'reward is lowest' %s" % str(boot.filter(func(t: String) -> bool: return t.contains("lowest") or t.contains("absent"))))
	# a camera on each phone (the stand-in plugin), the vision consent held
	for r: Object in [a, b]:
		var cap := FakeCap.new()
		cap.dir = Scratch.make("place_cap")
		cap.tag = "a" if r == a else "b"
		cap.now = func() -> int: return clock.ticks_ms()
		var door = IxCap.new(cap)
		door.bind_deps(func(_k: String) -> bool: return true, TogetherScript.RoomOffset.new(r.mesh))
		r.together.camera = door
		r.together.moments_dir = Scratch.make("place_moments")
		caps.append(cap)
	a.actions._fix_ll = HERE.duplicate()
	b.actions._fix_ll = {"lat": HERE.lat + 0.0001, "lon": HERE.lon}
	# the loc card: WHO chips, save here, then shot
	ma.go(4, clock.ticks_ms())
	ma.turn_until_ms = 0
	ma.face_tap({"do": "sense", "sense": "loc"}, clock.ticks_ms())
	var card = SenseCard.new()
	root.add_child(card)
	card.size = Vector2(400, 890)
	card.show_card(ma.sense_card_view(), 1.0)
	var does: Array = card.hits.map(func(h: Dictionary) -> String: return String(h.action.get("do", "")) + ":" + String(h.action.get("kind", h.action.get("key", ""))))
	# (build 748) one sentence, three rows: WHERE (a reading), WHO (chips), THEN (chips)
	var words: Array = card.items.filter(func(it): return it.type == "text").map(func(it): return String(it.text))
	var y_of: Callable = func(word: String) -> float:
		for it in card.items:
			if it.type == "text" and String(it.text) == word:
				return (it.rect as Rect2).position.y
		return -1.0
	check(does.has("social_who:any") and does.has("social_who:peer") and not does.has("social_where:") and not words.has("save here"), "the loc card: WHO chips, no save-here button %s" % str(does))
	# (build 763, the owner's layout) 1 When I am here · 50 m / 2 with any Hexy / 3 Hexy <act>
	check(words.has("am here · 50 m") and float(y_of.call("When I")) >= 0.0 and float(y_of.call("When I")) < float(y_of.call("2")) and float(y_of.call("2")) < float(y_of.call("Hexy")),
		"steps top to bottom: 1 When I am here · 50 m, 2 with whom, 3 Hexy (%s)" % str([y_of.call("When I"), y_of.call("2"), y_of.call("Hexy")]))
	ProofScript.tail.clear()
	var shot_hit: Array = card.hits.filter(func(h: Dictionary) -> bool: return String(h.action.get("do", "")) == "rule_then" and String(h.action.get("key", "")) == "shot")
	ma.face_tap(card.hit_at((shot_hit[0].rect as Rect2).get_center()), clock.ticks_ms())
	var saves: Array = ProofScript.tail.filter(func(l: String) -> bool: return l.begins_with("hexy proof: skill_save"))
	check(saves.size() == 1 and String(saves[0]).contains("who=any:") and String(saves[0]).contains("where=38.72230,-9.13930 r=50") and String(saves[0]).ends_with("then=shot level=1"),
		"save here + shot, no WHO picked: skill_save who=any where=lat,lon r=50 then=shot %s" % str(saves))
	check(_texts(ma).has("here → shot · L1"), "the line: 'here → shot · L1' %s" % str(_texts(ma).slice(-3)))
	# (build 746) a WHO tapped on the same open card updates that one skill, its place kept
	ProofScript.tail.clear()
	card.show_card(ma.sense_card_view(), 1.0)
	var peer_hit: Array = card.hits.filter(func(h: Dictionary) -> bool: return String(h.action.get("do", "")) == "social_who" and String(h.action.get("kind", "")) == "peer")
	ma.face_tap(card.hit_at((peer_hit[0].rect as Rect2).get_center()), clock.ticks_ms())
	var rows: Array = a.actions.social_rows()
	check(rows.size() == 1 and String(rows[0].who.kind) == "peer" and (rows[0].cells as Array).has("loc") and ProofScript.tail.any(func(l: String) -> bool: return l.begins_with("hexy proof: skill_update")),
		"a second WHO on the open loc card updates the one skill, its place kept (%s)" % str(rows.map(func(r: Dictionary) -> String: return "%s %s" % [r.name, str(r.cells)])))
	card.queue_free()
	ma.face_tap({"do": "sense_close"}, clock.ticks_ms())
	# (build 746: the clock card saved when=-) the clock card always saves its time
	ma.face_tap({"do": "sense", "sense": "clock"}, clock.ticks_ms())
	var ccard = SenseCard.new()
	root.add_child(ccard)
	ccard.size = Vector2(400, 890)
	ccard.show_card(ma.sense_card_view(), 1.0)
	ProofScript.tail.clear()
	var cpeer: Array = ccard.hits.filter(func(h: Dictionary) -> bool: return String(h.action.get("do", "")) == "social_who" and String(h.action.get("kind", "")) == "peer")
	ma.face_tap(ccard.hit_at((cpeer[0].rect as Rect2).get_center()), clock.ticks_ms())
	ccard.show_card(ma.sense_card_view(), 1.0)
	var crhythm: Array = ccard.hits.filter(func(h: Dictionary) -> bool: return String(h.action.get("do", "")) == "rule_then" and String(h.action.get("key", "")) == "rhythm")
	ma.face_tap(ccard.hit_at((crhythm[0].rect as Rect2).get_center()), clock.ticks_ms())
	var csave: Array = ProofScript.tail.filter(func(l: String) -> bool: return l.begins_with("hexy proof: skill_save") or l.begins_with("hexy proof: skill_update"))
	# (build 761) the WHO tap saves at once with the clock's default THEN (song) and its time;
	# rhythm then updates the same skill
	var first: String = String(csave[0]) if not csave.is_empty() else ""
	var last: String = String(csave[csave.size() - 1]) if not csave.is_empty() else ""
	check(first.begins_with("hexy proof: skill_save") and first.contains("who=peer:") and not first.contains("when=-") and first.contains("where=-")
		and last.ends_with("then=rhythm level=1"),
		"the clock card with a peer chip, then rhythm: saved with its time (when != -) %s" % str(csave))
	# (build 750: "at 12:43 hi" fired action=rhythm) a new THEN on the open card renames the skill
	ProofScript.tail.clear()
	ccard.show_card(ma.sense_card_view(), 1.0)
	var chi: Array = ccard.hits.filter(func(h: Dictionary) -> bool: return String(h.action.get("do", "")) == "rule_then" and String(h.action.get("key", "")) == "hi")
	ma.face_tap(ccard.hit_at((chi[0].rect as Rect2).get_center()), clock.ticks_ms())
	var timed: Array = a.actions.social_rows().filter(func(r: Dictionary) -> bool: return (r.cells as Array).has("clock"))
	check(timed.size() == 1 and String(timed[0].then) == "hi" and String(timed[0].name).ends_with(" hi") and ProofScript.tail.any(func(l: String) -> bool: return l.begins_with("hexy proof: skill_rename")),
		"the name follows THEN: one clock skill, now '... hi' (%s)" % str(timed.map(func(r: Dictionary) -> String: return String(r.name))))
	ccard.queue_free()
	ma.face_tap({"do": "sense_close"}, clock.ticks_ms())
	# the migration: a bare copy of another skill's WHO + THEN is dropped on load
	var rows_in: Array = [{"name": "any Hexy shot", "who": {"kind": "any", "ids": []}, "then": "shot", "where": null, "when": null, "level": 1},
		{"name": "here shot", "who": {"kind": "any", "ids": []}, "then": "shot", "where": {"lat": 1.0, "lon": 1.0, "r_m": 50.0}, "when": null, "level": 1},
		{"name": "Ana song", "who": {"kind": "peer", "ids": ["p1"]}, "then": "song", "where": null, "when": null, "level": 1}]
	var kept: Array = a.actions.social_dedup(rows_in).map(func(r: Dictionary) -> String: return String(r.name))
	check(kept == ["here shot", "Ana song"], "migration: the bare copy 'any Hexy shot' is dropped, the place skill and an unrelated one stay (%s)" % str(kept))
	# no location: said, never silent
	a.actions._fix_ll = {}
	ProofScript.tail.clear()
	var fail: Dictionary = a.actions.act("social_save", {"who": {"kind": "any", "ids": []}, "then": "song", "where": true})
	check(not bool(fail.get("ok", true)) and ProofScript.tail.any(func(l: String) -> bool: return l.begins_with("hexy proof: skill_save_fail why=no location yet")), "no location: refused with skill_save_fail why=no location yet")
	a.actions._fix_ll = HERE.duplicate()
	# saved with the Fold near: not yet; the Fold leaves and comes back inside the circle
	_pump(3, models)
	check(_drops(ma, "start our shot?").is_empty(), "saved with the Fold near: no ask")
	# the clock card's rhythm (newer, its own condition held too) would win this arrival: put by
	a.actions._social = a.actions._social.filter(func(sk: Dictionary) -> bool: return not (sk.get("when") is Dictionary))
	air.reach(a.mesh.link, b.mesh.link, false)
	for i in 40:
		_pump(1, models)
		if not Trigger.peer_near(ma):
			break
	check(not Trigger.peer_near(ma), "the Fold leaves")
	air.reach(a.mesh.link, b.mesh.link, true)
	for i in 40:
		_pump(1, models)
		if not _drops(ma, "start our shot?").is_empty():
			break
	_pump(2, models)
	var asks: Array = _drops(ma, "is near, start our shot?")
	check(asks.size() == 1 and String(asks[0].text).begins_with("hexy-"), "back inside the circle: 'hexy-.. is near, start our shot?' once (%s)" % str(_texts(ma).slice(-4)))
	ProofScript.tail.clear()
	if not asks.is_empty():
		ma.drop_pressed(String(asks[0].id), "yes", clock.ticks_ms())
	check(ProofScript.tail.any(func(l: String) -> bool: return l.begins_with("hexy proof: skill_door shot peer=")), "the yes taps Share's shot door")
	var joined: bool = false
	for i in 14:
		_pump(1, [[mb, b]])
		var cb: Dictionary = b.together.session.current(b.together.room_now())
		if not joined and String(cb.get("kind", "")) == "shot" and String(cb.get("state", "")) == "offered":
			joined = bool(b.together.join(a.mesh.my_id()).get("ok", false))
	var takes: Array = ProofScript.tail.filter(func(l: String) -> bool: return l.begins_with("hexy proof: shot_take bytes="))
	check(joined and takes.size() >= 2, "the shot: a take on both phones %s" % str(ProofScript.tail.filter(func(l: String) -> bool: return l.contains("shot_"))))
	# (build 752) the Fold is known now (a shot taken together is in A22's receipts): two place
	# skills at one place give no stranger line, only a skill's own ask on an arrival
	a.actions._social = []
	b.actions._social = []
	a.actions._fix_ll = HERE.duplicate()
	b.actions._fix_ll = {"lat": HERE.lat + 0.00009, "lon": HERE.lon}
	a.actions._fix["acc_m"] = 15.0
	b.actions._fix["acc_m"] = 15.0
	a.actions._social_matched = {}
	b.actions._social_matched = {}
	a.actions.act("social_save", {"who": {"kind": "any", "ids": []}, "then": "shot", "where": true})
	b.actions.act("social_save", {"who": {"kind": "any", "ids": []}, "then": "shot", "where": true})
	ProofScript.tail.clear()
	_pump(6, models)
	check(not ProofScript.tail.any(func(l: String) -> bool: return l.begins_with("hexy proof: stranger_match")) and _drops(ma, "say hi?").is_empty(),
		"a known Hexy at my place: no stranger line")
	# STRANGERS AT ONE PLACE: two phones new to each other, each a loc -> shot skill 10 m apart,
	# fixes good to 15 m: each hears the other's advert match its own, says it once, a yes says hi
	var c = new_ring(2, true)
	var d = new_ring(3, true)
	var mc = ScreenModel.new()
	mc.ring = c
	var md = ScreenModel.new()
	md.ring = d
	air.reach(a.mesh.link, c.mesh.link, false)
	air.reach(a.mesh.link, d.mesh.link, false)
	air.reach(b.mesh.link, c.mesh.link, false)
	air.reach(b.mesh.link, d.mesh.link, false)
	air.reach(c.mesh.link, d.mesh.link, true)
	var models2: Array = [[mc, c], [md, d]]
	_pump(5, models2)
	c.actions._fix_ll = HERE.duplicate()
	d.actions._fix_ll = {"lat": HERE.lat + 0.00009, "lon": HERE.lon}
	c.actions._fix["acc_m"] = 15.0
	d.actions._fix["acc_m"] = 15.0
	check(bool(c.actions.act("social_save", {"who": {"kind": "any", "ids": []}, "then": "shot", "where": true}).get("ok", false))
		and bool(d.actions.act("social_save", {"who": {"kind": "any", "ids": []}, "then": "shot", "where": true}).get("ok", false)), "two phones new to each other save loc -> shot, 10 m apart")
	ProofScript.tail.clear()
	_pump(6, models2)
	var matched: Array = ProofScript.tail.filter(func(l: String) -> bool: return l.begins_with("hexy proof: stranger_match"))
	check(matched.size() == 2, "stranger_match on each phone %s" % str(matched))
	var la: Array = _drops(mc, "also takes a shot, say hi?")
	var lb: Array = _drops(md, "also takes a shot, say hi?")
	check(la.size() == 1 and lb.size() == 1, "both phones show '... also takes a shot, say hi?' once (%s / %s)" % [str(la.map(func(x): return x.text)), str(lb.map(func(x): return x.text))])
	check(_drops(mc, "start our").is_empty() and _drops(md, "start our").is_empty(), "one line per arrival: no skill ask beside the stranger line")
	ProofScript.tail.clear()
	if not la.is_empty():
		mc.drop_pressed(String(la[0].id), "yes", clock.ticks_ms())
	if not lb.is_empty():
		md.drop_pressed(String(lb[0].id), "yes", clock.ticks_ms())
	_pump(2, models2)
	var his: Array = ProofScript.tail.filter(func(l: String) -> bool: return l.begins_with("hexy proof: chat_send") and l.ends_with(" hi"))
	check(his.size() >= 2, "a yes on each phone says hi on both %s" % str(ProofScript.tail.filter(func(l: String) -> bool: return l.contains("chat_"))))
	# (build 752) THE FADE on the wall clock: 7 days with no yes drops a level, at 0 the skill is
	# forgotten; a yes starts the count again
	var wall: int = Clock.the().wall_ms()
	var day: int = 86400000
	a.actions._social = [{"name": "old shot", "who": {"kind": "any", "ids": [], "names": []}, "then": "shot", "hand": "", "where": null, "when": null,
		"level": 2, "yes": [], "yes_n": 3, "no_n": 0, "days": [], "saved_ms": wall - 8 * day, "last_yes_ms": wall - 7 * day - 1000, "fade_ms": wall - 7 * day - 1000}]
	ProofScript.tail.clear()
	a.actions._social_step({}, false)
	check(ProofScript.tail.any(func(l: String) -> bool: return l.begins_with("hexy proof: skill_fade old shot L2→L1")) and int(a.actions._social[0].level) == 1, "7 days with no yes: skill_fade L2 -> L1")
	clock.advance_ms(7 * day)
	ProofScript.tail.clear()
	a.actions._social_step({}, false)
	check(ProofScript.tail.any(func(l: String) -> bool: return l.begins_with("hexy proof: skill_forget old shot")) and a.actions.social_rows().is_empty(), "7 more days: skill_forget, gone from the cells")
	a.actions._social[0]["level"] = 1
	a.actions._social[0]["fade_ms"] = Clock.the().wall_ms() - 6 * day
	a.actions._social_answer({"name": "old shot", "yes": true})
	clock.advance_ms(6 * day)
	ProofScript.tail.clear()
	a.actions._social_step({}, false)
	check(int(a.actions._social[0].level) >= 1 and not ProofScript.tail.any(func(l: String) -> bool: return l.contains("skill_fade")), "a yes starts the count again: 6 days after it, no fade")
	# (build 748: an L3 song with no condition won over clock -> rhythm inside its window) the
	# skill whose own condition holds now is asked first
	var minute: int = int(Clock.the().local_seconds_of_day() / 60)
	a.actions._social = [
		{"name": "song L3", "who": {"kind": "any", "ids": [], "names": []}, "then": "song", "hand": "", "where": null, "when": null, "level": 3, "yes": [], "yes_n": 9, "no_n": 0, "days": [], "saved_ms": Clock.the().wall_ms(), "last_yes_ms": Clock.the().wall_ms(), "fade_ms": Clock.the().wall_ms()},
		{"name": "now rhythm", "who": {"kind": "any", "ids": [], "names": []}, "then": "rhythm", "hand": "", "where": null, "when": {"min": float(minute), "win_min": 15.0}, "level": 1, "yes": [], "yes_n": 0, "no_n": 0, "days": [], "saved_ms": 0, "last_yes_ms": Clock.the().wall_ms(), "fade_ms": Clock.the().wall_ms()}]
	a.actions._social_asked = {}
	var before: int = a.actions._social_asks.size()
	a.actions._social_step({}, true)
	var new_asks: Array = a.actions._social_asks.slice(before)
	check(new_asks.size() == 1 and String(new_asks[0].then) == "rhythm", "an L3 song with no condition and clock -> rhythm inside its window: one ask, for rhythm (%s)" % str(new_asks.map(func(x: Dictionary) -> String: return String(x.then))))
