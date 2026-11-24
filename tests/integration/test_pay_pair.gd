extends "res://tests/integration/test_wiring_wallet.gd"
## A Share payment crosses the signed mesh envelope, persists on both wallets,
## and cannot be replayed into a second coin or skill.
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const FaceShare = preload("res://ui/faces/face_share.gd")
const SkillExchange = preload("res://scripts/logic/mesh/skill_exchange.gd")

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
	# (build 728) the buyer already holds a skill named "wave": the bought one is kept as "wave 2"
	var own: Dictionary = record.duplicate(true)
	own["id"] = "wave-own"
	check(bool(a.actions.skill_store.add(own).get("ok", false)), "A22 holds its own skill named wave")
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
	# (b201, b200 A22: "a named skill needs a linked Hexy" with the Fold linked) no Hexy touched: the first linked is paid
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
	check(a.last_tick.exchange.done and a.actions.skill_store.by_name("wave 2").get("from_id") == b.mesh.my_id()
		and a.actions.skill_store.by_name("wave").get("id") == "wave-own",
		"the paid skill reaches A22 with Fold provenance, under the free name wave 2 (its own wave kept)")
	check(a.last_tick.skills.any(func(row: Dictionary) -> bool: return String(row.get("name", "")) == "wave 2" and bool(row.get("available", false))),
		"A22's live skill list contains the purchased skill")
	var said_b: Array = []
	for i in 3:
		model_b.update(b.tick(clock.ticks_ms()), clock.ticks_ms())
	for d in model_b.stream_view(clock.ticks_ms()):
		if String(d.get("kind", "")) == "line":
			said_b.append(String(d.text))
	check(said_b.count("paid · 1 coin") == 1, "the seller says its coin once (%s)" % str(said_b))
	# (build 730: the buyer's ask ended in silence) buying the very skill it already holds:
	# refused out loud before any coin moves, never a silent wait
	var outcomes: Array = []
	var grab := func(_p: String, _n: String, outcome: String) -> void: outcomes.append(outcome)
	a.actions.skill_exchange.ended.connect(grab)
	var again_bytes: PackedByteArray = b.actions.skill_exchange._record_bytes("wave")
	a.actions.skill_exchange._finish(b.mesh.my_id(), "re".repeat(32), {"peer": b.mesh.my_id(), "name": "wave",
		"bytes": again_bytes.size(), "hash": SkillExchange._hash(again_bytes), "parts": [again_bytes]})
	air.flush()
	beat(2)
	a.actions.skill_exchange.ended.disconnect(grab)
	check(outcomes == [SkillExchange.WHY_HELD] and a.actions.wallet.balance(a.mesh.my_id()) == 0
		and a.actions.skill_store.by_name("wave 3").is_empty(),
		"the same skill again: refused with its reason, said, no coin moves, nothing kept (%s)" % str(outcomes))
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
	check(reopened_a.actions.skill_store.by_name("wave 2").get("from_id") == reopened_b.mesh.my_id(), "the held skill survives restart")
	var replay: Dictionary = reopened_a.actions.skill_exchange.request(reopened_b.mesh.my_id(), "wave")
	check(not bool(replay.get("ok", false)) and String(replay.get("reason", "")) == "no coin"
		and reopened_a.actions.wallet.balance(reopened_a.mesh.my_id()) == 0,
		"restart and replay cannot buy the already held skill a second time: %s" % replay)
	var reopened_payments: Array = reopened_a.actions.wallet.entries().filter(func(e: Dictionary) -> bool: return String(e.get("kind", "")) == "pay")
	check(reopened_payments.size() == 1 and reopened_b.actions.wallet.balance(reopened_b.mesh.my_id()) == 1,
		"replay leaves exactly one coin at the seller")
	for r: Object in rings.duplicate():
		r.close()
	rings.clear()
	_remove_test_tree(ProjectSettings.globalize_path(dir))
	_stale_pack_and_pace_case()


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


