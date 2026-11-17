extends "res://tests/integration/test_wiring_mesh.gd"
## TEACH between two phones, on the real code: two signed Mesh peers over the simulated air.
## The Fold records a real skill (Learn's own record and Save), the A22 buys it for one coin
## (Share's exchange), then practises it on Teach. A non-matching motion stream recognises
## nothing and tells the seller nothing; a matching one, held at 0.7 for 2 s, is recognised:
## the A22 sends a signed "recognised" ack, the Fold logs it and draws the dot on its Teach
## face. Practising feeds Hexy once a local day, across a restart. The proof lines are read
## from Proof.tail (what a phone would have printed).
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const FaceTeach = preload("res://ui/faces/face_teach_comb.gd")  # (gd6) the retired comb still draws the practice

var _mode: String = "none"
## The chat line right after the centre was touched (the line the person reads).
var _start_line: String = ""
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


## The motion the phones read: a still table, or the steady sweep the toy pack tells from rest
## (the same stream tests/integration/test_learn_teach.gd records and practises).
func _motion() -> Dictionary:
	if _mode == "none":
		return {}
	var j: float = 0.08
	var accel: Vector3 = Vector3(_rng.randfn(0.0, j), -9.6 + _rng.randfn(0.0, j), _rng.randfn(0.0, j))
	var gyro: Vector3 = Vector3(_rng.randfn(0.0, j * 0.4), _rng.randfn(0.0, j * 0.4), _rng.randfn(0.0, j * 0.4))
	if _mode == "wave":
		var s: float = float(clock.ticks_ms() - 89_990_000) / 1000.0
		accel += Vector3(3.0 * s, 0.0, 0.0)
		gyro.z += 1.0 * s
	return {"accel": accel, "gyro": gyro}


func _sense(r: Object) -> void:
	r.has_motion_sensors = true
	r.actions.live.has_motion_sensors = true
	r.actions.live.motion_provider = Callable(self, "_motion")


## Run `seconds` of rows at 16 Hz on every ring, a ring tick each second, the air flushed;
## `model` (a ScreenModel on `a`) reads each tick and draws Teach, which passes a held step itself.
func _drive(seconds: float, mode: String, model: Object = null, face: Object = null, who: int = 0) -> void:
	_mode = mode
	var end: int = clock.ticks_ms() + int(seconds * 1000.0)
	var next_tick: int = clock.ticks_ms() + 1000
	while clock.ticks_ms() < end:
		clock.advance_ms(63)
		var now: int = clock.ticks_ms()
		for r: Object in rings:
			r.actions.live.poll(now)
		if now >= next_tick:
			next_tick += 1000
			_tick_all(model, face, who)
	_tick_all(model, face, who)


func _tick_all(model: Object, face: Object, who: int) -> void:
	var now: int = clock.ticks_ms()
	for r: Object in rings:
		r.tick(now)
	air.flush()
	if model != null:
		model.update(rings[who].last_tick, now)
		var v: Dictionary = model.face_view(3)
		if face != null:
			face.show_view(v, 1.0)


func _said(pattern: String) -> Array:
	var re: RegEx = RegEx.create_from_string(pattern)
	return ProofScript.tail.filter(func(l: String) -> bool: return re.search(l) != null)


func _recognised_feeds(r: Object) -> int:
	var n: int = 0
	var feeds: Variant = r.journal.feeds_since(0)
	if feeds is Array:
		for receipt: Dictionary in feeds:
			if String(receipt.get("act", "")).begins_with("recognised:") and receipt.has("feed"):
				n += 1
	return n


func _practise(model: Object, face: Object, name: String, seconds: float, mode: String = "wave") -> void:
	var a: Object = rings[0]
	model.update(a.last_tick, clock.ticks_ms())
	var v: Dictionary = model.face_view(3)
	var at: int = -1
	for i in range((v.dots as Array).size()):
		if String((v.dots as Array)[i].name) == name:
			at = i
	check(at >= 0, "Teach lists %s as a dot of the practice log" % name)
	model.face_tap({"do": "teach_pick", "i": at}, clock.ticks_ms())
	v = model.face_view(3)
	check(String(v.name) == name, "a dot picks %s as the skill in hand" % name)
	model.face_tap({"do": "skill", "row": v.chosen}, clock.ticks_ms())
	_start_line = String(model.chat_line(clock.ticks_ms()).text)
	_drive(seconds, mode, model, face)


