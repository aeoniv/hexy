extends SceneTree
## Two signed peers: the edge dial uses current adverts, and a local cast
## draws its six lines and marker without crossing the simulated air.
const Model = preload("res://scripts/integration/screen_model.gd")
const Reflect = preload("res://scripts/integration/model/reflect.gd")
const Face = preload("res://ui/faces/face_reflect.gd")
const TickTime = preload("res://scripts/integration/tick_time.gd")
const History = preload("res://scripts/logic/journal/lines_history.gd")
const Air = preload("res://tests/mesh/support/air.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")
const MeshScript = preload("res://scripts/logic/mesh/mesh.gd")
const Scratch = preload("res://tests/support/scratch.gd")
const Room = preload("res://ui/chat/chat_room.gd")
var failed: bool = false

class Motion extends RefCounted:
	func rows_between(_a: int, _b: int) -> Array:
		return [{"motion": [0.123456, 0.234567, 0.345678, 0.456789, 0.567891, 0.678912]}]

class Backend extends RefCounted:
	var time: RefCounted
	func act(id: String, _args: Dictionary) -> Dictionary:
		return time.cast_tapped(3, Motion.new(), Clock.now_ms()) if id == "cast" else {}

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	for path: String in ["scripts/logic/q6/oracle_sense.gd", "scripts/logic/q6/oracle_rig.gd", "scripts/logic/q6/iching.gd", "scripts/logic/voice/voice.gd"]:
		check(not FileAccess.file_exists("res://" + path), "dead oracle facade removed: " + path)
	var clock: Clock = Clock.fake(100000, 20500 * 86400000 + 10 * 3600000, 0)
	Clock.use(clock)
	var key_dir: String = Keys.isolate("reflect_pair")
	var air = Air.new()
	air.auto = false
	var a = MeshScript.new()
	var b = MeshScript.new()
	for peer in [a, b]:
		peer.link = air.link()
		peer.link_after_ms = 0
	a.key = Keys.key(0)
	b.key = Keys.key(1)
	check(a.start("reflect A").ok and b.start("reflect B").ok, "two signed Mesh peers start")
	air.flush()
	a.pump(Clock.now_ms(), 3)
	b.pump(Clock.now_ms(), 37)
	air.flush()
	a.pump(Clock.now_ms(), 3)
	b.pump(Clock.now_ms(), 37)
	air.flush()
	var ma = Model.new()
	var mb = Model.new()
	ma.state = 7
	mb.state = 7
	ma.update({"X": 3, "peers": a.peers()}, Clock.now_ms())
	mb.update({"X": 37, "peers": b.peers()}, Clock.now_ms())
	var da: Array = ma.face_view(7).pair_dials
	var db: Array = mb.face_view(7).pair_dials
	check(da.size() == 1 and db.size() == 1, "both linked signed adverts reach Reflect")
	if da.size() == 1 and db.size() == 1:
		check(da[0].count == 3 and db[0].count == 3 and da[0].lines == [1, 2, 5] and db[0].lines == da[0].lines,
			"both phones agree: lines 2,3,6 differ")
		for pair in [[ma, b.my_id()], [mb, a.my_id()]]:
			pair[0].face_tap({"do": "rf_pair", "id": pair[1]}, Clock.now_ms())
			check(pair[0].chat_view().bubbles.any(func(row): return row.text.contains("3 lines differ: 2,3,6")), "requested pair count and line list survive silence")
	var history = History.new(key_dir.path_join("reflect_lines.json"), false)
	var backend = Backend.new()
	backend.time = TickTime.new(clock, history, key_dir.path_join("birth.json"))
	ma.ring = backend
	var before: int = air.delivered
	var advertised: Array = b.peers().duplicate(true)
	ma.face_tap({"do": "rf_cast"}, Clock.now_ms())
	var v: Dictionary = ma.face_view(7)
	check(history.casts().size() == 1 and v.cast.has("figure") and v.markers.get("cast") == v.cast.get("figure"), "real cast is kept locally and supplies the wheel history marker")
	check(air.delivered == before and air._queue.is_empty() and b.peers() == advertised, "casting sends no mesh bytes and changes no advertised figure")
	check(not history.give(a.my_id()).has("casts") and mb.face_view(7).cast.is_empty(), "history exchange excludes casts; other phone has no local cast")
	var face = Face.new()
	root.add_child(face)
	face.size = Vector2(388, 388)
	face.show_view(v, 1.0)
	check(face.items.any(func(it): return it.get("mark") == "pair_count" and it.get("index") == 3), "first phone draws the pair count")
	check(face.items.filter(func(it): return it.get("mark") == "cast_line" and it.get("index") == 0).size() >= 6
		and face.items.any(func(it): return it.get("mark") == "marker" and it.get("marker") == "cast"), "cast draws six solid or broken lines plus its marker")
	check(face.hit_at(face.point(148.9, v.angles[int(v.cast.figure)])).get("marker") == "cast", "the local cast marker has a reachable tap")
	var collision: Dictionary = v.duplicate(true)
	collision.markers["hexy"] = int(v.cast.figure)
	face.show_view(collision, 1.0)
	check(face.hit_at(face.point(148.9, v.angles[int(v.cast.figure)])).get("marker") == "cast", "cast marker wins when the own figure occupies the same wheel place")
	face.show_view(mb.face_view(7), 1.0)
	check(face.items.any(func(it): return it.get("mark") == "pair_count" and it.get("index") == 3), "second phone draws the same pair count")
	check(Reflect.pair_dials({"X": 3, "peers": [{"id": "old", "linked": false, "hexagram": 37}]}).is_empty(), "unlinked peers cannot supply a pair dial")
	check(Reflect.pair_dials({"X": 3, "peer_histories": {"peers": [{"figure": 37}]}}).is_empty(), "old received history cannot masquerade as a current figure advert")
	check(Reflect.pair_dials({"X": null, "peers": a.peers()}).is_empty(), "missing own figure cannot become zero")
	b.pump(Clock.now_ms(), 3)
	air.flush()
	a.pump(Clock.now_ms(), 3)
	air.flush()
	ma.update({"X": 3, "peers": a.peers()}, Clock.now_ms())
	check(ma.face_view(7).pair_dials[0].count == 0, "new signed advert replaces old relation; equal figures have zero differences")
	ma.face_tap({"do": "rf_pair", "id": b.my_id()}, Clock.now_ms())
	check(ma.chat_view().bubbles.any(func(row): return row.text.contains("0 lines differ: none")), "zero differences is visible, not absent")
	# rf12: a resting figure 0 on both phones is said as resting, never as a reading of zero lines fed.
	var id_b: String = b.my_id()
	var peer_zero: Array = [{"id": id_b, "linked": true, "hexagram": 0}]
	var unfed: Array = [false, false, false, false, false, false]
	ma.update({"X": 0, "fed": unfed, "peers": peer_zero}, Clock.now_ms())
	ma.face_tap({"do": "rf_pair", "id": id_b}, Clock.now_ms())
	check(ma.chat_view().bubbles.any(func(row): return row.text.contains("My figure 0; theirs 0.") and row.text.contains("None of my lines has been fed since launch")),
		"rf12: figure 0 from a Hexy with no fed line says it is the resting figure")
	var fed_lines: Array = [true, false, false, false, false, false]
	ma.update({"X": 0, "fed": fed_lines, "peers": peer_zero}, Clock.now_ms() + 10)
	ma.face_tap({"do": "rf_pair", "id": id_b}, Clock.now_ms() + 10)
	check(ma.chat_view().bubbles.back().text == "0 lines differ: none. My figure 0; theirs 0.", "rf12: a fed line makes figure 0 a plain reading")
	check(Reflect.fed_lines({"fed": fed_lines}) == 1 and Reflect.fed_lines({"fed": unfed}) == 0 and Reflect.fed_lines({}) == null, "rf12: fed lines are counted from the tick mask, null when the mask is absent")
	# rf12: the peer's figure has not arrived: the tap says so, it never reads 0.
	ma.update({"X": 3, "fed": fed_lines, "peers": [{"id": id_b, "linked": true, "hexagram": null}]}, Clock.now_ms() + 20)
	check(ma.face_view(7).pair_dials.is_empty(), "rf12: an unheard peer figure draws no pair dial")
	ma.face_tap({"do": "rf_pair", "id": id_b}, Clock.now_ms() + 20)
	check(ma.chat_view().bubbles.any(func(row): return row.text == "Their figure has not arrived yet."), "rf12: a pair tap with no peer figure says it has not arrived")
	ma.update({"X": 3, "fed": fed_lines, "peers": []}, Clock.now_ms() + 30)
	ma.face_tap({"do": "rf_pair", "id": id_b}, Clock.now_ms() + 30)
	check(ma.chat_view().bubbles.any(func(row): return row.text == "That Hexy is not linked now."), "rf12: a pair tap on a Hexy that left says so")
	ma.update({"X": null, "peers": peer_zero}, Clock.now_ms() + 40)
	ma.face_tap({"do": "rf_pair", "id": id_b}, Clock.now_ms() + 40)
	check(ma.chat_view().bubbles.any(func(row): return row.text.begins_with("My lines are not read yet")), "rf12: no own figure says so, never a zero")
	# rf12: the cast marker reading is two lines; the bubble keeps the break between them.
	var reading: String = Reflect.reading({"markers": {"cast": 7}, "before": {"cast": 10}}, {"kind": "marker", "marker": "cast"})
	var rows: PackedStringArray = Room.fit_text(reading, 14, 400.0)
	check(rows.size() == 2 and rows[0] == "cast: figure 7" and rows[1] == "Moved from figure 10", "rf12: cast line and Moved-from line are separate rows, never 'figure 7Moved'")
	check(Room.fit_text("one\ntwo three", 14, 400.0) == PackedStringArray(["one", "two three"]) and Room.fit_text("", 14, 400.0).is_empty(), "rf12: plain text and empty text keep their rows")
	face.free()
	a.stop()
	b.stop()
	Keys.release(key_dir)
	Clock.use(null)
	quit(1 if failed else 0)

func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	failed = failed or not ok
