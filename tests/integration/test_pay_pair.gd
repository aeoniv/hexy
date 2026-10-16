extends "res://tests/integration/test_wiring_wallet.gd"
## A Share payment crosses the signed mesh envelope, persists on both wallets,
## and cannot be replayed into a second coin or skill.
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const FaceShare = preload("res://ui/faces/face_share.gd")

func run_case() -> void:
	var spec: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://phone_proofs/pay.json"))
	check(spec is Dictionary and (spec as Dictionary).get("steps") is Array and not ((spec as Dictionary).get("steps") as Array).is_empty(),
		"phone_proofs/pay.json is valid JSON with proof steps")
	dir = "user://pay_pair_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	check(DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir)) == OK,
		"the persisted pair wallet folder is isolated under the redirected user profile")
	var a = new_ring(0, true)
	var b = new_ring(1, true)
	beat(3)
	var mb: Object = b.actions.practice.skills._engine(6)
	var values := PackedFloat32Array()
	for ch in 6:
		for t in 32:
			values.append(sin(float(t) * 0.5 + ch) * 6.0)
	mb.teach("wave#0", values, "yes")
	var column: Dictionary = mb.export_skill("wave#0")
	var record: Dictionary = {"id": "wave", "name": "wave", "senses": ["body"], "channels": 6,
		"steps": 1, "samples": 32, "step_seconds": [2.0], "columns": [column]}
	check(bool(b.actions.skill_store.add(record).get("ok", false)), "Fold saves the advertised skill")
	b.actions.skill_exchange.advert_saved("wave")
	air.flush()
	beat(3)
	check(a.last_tick.peers[0].skills.has("wave"), "A22 sees Fold's real skill advert")
	var model_a = ScreenModel.new()
	model_a.ring = a
	model_a.state = 6
	var model_b = ScreenModel.new()
	model_b.ring = b
	model_b.state = 6
	var face_a = FaceShare.new()
	face_a.size = Vector2(360, 360)
	var face_b = FaceShare.new()
	face_b.size = Vector2(360, 360)
	model_a.update(a.last_tick, clock.ticks_ms())
	model_b.update(b.last_tick, clock.ticks_ms())
	face_a.show_view(model_a.face_view(6), 1.0)
	face_b.show_view(model_b.face_view(6), 1.0)
	model_a.face_tap({"do": "to", "id": b.mesh.my_id(), "name": "Fold", "linked": true}, clock.ticks_ms())
	model_a.face_tap({"do": "activity_door", "act": "pay"}, clock.ticks_ms())
	check(String(model_a.chat_line(clock.ticks_ms()).get("text", "")).contains("no coin")
		and a.tick(clock.ticks_ms()).exchange == null and a.actions.wallet.balance(a.mesh.my_id()) == 0,
		"a payment attempt with no coin shows one plain line and moves nothing")
	var feed: Dictionary = {"kind": "sensed", "line": 3, "act": "walk", "source": "motion",
		"addon": "body", "frame": a.last_tick.frame, "completion_id": "pay-pair-fund"}
	check(a.actions.commit(feed, clock.ticks_ms()).ok, "A22 has one coin from a sensed act")
	beat()
	model_a.update(a.last_tick, clock.ticks_ms())
	model_a.face_tap({"do": "activity_door", "act": "pay"}, clock.ticks_ms())
	face_a.show_view(model_a.face_view(6), 1.0)
	check(face_a._pay_drawn == "choose", "Share draws the pay picker state")
	model_a.face_tap({"do": "pay_skill", "i": 0}, clock.ticks_ms())
	model_a.update(a.tick(clock.ticks_ms()), clock.ticks_ms())
	face_a.show_view(model_a.face_view(6), 1.0)
	check(a.last_tick.exchange.step == "confirm" and a.actions.wallet.balance(a.mesh.my_id()) == 1
		and face_a._pay_drawn == "confirm",
		"the picker request holds its coin and draws confirm until confirmation")
	model_a.face_tap({"do": "exch_confirm"}, clock.ticks_ms())
	air.flush()
	beat(3)
	model_a.update(a.last_tick, clock.ticks_ms())
	model_b.update(b.last_tick, clock.ticks_ms())
	face_a.show_view(model_a.face_view(6), 1.0)
	face_b.show_view(model_b.face_view(6), 1.0)
	check(face_a._pay_drawn == "done" and face_b._pay_drawn == "done",
		"both phones draw pay done after the payment settles")
	face_a.free()
	face_b.free()
	check(a.last_tick.exchange.done and a.actions.skill_store.by_name("wave").get("from_id") == b.mesh.my_id(),
		"the paid skill reaches A22 with Fold provenance")
	check(a.last_tick.skills.any(func(row: Dictionary) -> bool: return String(row.get("name", "")) == "wave" and bool(row.get("available", false))),
		"A22's live skill list contains the purchased skill")
	check(a.actions.wallet.balance(a.mesh.my_id()) == 0 and b.actions.wallet.balance(b.mesh.my_id()) == 1,
		"one signed coin moves from A22 to Fold after wallet sync")
	var payments: Array = a.actions.wallet.entries().filter(func(e: Dictionary) -> bool: return String(e.get("kind", "")) == "pay")
	check(payments.size() == 1 and bool(a.actions.wallet.status(String(payments[0].id)).get("moves", false)),
		"the wallet has one moving signed payment")
	var path_a: String = String(a.actions.wallet.path)
	var path_b: String = String(b.actions.wallet.path)
	for r: Object in [a, b]:
		r.close()
		rings.erase(r)
	var reopened_a = new_ring(0, true)
	var reopened_b = new_ring(1, true)
	beat(5)
	check(reopened_a.actions.wallet.balance(reopened_a.mesh.my_id()) == 0
		and reopened_b.actions.wallet.balance(reopened_b.mesh.my_id()) == 1,
		"both signed balances survive wallet restart")
	check(FileAccess.file_exists(path_a) and FileAccess.file_exists(path_b), "both wallet files remain under the isolated test user folder")
	check(reopened_a.actions.skill_store.by_name("wave").get("from_id") == reopened_b.mesh.my_id(), "the held skill survives restart")
	var replay: Dictionary = reopened_a.actions.skill_exchange.request(reopened_b.mesh.my_id(), "wave")
	check(not bool(replay.get("ok", false)) and String(replay.get("reason", "")) == "skill name already used"
		and reopened_a.actions.wallet.balance(reopened_a.mesh.my_id()) == 0,
		"restart and replay cannot buy the already held skill a second time: %s" % replay)
	var reopened_payments: Array = reopened_a.actions.wallet.entries().filter(func(e: Dictionary) -> bool: return String(e.get("kind", "")) == "pay")
	check(reopened_payments.size() == 1 and reopened_b.actions.wallet.balance(reopened_b.mesh.my_id()) == 1,
		"replay leaves exactly one coin at the seller")
	for r: Object in rings.duplicate():
		r.close()
	rings.clear()
	_remove_test_tree(ProjectSettings.globalize_path(dir))


func _remove_test_tree(path: String) -> void:
	var folder: DirAccess = DirAccess.open(path)
	if folder == null:
		return
	folder.include_hidden = true
	for child: String in folder.get_directories():
		_remove_test_tree(path.path_join(child))
	for file: String in folder.get_files():
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)