## The first real phone run: Fold sold a skill taught on an earlier brain pack and A22 drew "pay failed" with no
## reason. Here the same record crosses the real signed envelope, the clock moves one second a message as Nearby
## does (0.2-2 s a hop), and the skill is bigger than one piece.
const OLD_PACK: String = "sha256:37b0d5500a3ce03fdb6c4cacbb90edef13dc833323a6466bd9a97ad9c47934d4"

func _stale_pack_and_pace_case() -> void:
	for r: Object in rings.duplicate():
		r.close()
	rings.clear()
	dir = "user://pay_pair_b_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	check(DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir)) == OK, "the second pair folder is isolated under the redirected user profile")
	var a = new_ring(0, true)
	var b = new_ring(1, true)
	beat(3)
	var mb: Object = b.actions.practice.skills._engine(6)
	var values := PackedFloat32Array()
	for ch in 6:
		for t in 32:
			values.append(sin(float(t) * 0.5 + ch) * 6.0)
	mb.teach("tilt#0", values, "yes")
	mb.teach("wave#0", values, "yes")
	var tilt_column: Dictionary = mb.export_skill("tilt#0")
	tilt_column["pack_hash"] = OLD_PACK
	var wave_column: Dictionary = mb.export_skill("wave#0")
	var tilt: Dictionary = {"id": "tilt", "name": "tilt", "senses": ["body"], "channels": 6,
		"steps": 1, "samples": 32, "step_seconds": [2.0], "columns": [tilt_column]}
	var wave: Dictionary = {"id": "wave", "name": "wave", "senses": ["body"], "channels": 6,
		"steps": 1, "samples": 32, "step_seconds": [2.0], "columns": [wave_column], "memo": "x".repeat(20000)}
	check(bool(b.actions.skill_store.add(tilt).get("ok", false)) and bool(b.actions.skill_store.add(wave).get("ok", false)),
		"Fold saves one skill taught on an earlier pack and one on its own pack")
	b.actions.skill_exchange.advert_saved("tilt")
	b.actions.skill_exchange.advert_saved("wave")
	beat(3)
	var heard: Array = a.last_tick.peers[0].skills
	check(heard.has("wave") and not heard.has("tilt"),
		"Fold advertises only the skill its own brain holds; the earlier-pack skill is not for sale: %s" % [heard])
	var feed: Dictionary = {"kind": "sensed", "line": 3, "act": "walk", "source": "motion",
		"addon": "body", "frame": a.last_tick.frame, "completion_id": "pay-pair-b-fund"}
	check(a.actions.commit(feed, clock.ticks_ms()).ok, "A22 has one coin")
	beat()
	var model_a = ScreenModel.new()
	model_a.ring = a
	model_a.state = 6
	var fold: String = b.mesh.my_id()
	# 1. A request for the unsellable skill (an old advert, or a hand-made ask): Fold refuses with its reason; no coin moves.
	check(bool(a.act("skill_request", {"peer": fold, "name": "tilt"}).get("ok", false)) and bool(a.act("skill_confirm", {}).get("ok", false)),
		"A22 asks for the earlier-pack skill")
	beat(3)
	model_a.update(a.last_tick, clock.ticks_ms())
	var x: Dictionary = a.last_tick.exchange
	check(x.step == "failed" and x.done and x.reason == "That skill is not ready to be taught.",
		"Fold's refusal reaches A22 as one plain reason: %s" % [x])
	check(String(model_a.chat_line(clock.ticks_ms()).get("text", "")) == "Hexy · That skill is not ready to be taught.",
		"Share says that one reason line (%s)" % String(model_a.chat_line(clock.ticks_ms()).get("text", "")))
	check(a.actions.wallet.balance(a.mesh.my_id()) == 1 and b.actions.wallet.balance(fold) == 0 and a.actions.skill_store.by_name("tilt").is_empty(),
		"the refused ask moved no coin and saved nothing")
	# 2. A seller that does not check (older build): A22's own gate still refuses, before paying, with its reason.
	b.actions.skill_exchange.compatible = Callable()
	b.actions.skill_exchange.refresh_names()
	check(bool(a.act("skill_request", {"peer": fold, "name": "tilt"}).get("ok", false)) and bool(a.act("skill_confirm", {}).get("ok", false)),
		"A22 asks again, now to a seller that offers it")
	beat(6)
	model_a.update(a.last_tick, clock.ticks_ms())
	x = a.last_tick.exchange
	check(x.step == "failed" and x.reason == "That skill does not fit your brain.", "A22's brain gate names its reason: %s" % [x])
	check(String(model_a.chat_line(clock.ticks_ms()).get("text", "")) == "Hexy · That skill does not fit your brain.",
		"Share says the brain reason once")
	check(a.actions.wallet.balance(a.mesh.my_id()) == 1 and b.actions.wallet.balance(fold) == 0,
		"the brain refusal moved no coin")
	var pays: Array = a.actions.wallet.entries().filter(func(e: Dictionary) -> bool: return String(e.get("kind", "")) == "pay")
	check(pays.is_empty(), "no payment entry was ever signed for the refused skill")
	# 3. The sellable, three-piece skill at the pace of the radio: one message a second, never failed mid-flight.
	var rec_bytes: int = JSON.stringify(b.actions.skill_store.by_name("wave")).to_utf8_buffer().size()
	check(rec_bytes > 2 * 8000, "the record is more than two pieces (%d bytes)" % rec_bytes)
	var model_b = ScreenModel.new()
	model_b.ring = b
	model_b.state = 6
	model_a.face_tap({"do": "to", "id": fold, "name": "Fold", "linked": true}, clock.ticks_ms())
	model_a.update(a.last_tick, clock.ticks_ms())
	model_a.face_tap({"do": "activity_door", "act": "pay"}, clock.ticks_ms())
	var offered: Array = model_a.face_view(6).pay_skills
	check(offered.has("wave"), "A22 sees the sellable skill in the picker: %s" % [offered])
	model_a.face_tap({"do": "pay_skill", "i": offered.find("wave")}, clock.ticks_ms())
	var said: String = String(model_a.chat_line(clock.ticks_ms()).get("text", ""))
	check(said == "Hexy · " + ScreenModel.Share.CONFIRM_SAID and said.contains("confirm") and not said.to_lower().contains("teach"),
		"the confirm prompt says what to touch on Share (%s)" % said)
	model_a.face_tap({"do": "exch_confirm"}, clock.ticks_ms())
	var never_failed: bool = true
	var raw_id: bool = false
	for i in 14:
		clock.advance_ms(1000)
		for r: Object in rings:
			r.tick(clock.ticks_ms())
		air.flush()
		model_a.update(a.last_tick, clock.ticks_ms())
		var ex: Variant = a.last_tick.exchange
		never_failed = never_failed and not (ex is Dictionary and (ex as Dictionary).step == "failed")
		for bubble: Variant in model_a.chat_view(clock.ticks_ms()).bubbles:
			raw_id = raw_id or String((bubble as Dictionary).get("text", "")).contains("skill_confirm")
		if a.actions.skill_store.by_name("wave").is_empty() == false and b.actions.wallet.balance(fold) == 1:
			break
	check(never_failed, "the exchange never showed failed while the record crossed piece by piece")
	check(not raw_id, "no bubble shows a raw action id")
	check(a.actions.skill_store.by_name("wave").get("from_id") == fold and a.actions.wallet.balance(a.mesh.my_id()) == 0
		and b.actions.wallet.balance(fold) == 1, "the three-piece skill arrives and the one coin moves at the radio's pace")
	for r: Object in rings.duplicate():
		r.close()
	rings.clear()
	_remove_test_tree(ProjectSettings.globalize_path(dir))
