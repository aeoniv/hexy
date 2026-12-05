extends SceneTree
## (f1) The phone harness taps the printed, rounded coordinates. Exercise
## turns, blips, cards, raised chat and scrolling through the real controls.
const Model = preload("res://scripts/integration/screen_model.gd")
const ShareModel = preload("res://scripts/integration/model/share.gd")
const ConnectModel = preload("res://scripts/integration/model/connect.gd")
const Screen = preload("res://ui/screen.gd")
const HitTable = preload("res://ui/hit_table.gd")
const HexGrid = preload("res://ui/hex_grid.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Air = preload("res://tests/mesh/support/air.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")
const MeshScript = preload("res://scripts/logic/mesh/mesh.gd")
const BodyRead = preload("res://scripts/logic/senses/body_read.gd")
const BodyFixtures = preload("res://tests/senses/test_body_read.gd")
var failed: bool = false
var clock = Clock.fake(100000)
var m = Model.new()
var s: Control


func _initialize() -> void:
	Clock.use(clock)
	_run.call_deferred()


func _run() -> void:
	m.ring = Fakes.FakeBackend.new()
	check(HitTable.handle_id({"do": "to", "id": "abcdef0123456789"}) == "to_abcdef01"
		and HitTable.handle_id({"do": "activity_door", "act": "rhythm"}) == "door_rhythm"
		and HitTable.handle_id({"do": "join_offer"}) == "join_offer", "Share rhythm has stable phone handles")
	m.update(Fakes.nothing(), Clock.now_ms())
	s = Screen.new()
	root.add_child(s)
	s.set_anchors_preset(Control.PRESET_TOP_LEFT)
	s.size = Vector2(412, 840)
	s.bind(m)
	var first: PackedStringArray = _lines()
	_centres("rest")
	check(s.print_hits(Clock.now_ms()).is_empty(), "rest does not repeat the table")
	# A real cube quarter: no intermediate table, then Reflect on completion.
	s.cube.cube3d.turn("up", Clock.now_ms())
	check(s.print_hits(Clock.now_ms()).is_empty(), "a turning cube prints no intermediate handles")
	clock.advance_ms(1000)
	s.cube.cube_step(Clock.now_ms())
	s.animate(Clock.now_ms())
	check(m.state == 7 and _lines() != first and s._hit_hash == hash("\n".join(_lines())), "the settled turn publishes Reflect")
	var handles: Array = _handles()
	# (b205c, mock v7) the journey wheel: the 12 phases (the organ clock's two-hour windows), the
	# three layer rings, the cast in the middle, the step's tasks on the ring and the eight seats
	check(handles.filter(func(h): return h.begins_with("rf7_phase_")).size() == 12, "Reflect reports the 12 phases of the organ clock")
	check(handles.filter(func(h): return h.begins_with("rf7_layer_")).size() == 3, "Reflect reports the three layer rings")
	_centres("reflect")
	check(handles.filter(func(h): return h.begins_with("seat_")).size() == 8, "all eight inner seats have reachable centres")
	var filled: Dictionary = Fakes.nothing()
	filled["X"] = 3
	filled["hour"] = {"bits": 37}
	m.update(filled, Clock.now_ms())
	for phone in [Vector2(360, 740), Vector2(720, 1605)]:
		s.size = phone
		s.refresh(Clock.now_ms())
		check(_handles().has("rf_line") and _handles().has("rf7_layer_codon") and _handles().has("ring_task:3"), "Reflect reports the cast, the layers and the step's task cell")
		_centres("populated Reflect %s" % str(phone))
	s.size = Vector2(412, 840)
	m.update(Fakes.nothing(), Clock.now_ms())
	# The model turn path also publishes on animation completion, without a tick.
	m.go(5, Clock.now_ms())
	s.refresh(Clock.now_ms())
	var during: int = s._hit_hash
	clock.advance_ms(1000)
	s.animate(Clock.now_ms())
	check(s._hit_hash != during and s._hit_hash == hash("\n".join(_lines())), "model turn publishes when its animation settles")
	var key_dir: String = Keys.isolate("hit_table")
	var air = Air.new()
	air.auto = false
	var receiver = MeshScript.new()
	receiver.link = air.link()
	receiver.key = Keys.key(0)
	receiver.link_after_ms = 0
	var sender = MeshScript.new()
	sender.link = air.link()
	sender.key = Keys.key(1)
	check(receiver.start("receiver").ok and sender.start("test peer").ok, "two signed peers start")
	air.flush()
	sender.pump(Clock.now_ms(), 3)
	air.flush()
	receiver.pump(Clock.now_ms(), 2)
	var peer_id: String = sender.my_id()
	var peers: Array = receiver.peers()
	check(peers.size() == 1 and peers[0].id == peer_id and peers[0].last_seen_ms is int and peers[0].linked, "the new peer has a heard FIGURE advert")
	var tk: Dictionary = Fakes.nothing()
	tk["mesh"] = {"state": "on", "allow": false}
	tk["peers"] = peers
	# Reflect reads the signed figure already on the peer row, at both phone sizes.
	tk["X"] = 2
	tk["cast"] = {"from": 2, "figure": 22, "moving": 20, "made": 1}
	m.update(tk, Clock.now_ms())
	m.go(7, Clock.now_ms())
	clock.advance_ms(1000)
	s.animate(Clock.now_ms())
	for phone in [Vector2(1080, 2408), Vector2(1812, 2176)]:
		s.size = phone
		s.refresh(Clock.now_ms())
		for wanted: String in ["rf_line", "rf7_phase_1", "ring_task:3"]:
			check(_handles().has(wanted), "Reflect %s publishes %s" % [str(phone), wanted])
		_centres("Reflect act %s" % str(phone))
	s.size = Vector2(412, 840)
	m.go(5, Clock.now_ms())
	clock.advance_ms(1000)
	s.animate(Clock.now_ms())
	tk.erase("cast")
	var before: int = s._hit_hash
	m.update(tk, Clock.now_ms())
	s.refresh(Clock.now_ms())
	check(s._hit_hash != before and _handles().has("blip_" + peer_id.substr(0, 8)), "a new blip publishes its handle")
	_centres("blip")
	m.face_tap({"do": "peer", "id": peer_id}, Clock.now_ms())
	s.refresh(Clock.now_ms())
	# (gd6 fix, owner 2026-11-17) a touched Hexy's acts are chat chips: the radar keeps its handles and the compatibility's
	check(m.face_view(5)["selected"] == peer_id and _handles().has("blip_" + peer_id.substr(0, 8)) and _handles().has("moon_theirs")
		and not _handles().any(func(h): return String(h).begins_with("card_")), "touching a Hexy keeps the radar's handles; no card cells")
	_centres("card")
	before = s._hit_hash
	m.face_tap({"do": "peer_close"}, Clock.now_ms())
	s.refresh(Clock.now_ms())
	check(m.face_view(5)["selected"] == "", "peer_close lets the Hexy go")
	m.go(6, Clock.now_ms())
	clock.advance_ms(1000)
	s.animate(Clock.now_ms())
	s.refresh(Clock.now_ms())
	check(_handles().has("to_" + peer_id.substr(0, 8)) and _handles().has("ring_pay") and _handles().has("ring_rhythm"), "Share publishes peer, pay and rhythm door handles")
	var share_peer: Dictionary = peers[0].duplicate(true)
	share_peer["skills"] = ["wave"]
	tk["peers"] = [share_peer]
	tk["wallet"] = _wallet(1)
	m.update(tk, Clock.now_ms())
	m.face_tap({"do": "to", "id": peer_id, "name": "test peer", "linked": true}, Clock.now_ms())
	var pay_view: Dictionary = ShareModel.view(m)
	var normalized_peers: Array[Dictionary] = ConnectModel.marks(m.tick.get("peers"))
	check(normalized_peers.size() == 1 and normalized_peers[0].get("skills", []) == ["wave"]
		and String(pay_view.get("selected_peer", "")) == peer_id and pay_view.get("pay_skills", []) == ["wave"],
		"Share reads the selected linked peer's advertised skill")
	m.face_tap({"do": "activity_door", "act": "pay"}, Clock.now_ms())
	s.refresh(Clock.now_ms())
	check(_handles().has("skill_0"), "Share pay picker publishes the advertised skill handle")
	for phone in [Vector2(1080, 2408), Vector2(1812, 2176)]:
		s.size = phone
		s.refresh(Clock.now_ms())
		check(_handles().has("skill_0"), "Share %s publishes the pay skill handle" % str(phone))
		_centres("Share pay picker %s" % str(phone))
	s.size = Vector2(412, 840)
	m.face_tap({"do": "pay_skill", "i": 0}, Clock.now_ms())
	check(m.ring.calls.any(func(c: Array) -> bool: return String(c[0]) == "skill_request" and String(c[1].get("name", "")) == "wave"),
		"choosing an advertised skill asks the linked peer for one-coin confirmation")
	tk["exchange"] = {"peer": peer_id, "name": "wave", "step": "confirm", "done": false, "reason": null, "tx": "", "started_ms": 1}
	m.update(tk, Clock.now_ms())
	for phone in [Vector2(1080, 2408), Vector2(1812, 2176)]:
		s.size = phone
		s.refresh(Clock.now_ms())
		check(_handles().has("exch_confirm") and _handles().has("exch_refuse"), "Share %s publishes confirm and refuse handles" % str(phone))
		_centres("Share pay confirm %s" % str(phone))
	s.size = Vector2(412, 840)
	tk.erase("exchange")
	tk["wallet"] = _wallet(0)
	m.update(tk, Clock.now_ms())
	var actions_before: int = m.ring.calls.size()
	m.face_tap({"do": "activity_door", "act": "pay"}, Clock.now_ms())
	check(String(m.chat_line(Clock.now_ms()).get("text", "")).contains("no coin") and m.ring.calls.size() == actions_before,
		"an empty wallet shows one plain no-coin line and starts no exchange")
	tk["peers"] = peers
	tk.erase("wallet")
	m.update(tk, Clock.now_ms())
	check(HitTable.handle_id({"do": "pay_skill", "i": 3}) == "skill_3", "pay skills have stable skill index handles")
	s.refresh(Clock.now_ms())
	check(_handles().has("ring_pay") and _handles().has("ring_rhythm"), "Share publishes the pay and rhythm door handles")
	for phone in [Vector2(1080, 2408), Vector2(1812, 2176)]:
		s.size = phone
		s.refresh(Clock.now_ms())
		check(_handles().has("to_" + peer_id.substr(0, 8)) and _handles().has("ring_pay") and _handles().has("ring_rhythm"),
			"Share %s publishes peer and activity doors" % str(phone))
		_centres("Share doors %s" % str(phone))
	s.size = Vector2(412, 840)
	s.refresh(Clock.now_ms())
	tk["together"] = {"phase": "offered", "kind": "rhythm", "by": peer_id, "count": null, "go": false,
		"roster": [], "offer": {"by": peer_id, "kind": "rhythm", "act": "a1", "at": 105000}, "results": {}, "why": null}
	m.update(tk, Clock.now_ms())
	s.refresh(Clock.now_ms())
	# (b205c, mock v7) an ask from another phone: yes / no in the chat
	check(_handles().has("chip_yes") and _handles().has("chip_no"), "Share publishes the rhythm join offer handle")
	for phone in [Vector2(1080, 2408), Vector2(1812, 2176)]:
		s.size = phone
		s.refresh(Clock.now_ms())
		var share_handles: Array = _handles()
		for wanted: String in ["to_" + peer_id.substr(0, 8), "chip_yes"]:
			check(share_handles.has(wanted), "Share %s publishes %s" % [str(phone), wanted])
		_centres("Share %s" % str(phone))
	s.size = Vector2(412, 840)
	s.refresh(Clock.now_ms())
	var rhythm_together: Variant = tk.get("together")
	var before_nodes: Variant = tk.get("nodes")
	for phone in [Vector2(1080, 2408), Vector2(1812, 2176)]:
		s.size = phone
		tk["together"] = {"phase": "running", "kind": "song", "by": "self", "song_state": "playing",
			"count": null, "go": false, "roster": [], "offer": null, "results": {}, "why": null}
		tk["nodes"] = [{"id": "self", "me": true}]
		m.update(tk, Clock.now_ms())
		s.refresh(Clock.now_ms())
		check(_handles().has("ring_song") and _handles().has("song_pause"),
			"Share song door and pause handle at %s" % str(phone))
		_centres("song playing %s" % str(phone))
		tk["together"]["song_state"] = "paused"
		m.update(tk, Clock.now_ms())
		s.refresh(Clock.now_ms())
		check(_handles().has("song_resume"), "Share song resume handle at %s" % str(phone))
		_centres("song paused %s" % str(phone))
		tk["together"]["offer"] = {"by": peer_id, "kind": "song", "act": "a2", "at": 105000}
		m.update(tk, Clock.now_ms())
		s.refresh(Clock.now_ms())
		check(_handles().has("chip_yes"), "Share song join handle at %s" % str(phone))
		_centres("song offer %s" % str(phone))
	tk["together"] = rhythm_together
	if before_nodes == null:
		tk.erase("nodes")
	else:
		tk["nodes"] = before_nodes
	m.update(tk, Clock.now_ms())
	s.size = Vector2(412, 840)
	s.refresh(Clock.now_ms())
	var song_together: Variant = tk.get("together")
	tk["together"] = {"phase": "off", "kind": "", "by": "", "count": null, "go": false,
		"roster": [], "offer": null, "results": {}, "why": null, "shot_frames": []}
	m.update(tk, Clock.now_ms())
	m.face_tap({"do": "to", "id": peer_id, "name": "test peer", "linked": true}, Clock.now_ms())
	s.refresh(Clock.now_ms())
	check(_handles().has("ring_shot"), "Share publishes the shot door handle")
	tk["together"] = {"phase": "offered", "kind": "shot", "by": peer_id, "count": null, "go": false,
		"roster": [], "offer": {"by": peer_id, "kind": "shot", "act": "a2", "at": 105000}, "results": {}, "why": null}
	m.update(tk, Clock.now_ms())
	s.refresh(Clock.now_ms())
	check(_handles().has("chip_yes"), "Share publishes the shot join offer handle")
	_centres("shot door and join offer")
	var fixture_dir: String = "user://hit_table_shot"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(fixture_dir))
	var image_a := Image.create(96, 72, false, Image.FORMAT_RGB8)
	var image_b := Image.create(96, 72, false, Image.FORMAT_RGB8)
	image_a.fill(Color(0.2, 0.4, 0.6))
	image_b.fill(Color(0.7, 0.3, 0.1))
	var path_a: String = fixture_dir.path_join("a.jpg")
	var path_b: String = fixture_dir.path_join("b.jpg")
	image_a.save_jpg(path_a, 0.8)
	image_b.save_jpg(path_b, 0.8)
	tk["together"] = {"phase": "running", "kind": "shot", "by": peer_id, "count": null, "go": true,
		"roster": [peer_id], "offer": null, "results": {}, "why": null,
		"shot_frames": [{"id": "aaaaaaaaaaaaaaaa", "path": path_a}, {"id": "bbbbbbbbbbbbbbbb", "path": path_b}]}
	m.update(tk, Clock.now_ms())
	for phone in [Vector2(1080, 2408), Vector2(1812, 2176)]:
		s.size = phone
		s.refresh(Clock.now_ms())
		var face: Control = s.cube.face
		var centre: Vector2 = face.call("_ctr")
		var side: float = float(face.call("side"))
		var radius: float = side * 0.12
		var left: Vector2 = centre + Vector2(-1.25, 0.0) * radius
		var right: Vector2 = centre + Vector2(1.25, 0.0) * radius
		var left_hex: PackedVector2Array = HexGrid.hexagon(left, radius)
		var right_hex: PackedVector2Array = HexGrid.hexagon(right, radius)
		check(String(face.get("_shot_drawn")) != "" and left.distance_to(right) > radius * 2.0,
			"two shot frame hexagons draw separately at %s" % str(phone))
		var left_inside: bool = true
		var right_inside: bool = true
		for point: Vector2 in left_hex:
			left_inside = left_inside and Rect2(Vector2.ZERO, face.size).has_point(point)
		for point: Vector2 in right_hex:
			right_inside = right_inside and Rect2(Vector2.ZERO, face.size).has_point(point)
		check(left_inside and right_inside,
			"shot frame hexagon geometry stays on screen at %s" % str(phone))
	s.size = Vector2(412, 840)
	tk["together"] = song_together
	m.update(tk, Clock.now_ms())
	s.refresh(Clock.now_ms())
	m.go(4, Clock.now_ms())
	clock.advance_ms(1000)
	s.animate(Clock.now_ms())
	s.refresh(Clock.now_ms())
	var learn_tick: Dictionary = tk.duplicate(true)
	learn_tick["learn"] = {"state": "recording", "steps": 1, "senses": ["body"]}
	m.update(learn_tick, Clock.now_ms())
	for phone in [Vector2(1080, 2408), Vector2(1812, 2176)]:
		s.size = phone
		s.refresh(Clock.now_ms())
		var learn_handles: Array = _handles()
		# (gd6, build 151) a recording of the old way: the centre pauses / resumes, the guide's chips pause / resume / finish
		var lc: Array = (m.guide_view().chips as Array).map(func(c): return String(c.label))
		# (b205b, mock v7) the disc is the mirror: pause is the chat's chip handle
		check(lc.has("pause") and lc.has("finish") and learn_handles.has("chip_pause"),
			"Learn %s publishes pause and stop handles" % str(phone))
		_centres("Learn %s" % str(phone))
	learn_tick.learn.state = "paused"
	m.update(learn_tick, Clock.now_ms())
	for phone in [Vector2(1080, 2408), Vector2(1812, 2176)]:
		s.size = phone
		s.refresh(Clock.now_ms())
		var rc: Array = (m.guide_view().chips as Array).map(func(c): return String(c.label))
		check(rc.has("resume") and rc.has("finish") and _handles().has("chip_resume"),
			"Learn %s publishes resume and stop handles" % str(phone))
	learn_tick.learn.state = "finished"
	m.card_field = "Recorded skill"
	m.update(learn_tick, Clock.now_ms())
	for phone in [Vector2(1080, 2408), Vector2(1812, 2176)]:
		s.size = phone
		s.refresh(Clock.now_ms())
		check(_handles().has("chat_field") and _handles().has("chip_save"),
			"Learn save %s publishes name and Save handles" % str(phone))
	s.size = Vector2(412, 840)
	s.refresh(Clock.now_ms())
	# (t9) Teach: the centre starts the skill in hand; each dot of the practice log picks one.
	m.go(3, Clock.now_ms())
	clock.advance_ms(1000)
	s.animate(Clock.now_ms())
	s.refresh(Clock.now_ms())
	var teach_tick: Dictionary = tk.duplicate(true)
	teach_tick["skills"] = [{"name": "wave", "senses": ["body"], "available": true, "steps": 1}]
	teach_tick["grants"] = {"body": true}
	teach_tick["teach_dots"] = [
		{"id": "w", "name": "wave", "held": true, "days": 2.0, "taught": 0, "available": true},
		{"id": "q", "name": "sway", "held": false, "days": -1.0, "taught": 1, "available": true}]
	m.update(teach_tick, Clock.now_ms())
	for phone in [Vector2(1080, 2408), Vector2(1812, 2176)]:
		s.size = phone
		s.refresh(Clock.now_ms())
		var teach_handles: Array = _handles()
		# (b205b, mock v7) the teachables are ring cells around the disc
		check(teach_handles.any(func(h: String) -> bool: return h.begins_with("ring_step:")) and teach_handles.has("ring_look"),
			"Teach %s publishes the ring's cells %s" % [str(phone), str(teach_handles)])
		_centres("Teach %s" % str(phone))
	teach_tick["teach"] = {"skill": "wave", "step": 1, "steps": 1, "match": 0.4, "held_s": 0.0, "why": null}
	teach_tick["teach_view"] = {"skill": "wave", "step": 1, "demo": [[0.5, 0.6, 0.7, 0.6]], "live": [[0.5, 0.5]]}
	m.update(teach_tick, Clock.now_ms())
	for phone in [Vector2(1080, 2408), Vector2(1812, 2176)]:
		s.size = phone
		s.refresh(Clock.now_ms())
		var practice_handles: Array = _handles()
		check(practice_handles.has("ring_look"),
			"Teach %s keeps the ring while a step is practised %s" % [str(phone), str(practice_handles)])
		_centres("Teach practising %s" % str(phone))
	s.size = Vector2(412, 840)
	s.refresh(Clock.now_ms())
	# (lb1) Live = BODY: the one handle, off, and while it reads beside a near Hexy's reading.
	m.go(2, Clock.now_ms())
	clock.advance_ms(1000)
	s.animate(Clock.now_ms())
	var live_tick: Dictionary = tk.duplicate(true)
	m.update(live_tick, Clock.now_ms())
	for phone in [Vector2(1080, 2408), Vector2(1812, 2176)]:
		s.size = phone
		s.refresh(Clock.now_ms())
		check(not _handles().has("body_sense"), "(gd6) Live %s has no body sense handle: the sense follows Live" % str(phone))
		_centres("Live off %s" % str(phone))
	live_tick["body"] = {"on": true, "why": "", "posture": "upright", "mood": "smile", "conf": 0.9,
		"lines": BodyRead.lines(BodyRead.figure(BodyFixtures.pose(0.0, 0.0, 0.0))),
		"peer": {"id8": peer_id.substr(0, 8), "posture": "slumped", "mood": "neutral", "conf": 0.8,
			"lines": BodyRead.lines(BodyRead.figure_of_word("slumped"))}}
	m.update(live_tick, Clock.now_ms())
	for phone in [Vector2(1080, 2408), Vector2(1812, 2176)]:
		s.size = phone
		s.refresh(Clock.now_ms())
		var live_handles: Array = _handles()
		check(live_handles.filter(func(h): return h.begins_with("body_")).is_empty(),
			"(gd6) Live %s keeps no body handle while reading (the near Hexy's ring is a reading, no handle)" % str(phone))
		var lf: Control = s.cube.face
		check(String(lf.get("_drawn_body")) == "" and String(lf.get("_drawn_peer")) == "",
			"(gd6 live cleanup) Live %s draws no body ring over the skeleton" % str(phone))
		_centres("Live reading %s" % str(phone))
	s.size = Vector2(412, 840)
	s.refresh(Clock.now_ms())
	m.go(5, Clock.now_ms())
	clock.advance_ms(1000)
	s.animate(Clock.now_ms())
	s.refresh(Clock.now_ms())
	m.open_chat(Clock.now_ms())
	s.refresh(Clock.now_ms())
	check(Array(_lines()).all(func(l): return l.split(" ")[2] == "any"), "raised chat hides all face handles")
	_centres("raised chat")
	check(_handles().has("chat_lower"), "raised chat publishes an empty point for lowering")
	for phone in [Vector2(360, 740), Vector2(720, 1605)]:
		s.size = phone
		s.refresh(Clock.now_ms())
		check(_handles().has("chat_lower"), "phone size %s keeps the chat_lower handle" % str(phone))
		_centres("raised chat %s" % str(phone))
	s.size = Vector2(412, 840)
	s.refresh(Clock.now_ms())
	await _scroll()
	s.free()
	sender.stop()
	receiver.stop()
	Keys.release(key_dir)
	Clock.use(null)
	quit(1 if failed else 0)


