extends SceneTree
## Whole-screen seeded strokes. The backend records only; no phone or network acts.
const Model = preload("res://scripts/integration/screen_model.gd")
const Screen = preload("res://ui/screen.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Geo = preload("res://ui/frame_geometry.gd")
const SEED: int = 20702026
const STROKES: int = 2000
## Explicit ownership: neither ring nor dial owns a backend act.
const FACE_ACTS: Dictionary = {
	"skill": ["learn_start", "skill_request"], "learn_centre": ["skill_confirm"], "learn_allow": ["allow_all"],
	"rec": ["teach_start", "teach_finish"], "teach_discard": ["teach_discard"],
	"teach_allow": ["allow_all"], "teach_finish": ["teach_finish"],
	"learn_done": ["learn_done"], "learn_skip": ["learn_skip"],
	"peer_act": ["skill_request", "skill_confirm"], "peer_close": ["skill_refuse"],
	"to": ["share_send"], "exch_confirm": ["skill_confirm"], "exch_refuse": ["skill_refuse"], "exch_retry": ["skill_retry"],
	"connect_toggle": ["mesh_start", "mesh_stop"], "rf_cast": ["cast"],
	"download": ["download"], "allow": ["allow_all"],
	"setting": ["setting_set"], "mesh": ["mesh_start", "mesh_stop"], "rename": ["setting_set"],
	"open_settings": ["open_settings"], "back": ["leave"], "close": ["leave"],
}
const CARD_ACTS: Dictionary = {
	"permission/Allow all": ["allow_all"], "step/Done": ["learn_done"], "step/Skip": ["learn_skip"],
	"name/Save": ["teach_save"], "name/Discard": ["teach_discard"], "person/Ask for it": ["link_request"],
	"offer/Send": ["share_send"], "keep/Keep": ["share_keep"], "keep/Refuse": ["share_refuse"],
	"choice/Reset": ["setting_set"],
	"choice/Yes": ["clear", "export"],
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
	for phone in [Vector2(412, 840), Vector2(360, 740)]:
		var rng = RandomNumberGenerator.new()
		rng.seed = SEED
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
		for stroke in range(STROKES):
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
			tk["learn"] = {"skill": "wave", "step": 1, "steps": 3, "match": 0.1}
			tk["addons"] = [{"id": "eye", "source": "sight", "on": false, "why": "permission missing"}]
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
				var owns: bool = n >= 2 and n <= 7 and cube.content.has_point(origin) and (n == 7 or origin.distance_to(cube.centre) <= cube.inner)
				var action: Dictionary = cube.face.hit_at(origin - cube.content.position) if owns else {}
				allowed = FACE_ACTS.get(action.get("do", ""), [])
			elif place == 1:
				origin += Geo.polar(cube.px(["needs", "r", "hours"][rng.randi_range(0, 2)]), rng.randf_range(0, 360))
			elif place == 2:
				target = s.dials
				origin = target.centre(rng.randi_range(0, 2))
			else:
				target = s.chat.stream
				origin = Vector2(rng.randf_range(0, target.size.x), rng.randf_range(0, target.size.y))
				if not target._buttons.is_empty():
					var button: Dictionary = target._buttons[rng.randi_range(0, target._buttons.size() - 1)]
					origin = button.rect.get_center()
					for drop in target.drops:
						if drop.id == button.id:
							allowed = CARD_ACTS.get("%s/%s" % [drop.kind, button.label], [])
			if n == 8 and place < 2 and kind != 3:
				target = s.out
				origin = cube.position + origin - target.position
				var action: Dictionary = target.action_at(origin)
				allowed = FACE_ACTS.get(action.item.get("do", ""), []) if action.get("do") == "act" else FACE_ACTS.get(action.get("do", ""), [])
				if action.get("do") == "close": allowed = []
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
				print("FAIL: gesture seed=%d stroke=%d size=%s state=%d place=%d kind=%d: %s" % [SEED, stroke, phone, n, place, kind, reason])
				break
			print("PASS: gesture seed=%d stroke=%d size=%s state=%d place=%d kind=%d" % [SEED, stroke, phone, n, place, kind])
			if stroke % 100 == 0:
				await process_frame
		print("%s: gesture seed=%d size=%s counts=%s" % ["FAIL" if failed else "PASS", SEED, phone, counts])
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