func run_case() -> void:
	_rng.seed = 7
	ProofScript.tail.clear()
	var spec: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://phone_proofs/teach.json"))
	var slow: bool = false
	if spec is Dictionary and (spec as Dictionary).get("steps") is Array:
		for step: Variant in (spec as Dictionary).steps:
			var op: Variant = (step as Dictionary).get("do")
			if op is Array and (op as Array).size() == 2 and (op as Array)[0] == "wait" and float((op as Array)[1]) >= 10.0 \
					and String((step as Dictionary).get("name", "")).to_lower().contains("owner"):
				slow = true
	check(slow, "phone_proofs/teach.json is valid and has an owner step of at least 10 s")
	var a = new_ring(0, true)
	var b = new_ring(1, true)
	_sense(a)
	_sense(b)
	beat(3)
	_drive(2.0, "still")
	# The Fold records a real skill with Learn's own road and saves it.
	check(b.act("learn_record_start", {"need": "body"}).ok, "Fold starts recording")
	_drive(4.0, "wave")
	check(b.act("learn_record_finish").ok, "Fold stops")
	var saved: Dictionary = b.act("learn_record_save", {"name": "wave"})
	check(saved.ok, "Fold saves the recorded skill: %s" % saved.get("reason", ""))
	_drive(3.0, "still")
	check(a.last_tick.peers[0].skills.has("wave"), "A22 sees the Fold's advert")
	# The A22 buys it with one coin (Share's exchange).
	var feed: Dictionary = {"kind": "sensed", "line": 3, "act": "walk", "source": "motion",
		"addon": "body", "frame": a.last_tick.frame, "completion_id": "teach-pair-fund"}
	check(a.actions.commit(feed, clock.ticks_ms()).ok, "A22 has one coin")
	_drive(1.0, "still")
	check(a.act("skill_request", {"peer": b.mesh.my_id(), "name": "wave"}).ok and a.act("skill_confirm").ok, "A22 asks for the skill and confirms")
	_drive(4.0, "still")
	var held: Dictionary = a.actions.skill_store.by_name("wave")
	check(held.get("from_id") == b.mesh.my_id() and not String(held.get("origin_id", "")).is_empty(), "A22 holds the Fold's skill with provenance")
	check(a.last_tick.teach_dots.size() == 1 and a.last_tick.teach_dots[0].held and a.last_tick.teach_dots[0].days < 0.0
		and a.last_tick.teach_dots[0].taught == 0, "the practice log has a never-practised dot for the bought skill")
	check(b.last_tick.teach_dots.size() == 1 and not b.last_tick.teach_dots[0].held and b.last_tick.teach_dots[0].taught == 0,
		"the Fold's dot is its own skill, recognised by nobody yet")
	# A22's Teach face (the real model and the real face).
	var model_a = ScreenModel.new()
	model_a.ring = a
	model_a.state = 3
	var face_a = FaceTeach.new()
	face_a.size = Vector2(360, 360)
	var model_b = ScreenModel.new()
	model_b.ring = b
	model_b.state = 3
	var face_b = FaceTeach.new()
	face_b.size = Vector2(360, 360)
	# A STILL phone: no movement shown matches, nothing is recognised, the seller hears nothing.
	_practise(model_a, face_a, "wave", 6.0, "still")
	check(not _said("teach_start wave").is_empty(), "teach_start is logged")
	var lane_v: Dictionary = model_a.face_view(3)
	var shown: Array = lane_v.demo
	var span: float = 0.0
	if shown.size() == 6:
		for k in 6:
			var lane: Array = shown[k]
			span = maxf(span, float(lane.max()) - float(lane.min()))
	check(shown.size() == 6 and (shown[0] as Array).size() == 32 and span > 0.2,
		"the movement shown is the stored step's own window: 6 lanes of 32, not flat")
	check(_start_line.contains("once a day"), "the once-a-day rule is said on the screen the first time: %s" % _start_line)
	check(face_a._demo_told.begins_with("wave"), "Teach draws the movement")
	check(a.actions.skill_relations.counts(b.mesh.my_id()).learned == 0 and _said("teach_recognised").is_empty()
		and b.actions.skill_relations.counts(a.mesh.my_id()).taught == 0, "a non-matching stream recognises nothing and tells the seller nothing")
	check(a.act("teach_practice_skip").ok, "the still practice is skipped (no credit)")
	check(a.actions.practice.teach_state(clock.ticks_ms()) == null, "skip closes the practice")
	_drive(2.0, "still", model_a, face_a)
	check(_said("teach_feed").is_empty() and _recognised_feeds(a) == 0, "a skipped practice feeds nothing")
	# The OWNER MOVES: the matching stream, held at 0.7 for 2 s, is recognised.
	_practise(model_a, face_a, "wave", 8.0)
	check(not _said("teach_match wave score=0\\.[7-9][0-9]? held_ms=[0-9]+").is_empty()
		or not _said("teach_match wave score=1\\.00 held_ms=[0-9]+").is_empty(), "teach_match is logged at 0.7 or more")
	var feeds_a: Array = _said("teach_feed wave fed=true reason=first today")
	check(feeds_a.size() == 1, "teach_feed fed=true the first time today: %s" % str(_said("teach_feed")))
	var sent: Array = _said("teach_recognised wave to=%s sent" % b.mesh.my_id().left(8))
	var heard: Array = _said("teach_recognised wave to=%s heard" % a.mesh.my_id().left(8))
	check(sent.size() == 1 and heard.size() == 1, "the recognised ack is sent by the A22 and heard by the Fold once each: %s" % str(ProofScript.tail))
	check(a.actions.skill_relations.counts(b.mesh.my_id()).learned == 1 and b.actions.skill_relations.counts(a.mesh.my_id()).taught == 1,
		"both phones keep the signed recognition")
	_drive(2.0, "still", model_a, face_a)
	check(a.actions.skill_relations.acknowledged(b.mesh.my_id(), String(held.origin_id)), "the Fold's ack reached the A22")
	check(b.last_tick.teach_dots[0].taught == 1 and a.last_tick.teach_dots[0].days >= 0.0 and a.last_tick.teach_dots[0].days < 1.0,
		"the Fold's dot counts the learner; the A22's dot is practised today")
	_drive(1.0, "still", model_b, face_b, 1)
	check(face_b._dots_told.has("wave|1"), "the Fold draws the dot of the skill a learner recognised")
	check(face_a._dots_told.has("wave|0"), "the A22 draws its practice dot")
	# ONCE A DAY: a second recognition the same day is signed, sent, and feeds nothing.
	_practise(model_a, face_a, "wave", 8.0)
	check(not _said("teach_feed wave fed=false reason=practising feeds Hexy once a day").is_empty(), "teach_feed fed=false the second time today")
	check(_recognised_feeds(a) == 1, "one recognised feed in the journal")
	check(_said("teach_recognised wave to=%s sent" % b.mesh.my_id().left(8)).size() == 1, "the ack is not sent twice")
	# A restart keeps the rule: the same local day feeds nothing and the sentence is not said again.
	var path_a: String = String(a.receipts.path)
	for r: Object in [a, b]:
		r.close()
		rings.erase(r)
	var a2 = new_ring(0, true)
	var b2 = new_ring(1, true)
	_sense(a2)
	_sense(b2)
	beat(3)
	_drive(3.0, "still")
	var model_a2 = ScreenModel.new()
	model_a2.ring = a2
	model_a2.state = 3
	_practise(model_a2, face_a, "wave", 8.0)
	check(_said("teach_feed wave fed=false reason=practising feeds Hexy once a day").size() == 2, "after a restart the same day still feeds nothing")
	check(_recognised_feeds(a2) == 1 and not _start_line.contains("once a day"), "still one recognised feed after a restart, and the rule is not said again")
	check(FileAccess.file_exists(path_a + ".teach.json"), "the told flag is kept beside the receipts")
	# The next local day feeds again.
	clock.advance_ms(86_400_000)
	_drive(3.0, "still")
	_practise(model_a2, face_a, "wave", 8.0)
	var last_feed: Array = _said("teach_feed wave")
	check(String(last_feed[last_feed.size() - 1]).find("once a day") < 0, "the next local day practice may feed again: %s" % last_feed[last_feed.size() - 1])
	face_a.free()
	face_b.free()