func _lines() -> PackedStringArray:
	return HitTable.lines_of(HitTable.collect(s, s._face_name()), s.size)


func _handles() -> Array:
	return Array(_lines()).map(func(l): return String(l.split(" ")[3]))


## Resolve the rounded fractions a harness receives, not just raw centres.
func _centres(label: String) -> void:
	var entries: Array = HitTable.collect(s, s._face_name())
	var index: int = 0
	for l in _lines():
		var words: PackedStringArray = l.split(" ")
		var handle: String = words[3]
		var base_handle: String = entries[index].handle
		index += 1
		var p: Vector2 = Vector2(float(words[4]), float(words[5])) * s.size
		var ok: bool = Rect2(Vector2.ZERO, s.size).has_point(p)
		if handle == "face":
			# (cr1) the face in front: its disc's centre, where a swipe turns the cube.
			ok = ok and words[2] != "any" and (p - s.cube.position).distance_to(s.cube.centre) <= 0.0005 * (s.size.x + s.size.y) and s.cube.in_face(p - s.cube.position)
		elif words[2] != "any":
			var tapped: Array = []
			var callback: Callable = s.cube.on_gesture
			s.cube.on_gesture = func(kind, arg): tapped.append([kind, arg])
			s.cube.tap(p - s.cube.position)
			s.cube.on_gesture = callback
			var actual: String = ""
			if tapped.size() == 1 and tapped[0][0] in ["seat", "face"]:
				actual = "seat_" + str(tapped[0][1]) if tapped[0][0] == "seat" else HitTable.handle_id(tapped[0][1])
			ok = ok and actual == base_handle
		elif handle == "chat_field":
			ok = ok and s.chat.prompt_rect().has_point(p - s.chat.position)
		elif handle == "chat_send":
			ok = ok and s.chat.send_button.get_rect().has_point(p - s.chat.position)
		elif handle == "gear":
			ok = ok and (p - s.dials.position).distance_to(s.dials.gear_centre()) < 1.0
		elif handle.begins_with("chip_") or handle == "chat_lower":
			var room: Control = s.chat.room
			var local: Vector2 = p - s.chat.position - room.position
			var tapped: Array = []
			var callback: Callable = room.on_gesture
			room.on_gesture = func(kind, arg): tapped.append([kind, arg])
			ok = ok and room._has_point(local)
			for down in [true, false]:
				var e := InputEventMouseButton.new()
				e.button_index = MOUSE_BUTTON_LEFT
				e.position = local
				e.pressed = down
				room._gui_input(e)
			room.on_gesture = callback
			var chips: Array = room.chips().filter(func(c): return "chip_" + HitTable.token(String(c.label).to_lower()) == handle)
			if handle == "chat_lower":
				ok = ok and tapped == [["chat_close", null]]
			else:
				ok = ok and chips.size() == 1 and tapped == [["chip", chips[0].id]]
		check(ok, "%s: rounded centre taps %s" % [label, handle])


