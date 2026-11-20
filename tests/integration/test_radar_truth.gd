extends SceneTree
## Two scripted phones, the real IxLoc adapters, actions, signed mesh, model
## and canvas. Only the sensor signals, radio transport and clock are supplied
## by the test. Every peer row comes from a checked message, never a bearing.

const Ring = preload("res://scripts/integration/ring.gd")
const Adapter = preload("res://scripts/logic/senses/adapters/ixloc_adapter.gd")
const LocTest = preload("res://tests/senses/test_ixloc_adapter.gd")
const Air = preload("res://tests/mesh/support/air.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")
const MeshScript = preload("res://scripts/logic/mesh/mesh.gd")
const Model = preload("res://scripts/integration/screen_model.gd")
const Connect = preload("res://scripts/integration/model/connect.gd")
const Face = preload("res://ui/faces/face_connect.gd")
const Screen = preload("res://ui/screen.gd")
const Style = preload("res://ui/style.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Isolate = preload("res://tests/integration/support/isolate.gd")

var failed: bool = false
var clock: Clock
var air = Air.new()
var phones: Array = []
var sensors: Array = []
var models: Array = []
var faces: Array = []
var views: Array = []
var headings: Array = [350.0, 25.0]
var figures: Array = [1, 2]
var iso: Array = []


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	failed = failed or not ok


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	clock = Clock.fake(100000)
	Clock.use(clock)
	air.auto = false
	iso = Isolate.paths("radar_truth")
	var key_dir: String = Keys.isolate("radar_truth")
	for i in range(2):
		var ring = Ring.new("user://rt3_radar_%d.json" % i, clock)
		var sensor = LocTest.FakeLoc.new()
		var adapter = Adapter.new(sensor)
		adapter.bind_deps(func(_key: String) -> bool: return true)
		check(adapter.arm(), "phone %d arms the real IxLoc adapter" % i)
		ring.actions.place = adapter
		ring.mesh.link = air.link()
		ring.mesh.key = Keys.key(i)
		ring.mesh.link_after_ms = 0
		check(ring.mesh.start("scripted-%d" % i).ok, "phone %d starts its signed mesh" % i)
		phones.append(ring)
		sensors.append(sensor)
		models.append(Model.new())
		var face = Face.new()
		face.size = Vector2(232, 232)
		root.add_child(face)
		faces.append(face)
		views.append({})
	_step(0)
	check(views[0].facing.is_empty() and faces[0]._needle == null, "heading with unknown accuracy draws no needle")
	for sensor in sensors:
		sensor.heading_accuracy_changed.emit(3)
	for n in range(5):
		_step(1000)
	var other: String = phones[0].mesh.my_id()
	var first: Dictionary = _mark(1, other)
	check(not first.is_empty() and phones[1].mesh.is_linked(other), "two phones really link and draw the other identity")
	if first.is_empty():
		_finish(key_dir)
		return
	var slot: int = int(first.slot)
	var angle: float = float(first.angle)
	var at: Vector2 = faces[1].blip_at(views[1], first)
	_phone_sizes(other, slot, angle, "before turn")
	check(first.bearing == null and first.level == "bright" and first.age_ms >= 0, "bright blip has a real age and no invented bearing")
	check(first.facing.get("deg") == 350.0 and first.facing.get("accuracy_deg") == null
		and _mark(0, phones[1].mesh.my_id()).get("facing", {}).get("deg") == 25.0,
		"both signed adverts carry measured facing, no invented degree accuracy")
	check(_peer_tick(1, first), "the peer's facing makes a short stroke on its blip")
	check(views[0].heading == 350.0 and faces[0]._needle == 350.0 and faces[1]._needle == 25.0,
		"each needle uses its own phone's sensor, independent of brain heading")
	await process_frame
	await process_frame
	check(faces[0]._drawn_heading == 350.0, "the baseline needle reaches the canvas before the turn")
	headings[0] = 359.0
	_step(100)
	await process_frame
	await process_frame
	check(faces[0]._needle == 359.0 and faces[0]._drawn_heading == 350.0, "a nine-degree change draws immediately without repeating the proof line")
	var turn_at: int = Clock.now_ms()
	headings[0] = 80.0
	_step(100)
	check(faces[0]._needle == 80.0 and Clock.now_ms() - turn_at <= 3000, "a 90-degree turn across north reaches this needle within 3 seconds")
	check(_mark(1, other).slot == slot and faces[1].blip_at(views[1], _mark(1, other)).is_equal_approx(at), "turning the A22 leaves the Fold blip in exactly its slot")
	_phone_sizes(other, slot, angle, "after turn")
	for n in range(3):
		_step(1000)
	check(_mark(1, other).facing.get("deg") == 80.0, "the peer facing turns on the next existing heartbeat")
	figures[0] = 63
	_step(100)
	check(phones[1].mesh.peers()[0].hexagram == 63 and _mark(1, other).slot == slot and _mark(1, other).angle == angle, "a new advertised figure leaves the same layout slot")
	await process_frame
	await process_frame
	check(faces[0]._drawn_heading == 80.0 and faces[1]._drawn_blips.has(other), "canvas draw emits heading and blip proof state")
	sensors[0].heading_accuracy_changed.emit(-1)
	_step(100)
	check(faces[0]._needle == null and views[0].heading == null, "unknown accuracy removes needle and heading bump immediately")
	for n in range(3):
		_step(1000)
	check(_mark(1, other).facing.is_empty() and not _peer_tick(1, _mark(1, other)), "an advert without valid accuracy clears the peer tick")
	for value in [0, 4]:
		sensors[0].heading_accuracy_changed.emit(value)
		_step(100)
		check(faces[0]._needle == null, "accuracy %d cannot draw a direction" % value)
	sensors[0].heading_accuracy_changed.emit(3)
	_step(100)
	_step(3101, false)
	check(faces[0]._needle == null, "a sensor silent for over 3 seconds is absent")
	sensors[0].heading_changed.emit(NAN)
	check(phones[0].actions.radar_facing().is_empty(), "a non-finite sensor signal is absent")
	_step(100)
	var third = MeshScript.new()
	third.link = air.link()
	third.key = Keys.key(2)
	third.start("scripted-third")
	air.flush()
	check(third.wmn.send_chat(phones[1].mesh.my_id(), {"op": "open"}), "peer with no FIGURE sends signed chat")
	air.flush()
	phones[1].mesh._refresh()
	_refresh_views()
	var third_id: String = third.my_id()
	var unseen: Array = phones[1].mesh.peers().filter(func(p): return p.id == third_id)
	# (gd6, build 756) a Hexy proven on a link is drawn at once, before any FIGURE: its age is
	# when it was last heard (its hello, its signed traffic, its radio), never ageless.
	var heard_at: Variant = phones[1].mesh.wmn.fabric.heard_ms().get(third_id)
	check(unseen.size() == 1 and unseen[0].last_seen_ms is int and unseen[0].last_seen_ms == heard_at,
		"signed traffic without a FIGURE is seen when it was last heard (%s, %s)" % [str(unseen[0].last_seen_ms if unseen.size() == 1 else "?"), str(heard_at)])
	var early: Dictionary = _mark(1, third_id)
	check(not early.is_empty() and early.get("age_ms") is int and int(early.age_ms) >= 0,
		"peer with no FIGURE yet draws a blip with a real age %s" % str(early))
	var saved_clock = phones[1].mesh.wmn.clock
	phones[1].mesh.wmn.clock = WireClock.new()
	phones[1].mesh.wmn.clock.note(Clock.now_ms() + 60000, Clock.now_ms())
	third.wmn.broadcast({"bits": 7, "moving": 0}, {"bits": 7, "moving": 0})
	air.flush()
	phones[1].mesh._refresh()
	_refresh_views()
	check(_mark(1, third_id).get("age_ms") == 0 and _mark(1, third_id).get("level") == "bright",
		"first signed FIGURE draws at local receipt age even with a room clock offset")
	phones[1].mesh.wmn.clock = saved_clock
	for n in range(4):
		third.pump(Clock.now_ms(), 7)
		_step(1000)
	check(_mark(1, other).slot == slot and _mark(1, other).angle == angle, "another signed peer arriving never repacks the existing slot")
	third.stop()
	# FIGURE silence while signed chat continues: only advert age dims the blip.
	var last_seen: int = int(_mark(1, other).last_seen_ms)
	clock.advance_ms(6000)
	_chat_without_figure(other, last_seen)
	phones[1].mesh.pump(Clock.now_ms(), 2)
	_refresh_views()
	check(_mark(1, other).level == "dim" and _mark(1, other).age_ms == Clock.now_ms() - last_seen, "silent peer dims from the real last-seen age")
	check(_mark(1, other).slot == slot and _mark(1, other).angle == angle, "dimming leaves slot and angle unchanged")
	_phone_sizes(other, slot, angle, "dim despite chat")
	check(_mark(1, other).facing.is_empty(), "old peer facing expires independently of the fading blip")
	await process_frame
	await process_frame
	check(faces[1]._drawn_blips.get(other, {}).get("level") == "dim", "canvas records the dim transition")
	clock.advance_ms(10000)
	_chat_without_figure(other, last_seen)
	phones[1].mesh.pump(Clock.now_ms(), 2)
	_refresh_views()
	check(_mark(1, other).is_empty(), "over 15 seconds unheard: blip gone even if transport still claims a link")
	await process_frame
	await process_frame
	check(not faces[1]._drawn_blips.has(other), "canvas records the gone transition")
	for n in range(4):
		_step(1000)
	check(_mark(1, other).slot == slot and _mark(1, other).angle == angle, "fresh evidence restores the same slot after age-out")
	# Actual disconnect: retain only the last observed mark, no clickable live peer.
	air.reach(phones[0].mesh.link, phones[1].mesh.link, false)
	_step(100)
	check(_mark(1, other).level == "dim" and not _mark(1, other).touchable, "a disconnected peer dims immediately and loses its touch target")
	check(not faces[1].hits.any(func(h): return h.action.get("id") == other), "the last-seen ghost cannot open a peer card")
	_step(16000)
	check(_mark(1, other).is_empty(), "the disconnected mark expires after the beacon window")
	air.reach(phones[0].mesh.link, phones[1].mesh.link, true)
	for n in range(4):
		_step(1000)
	check(_mark(1, other).slot == slot and _mark(1, other).angle == angle, "a real transport rejoin restores the same peer slot")
	# Replay the mesh's peer row at the model boundary with a changed route.
	# Current hops remain a reading; the first observed ring remains layout.
	for hops in [2, 3, 1]:
		var replay: Dictionary = models[1].tick.duplicate(true)
		for row: Dictionary in replay.peers:
			if row.id == other:
				row.hops = hops
		models[1].update(replay, Clock.now_ms())
		var routed: Dictionary = models[1].face_view(5)
		var mark: Dictionary = routed.marks.filter(func(mk): return mk.id == other)[0]
		check(mark.hops == hops and mark.slot == slot and faces[1].blip_at(routed, mark).is_equal_approx(at), "route with %d hops keeps current reading and first observed slot" % hops)
	check(Connect.facing_of({"deg": INF, "accuracy_level": 3}).is_empty(), "invalid heading cannot enter the drawing")
	var parser = preload("res://scripts/logic/mesh/wmn.gd")
	for payload in [{}, {"hd": 20.0}, {"hd": "north", "ha": 3}, {"hd": 20, "ha": 2.5}, {"hd": 20, "ha": -1}]:
		check(parser.hello_of(payload).facing.is_empty(), "old or malformed facing stays absent: %s" % str(payload))
	_finish(key_dir)


## Real signed chat refreshes fabric presence but cannot refresh the figure.
func _chat_without_figure(peer: String, figure_at: int) -> void:
	check(phones[0].mesh.wmn.send_chat(phones[1].mesh.my_id(), {"op": "open"}), "silent advertiser still sends signed chat")
	air.flush()
	phones[1].mesh._refresh()
	var rows: Array = phones[1].mesh.peers().filter(func(p): return p.id == peer)
	check(phones[1].mesh.wmn.fabric.heard_ms().get(peer) == Clock.now_ms()
		and rows.size() == 1 and rows[0].last_seen_ms == figure_at, "chat advances fabric heard time but keeps the last FIGURE time")


## Both physical screen sizes use the app's layout and the real face canvas.
var _blip_norm: Dictionary = {}


func _phone_sizes(peer: String, slot: int, angle: float, phase: String) -> void:
	var face = faces[1]
	var saved_size: Vector2 = face.size
	for size: Vector2 in [Vector2(1080, 2408), Vector2(1812, 2176)]:
		var layout: Dictionary = Screen.layout_rects(size, Rect2(), 1.0, false, false, 0.0)
		var radius: float = Style.disc_radius((layout.scene as Rect2).size, float(layout.u))
		face.size = Vector2.ONE * radius * 2.0
		face.show_view(views[1], float(layout.u))
		var mark: Dictionary = _mark(1, peer)
		# (gd6 connect) the blip stands where the measured metres put it on the real rings (view.metric), a
		# fraction of the face's half side at the metric's angle: the same place, scaled, on every screen.
		var expected: Vector2 = face.blip_at(views[1], mark)
		var norm: Vector2 = (expected - face.size / 2.0) / (face.size.x / 2.0)
		var same: bool = not _blip_norm.has(phase + peer) or (_blip_norm[phase + peer] as Vector2).is_equal_approx(norm)
		_blip_norm[phase + peer] = norm
		check(mark.slot == slot and mark.angle == angle and same and norm.length() > 0.05 and norm.length() < 1.0,
			"%dx%d %s: same slot and blip position on the real ring (%s)" % [int(size.x), int(size.y), phase, str(norm)])
		check(face.items.any(func(it): return it.type == "circle" and (it.c as Vector2).is_equal_approx(expected)),
			"%dx%d %s: canvas draws the blip at that position" % [int(size.x), int(size.y), phase])
	face.size = saved_size
	face.show_view(views[1], 1.0)


func _step(ms: int, emit_heading: bool = true) -> void:
	clock.advance_ms(ms)
	for i in range(phones.size()):
		if emit_heading:
			sensors[i].heading_changed.emit(float(headings[i]))
		phones[i].actions._wire_mesh_tick({"heading_rad": 1.0}, Clock.now_ms())
		phones[i].mesh.pump(Clock.now_ms(), int(figures[i]))
	air.flush()
	for phone in phones:
		phone.mesh._refresh()
	_refresh_views()


func _refresh_views() -> void:
	for i in range(phones.size()):
		var tick: Dictionary = Fakes.nothing()
		tick["mesh"] = {"state": "on"}
		tick["nodes"] = phones[i].mesh.nodes()
		tick["sensed"] = []
		tick["fed"] = [false, false, false, false, false, false]
		phones[i].actions.wire_tick(tick, {"X": figures[i]}, Clock.now_ms())
		models[i].update(tick, Clock.now_ms())
		views[i] = models[i].face_view(5)
		faces[i].show_view(views[i], 1.0)


func _mark(phone: int, peer: String) -> Dictionary:
	for mk: Dictionary in views[phone].marks:
		if mk.id == peer:
			return mk
	return {}


func _peer_tick(phone: int, mk: Dictionary) -> bool:
	var at: Vector2 = faces[phone].blip_at(views[phone], mk)
	# a short stroke on its blip; (gd6 connect) with metres known, a small nose triangle at the blip
	return faces[phone].items.any(func(it): return it.type == "line" and (it.a as Vector2).distance_to(at) < 4.0 and (it.b as Vector2).distance_to(at) < 10.0) 		or faces[phone].items.any(func(it): return it.type == "poly" and (it.pts as PackedVector2Array).size() == 3 and (it.pts as PackedVector2Array).has(it.pts[0]) and (it.pts as PackedVector2Array)[0].distance_to(at) < 12.0)


func _finish(key_dir: String) -> void:
	for face in faces:
		face.free()
	for phone in phones:
		phone.close()
	Keys.release(key_dir)
	Isolate.clean(iso)
	Clock.use(null)
	quit(1 if failed else 0)
