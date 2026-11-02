extends SceneTree
## Whole-screen seeded strokes. The backend records only; no phone or network acts.
## (cl1) The run is split over tests/ui/test_gesture_run_*.gd (one phone and one seed
## each, `strokes` strokes) so each file passes the runner's 120 s per-file limit; the
## four together run the old 2 x 2000 strokes.
const Model = preload("res://scripts/integration/screen_model.gd")
const Screen = preload("res://ui/screen.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Geo = preload("res://ui/frame_geometry.gd")
const SEED: int = 20702026
var strokes: int = 1000
var phones: Array = [Vector2(412, 840), Vector2(360, 740)]
var seed_v: int = SEED
## Explicit ownership: neither ring nor dial owns a backend act.
const PLACE_ACTS: Dictionary = {
	1: {"disc": ["allow_all", "skill_request", "skill_confirm", "skill_refuse", "together_chat"], "rings": []},  # (cut1, cl1) 01 is Connect: its acts
	# (ad2) 02's disc: the add-on file's install, from the source's hexagon.
	2: {"disc": ["open_settings", "addon_install_file", "body_sense"], "rings": []},  # (gd2) and lb1's body switch, a Live handle (live.gd TAPS)
	# (gd6, build 750) the loc card's precise place, held while it is open (on 03 and 04)
	3: {"disc": ["teach_practice_start", "skill_request", "skill_confirm", "allow_all", "teach_practice_done", "teach_practice_skip", "place_precise"], "rings": []},
	4: {"disc": ["learn_record_start", "learn_record_finish", "learn_record_discard", "allow_all", "place_precise"], "rings": []},
	5: {"disc": ["allow_all", "skill_request", "skill_confirm", "skill_refuse", "together_chat"], "rings": []},
	6: {"disc": ["share_send", "skill_confirm", "skill_refuse", "skill_retry"], "rings": []},
	7: {"disc": ["cast"], "rings": []},
	8: {"disc": [], "rings": [], "map": [], "home": [], "back": [],
		"Brain": ["download"], "Permissions": ["allow_all", "open_settings"], "Leave": ["map_close"], "Dials": ["setting_set"],
		# (o8) the acts together: the same four acts 05 offers, from their cells only.
		"Add-ons · together": ["act_start", "act_join", "act_leave", "act_stop"]},
}
const CHAT_ACTS: Dictionary = {
	1: ["allow_all"], 2: ["allow_all", "addon_install_accept"], 3: ["allow_all", "teach_practice_done", "teach_practice_skip"],
	4: ["allow_all", "learn_record_save", "learn_record_discard"], 5: ["allow_all", "link_request"],
	6: ["allow_all", "share_send", "share_keep", "share_refuse"], 7: ["allow_all"],
	8: ["allow_all", "clear", "export", "birth_set", "setting_set", "act_join"],
}
var failed: bool = false
var count: int = 0

class Backend extends Fakes.FakeBackend:
	func act(id: String, args: Dictionary) -> Dictionary:
		calls.append([id, args.duplicate(true)])
		return {"ok": false, "reason": "gesture fixture"}

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var golden: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/golden/screen_views.json"))
	var pinned: Dictionary = {}
	for n in range(1, 9):
		pinned[n] = golden["view/nothing/%d" % n].face.keys()
	for phone in phones:
		var rng = RandomNumberGenerator.new()
		rng.seed = seed_v
		var m = Model.new()
		var backend = Backend.new()
		m.ring = backend
		var s = Screen.new()
		root.add_child(s)
		s.set_anchors_preset(Control.PRESET_TOP_LEFT)
		s.size = phone
		s.bind(m)
		m.defer_save = false
		await process_frame
		var counts: Dictionary = {"states": [0,0,0,0,0,0,0,0], "places": [0,0,0,0], "kinds": [0,0,0,0]}
		for stroke in range(strokes):
			var n: int = stroke % 8 + 1
			var place: int = (stroke / 8) % 4
			var kind: int = (stroke / 32) % 4
			counts.states[n - 1] += 1
			counts.places[place] += 1
			counts.kinds[kind] += 1
			m.turn_until_ms = 0
			m.go(n, 0)
			m.turn_until_ms = 0
			var tk: Dictionary = Fakes.nothing()
			tk.merge(backend.tick_fields(0.7), true)
			tk["X"] = rng.randi_range(0, 63)
			tk["cast"] = {"from": 1, "figure": 2, "made": 1}
			tk["teach"] = {"skill": "wave", "step": 1, "steps": 3, "match": 0.1}
			tk["addons"] = [{"id": "eye", "source": "sight", "on": false, "why": "permission missing"}]
			var out_place: String = "map"
			if n == 8:
				out_place = ["map", "home", "back", "Brain", "Permissions", "Leave", "Dials", "Add-ons · together"][(stroke / 8) % 8]
				if out_place == "Add-ons · together":
					# (o8) seeded: a linked Hexy, the room's clock, and the act idle, offered or run by me.
					var me: String = "me%d" % stroke
					tk["peers"] = [{"id": "p1", "name": "Ana", "band": 0, "hops": 1, "linked": true}]
					tk["nodes"] = [{"id": me, "me": true}]
					tk["room_time"] = {"ready": true, "instant_ms": stroke * 10000}
					tk["together_seams"] = {"song": {"ready": false, "why": "not built"}, "shot": {"ready": false, "why": "not built"}}
					tk["together"] = [{"phase": "idle"}, {"phase": "offered", "kind": "rhythm", "by": "p1", "offer": {"act": "rhythm", "kind": "rhythm", "by": "p1"}},
						{"phase": "running", "kind": "rhythm", "by": me, "roster": [me, "p1"]}][rng.randi_range(0, 2)]
				m.out_open = "Dials" if out_place == "back" else (out_place if out_place not in ["map", "home"] else "")
			m.update(tk, stroke * 10000)
			s.refresh(stroke * 10000)
			var cube = s.cube
			var target: Control = cube
			var origin: Vector2 = cube.centre
			var allowed: Array = []
			if place == 0:
				origin += Vector2.from_angle(rng.randf_range(0, TAU)) * rng.randf_range(0, cube.inner * 0.85)
				if n >= 2 and n <= 7 and stroke % 2 == 0 and not cube.face.hits.is_empty():
					var hit: Dictionary = cube.face.hits[rng.randi_range(0, cube.face.hits.size() - 1)]
					origin = cube.content.position + hit.rect.get_center()
				allowed = PLACE_ACTS[n].disc
			elif place == 1:
				allowed = PLACE_ACTS[n].rings
				# (cl1) the frame's rings are retired: this place is the margin outside the one disc.
				origin += Geo.polar(cube.inner + rng.randf_range(2.0, 14.0) * cube.u, rng.randf_range(0, 360))
			elif place == 2:
				target = s.dials
				origin = target.centre(rng.randi_range(0, 2))
			else:
				# (ui1) The chat room: a card's answer chip, else an empty corner (an
				# offer chip calls the acts of the moment, not this face's card).
				target = s.chat.room
				origin = Vector2(2.0, 2.0)
				var cards: Array = target.chips().filter(func(c): return String(c.id).begins_with("drop|") and target.size.y > 0.0 and Rect2(Vector2.ZERO, target.size).has_point(c.rect.get_center()))
				if not cards.is_empty():
					origin = (cards[rng.randi_range(0, cards.size() - 1)].rect as Rect2).get_center()
				allowed = CHAT_ACTS[n]
			if n == 8 and place < 2:
				# Every map stroke enters the scene host, never the map control.
				var map: Control = s.out
				var hit_index: int = 0 if out_place in ["home", "back"] else rng.randi_range(0, map.hits.size() - 1)
				origin = map.position - cube.position + map.hits[hit_index].rect.get_center()
				allowed = PLACE_ACTS[8][out_place]
			if place < 2 and kind != 0: allowed = []
			var before: int = backend.calls.size()
			var delta: Vector2 = Vector2.from_angle(rng.randf_range(0, TAU)) * rng.randf_range(45, 120)
			if kind == 3:
				_pinch(target, origin, n == 1)
			else:
				_mouse(target, origin, true)
				if kind == 1:
					_motion(target, origin + delta * 0.3)
					_motion(target, origin + delta * 0.7)
				_mouse(target, origin if kind == 0 else origin + delta, false)
			var reason: String = ""
			for call in backend.calls.slice(before):
				if call[0] not in allowed:
					reason = "unowned act %s; allowed %s" % [call, allowed]
			if m.state < 1 or m.state > 8:
				reason = "state outside eight"
			if not cube._follow.is_empty():
				reason = "finger still holds cube after release"
			cube.animate(Time.get_ticks_msec() + 100000)
			if not cube.turn_now().is_empty():
				reason = "cube fails to settle at whole face"
			for face in range(1, 9):
				var view: Dictionary = m.face_view(face)
				for key in pinned[face]:
					if not view.has(key):
						reason = "face %d lost pinned key %s" % [face, key]
			count += 1
			if reason != "":
				failed = true
				print("FAIL: gesture seed=%d stroke=%d size=%s state=%d place=%d kind=%d: %s" % [seed_v, stroke, phone, n, place, kind, reason])
				break
			print("PASS: gesture seed=%d stroke=%d size=%s state=%d place=%d kind=%d" % [seed_v, stroke, phone, n, place, kind])
			if stroke % 100 == 0:
				await process_frame
		print("%s: gesture seed=%d size=%s counts=%s" % ["FAIL" if failed else "PASS", seed_v, phone, counts])
		s.free()
	print("%s: gesture run %d strokes; runner rejects every script error" % ["FAIL" if failed else "PASS", count])
	quit(1 if failed else 0)

func _mouse(target: Control, at: Vector2, down: bool) -> void:
	if target.has_method("_feed"):
		if down: target.press(at)
		else: target.release(at)
		return
	var event = InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = at
	event.pressed = down
	target._gui_input(event)

func _motion(target: Control, at: Vector2) -> void:
	var event = InputEventMouseMotion.new()
	event.position = at
	if target.has_method("_feed"): target._feed(event)
	else: target._gui_input(event)

func _pinch(target: Control, at: Vector2, inward: bool) -> void:
	var start: float = 80 if inward else 20
	var finish: float = 10 if inward else 120
	for i in range(2):
		_touch(target, i, at + Vector2(start * (2 * i - 1), 0), true)
	for i in range(2):
		var event = InputEventScreenDrag.new()
		event.index = i
		event.position = at + Vector2(finish * (2 * i - 1), 0)
		if target.has_method("_feed"): target._feed(event)
		else: target._gui_input(event)
	for i in range(2):
		_touch(target, i, at + Vector2(finish * (2 * i - 1), 0), false)

func _touch(target: Control, i: int, at: Vector2, down: bool) -> void:
	var event = InputEventScreenTouch.new()
	event.index = i
	event.position = at
	event.pressed = down
	if target.has_method("_feed"): target._feed(event)
	else: target._gui_input(event)