## Long history with unique test chips, including a partially visible pill.
func _scroll() -> void:
	var room: Control = s.chat.room
	room.size = Vector2(room.size.x, 170)
	var bubbles: Array = []
	for i in range(14):
		bubbles.append({"id": "test:%d" % i, "side": "hexy", "text": "test line %d" % i, "sub": [],
			"chips": [{"id": "test_chip_%d" % i, "label": "test %d" % i, "live": true}]})
	room.show_view({"open": true, "typing": false, "bubbles": bubbles}, 1.0)
	await process_frame
	await process_frame
	_check_clip("history at bottom")
	var before: int = s._hit_hash
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = Vector2(150, 80)
	room._gui_input(wheel)
	await process_frame
	await process_frame
	check(room.back > 0 and s._hit_hash != before and s._hit_hash == hash("\n".join(_lines())), "scroll publishes changed centres without a screen refresh")
	_check_clip("scrolled history")
	# Position a chip halfway through the room's upper clipping edge.
	var c: Dictionary = room.chips()[6]
	room.back += -float(c.rect.position.y) - float(c.rect.size.y) / 2.0
	room._clamp()
	room._hits()
	await process_frame
	await process_frame
	check(_handles().has("chip_test_6"), "a partially visible chip remains tappable")
	_check_clip("partially clipped history")
	check(s.print_hits(Clock.now_ms()).is_empty(), "unchanged scrolled table is not repeated")


func _check_clip(label: String) -> void:
	var room: Control = s.chat.room
	var visible: Array = room.chips().filter(func(c): return (c.rect as Rect2).intersection(Rect2(Vector2.ZERO, room.size)).has_area())
	var reported: Array = _handles().filter(func(h): return h.begins_with("chip_"))
	check(visible.size() > 0 and visible.size() < room.chips().size() and reported.size() == visible.size(), label + ": only visible chips are reported")
	_centres(label)


func _wallet(balance: int) -> Dictionary:
	return {"balance": balance, "entries": [], "holds": {"skills": 1, "coins": balance, "history_hours": 0}}


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
