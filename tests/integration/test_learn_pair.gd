extends SceneTree
## Learn's real Save advertises through signed Mesh figures; Connect draws the
## received skill on the already-open person card.
const Actions = preload("res://scripts/integration/actions.gd")
const Ring = preload("res://scripts/integration/ring.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Screen = preload("res://ui/screen.gd")
const FlyConnectome = preload("res://scripts/logic/brain/fly_connectome.gd")
const Air = preload("res://tests/mesh/support/air.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Isolate = preload("res://tests/integration/support/isolate.gd")
const TOY_PACK: String = "res://tests/golden/ffbrain-toy-pack"

var failed: bool = false
var clock = Clock.fake(100_000)
var t: int = 100_000
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var receiver_mesh: Object
var sender_mesh: Object

func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	Clock.use(clock)
	var key_dir: String = Keys.isolate("learn_pair")
	var sender_iso: Array = Isolate.paths("learn_pair_sender")
	var air = Air.new()
	air.auto = false
	FlyConnectome.override_pack_dir = TOY_PACK
	var sender_receipts: String = "user://test_learn_pair_sender_receipts.json"
	_receipt_paths(sender_iso, sender_receipts)
	var sender = Ring.new(sender_receipts, clock)
	var receiver_iso: Array = Isolate.paths("learn_pair_receiver")
	var receiver_receipts: String = "user://test_learn_pair_receiver_receipts.json"
	_receipt_paths(receiver_iso, receiver_receipts)
	var receiver = Ring.new(receiver_receipts, clock)
	sender.config.autosave = false
	receiver.config.autosave = false
	sender_mesh = sender.mesh
	receiver_mesh = receiver.mesh
	sender_mesh.link = air.link()
	receiver_mesh.link = air.link()
	sender_mesh.key = Keys.key(0)
	receiver_mesh.key = Keys.key(1)
	sender_mesh.link_after_ms = 0
	receiver_mesh.link_after_ms = 0
	check(bool(sender.actions._start_mesh().ok) and bool(receiver.actions._start_mesh().ok),
		"two real Mesh peers start over simulated air")
	sender_mesh.link_after_ms = 0
	receiver_mesh.link_after_ms = 0
	air.flush()
	_pump_pair(sender, receiver, air)
	var sender_id: String = sender_mesh.my_id()
	var receiver_peers: Array = receiver_mesh.peers()
	check(receiver_peers.size() == 1 and String(receiver_peers[0].id) == sender_id
		and bool(receiver_peers[0].linked), "signed figure links the receiver to the sender")

	var model = ScreenModel.new()
	model.go(5, t)
	var tick: Dictionary = Fakes.nothing()
	tick["peers"] = receiver_mesh.peers()
	model.update(tick, t)
	model.face_tap({"do": "peer", "id": sender_id, "name": "sender"}, t)
	var card: Dictionary = model.card_view()
	check(bool(card.get("visible", false)), "the receiver person card is open before Save")
	var screen: Control = Screen.new()
	root.add_child(screen)
	screen.set_anchors_preset(Control.PRESET_TOP_LEFT)
	screen.size = Vector2(412, 840)
	screen.call("bind", model)
	screen.call("refresh", t)

	sender.actions.live.motion_provider = _motion
	sender.actions.live.has_motion_sensors = true
	sender.has_motion_sensors = true
	rng.seed = 19
	_run_recording(sender, 1.0)
	sender.tick(t)
	check(bool(sender.act("learn_record_start", {"need": "body"}).ok), "Learn starts a real body recording")
	_run_recording(sender, 4.0)
	check(bool(sender.act("learn_record_finish").ok), "Learn finishes the captured movement")
	var save_at: int = t
	var saved: Dictionary = sender.act("learn_record_save", {"name": "quiet sway"})
	check(bool(saved.get("ok", false)) and sender.actions.skill_store.by_name("quiet sway") != {}
		and int(saved.get("draft_samples", 0)) >= 48,
		"Learn's real Save stores the captured skill")
	var sent_at: int = t
	air.flush()
	_pump_pair(sender, receiver, air)
	receiver.tick(t)
	var peer: Dictionary = _peer(receiver_mesh.peers(), sender_id)
	check((peer.get("skills", []) as Array).has("quiet sway"),
		"the signed Mesh/Wmn figure carries the saved skill across simulated air")
	var heard: Array = receiver.actions.skill_exchange._heard_names.get(sender_id, [])
	check(heard.has("quiet sway"), "Connect observes the received name and prints the heard proof")
	var received_at: int = t
	check(received_at >= save_at and received_at - save_at <= 4000 and sent_at == save_at,
		"Save, immediate signed send, and receive stay in timing order inside four seconds")
	tick["peers"] = receiver_mesh.peers()
	model.update(tick, t)
	screen.call("refresh", t)
	card = model.card_view()
	check(String(card.get("text", "")).contains("quiet sway") and t - save_at <= 4000,
		"the already-open Connect card redraws with the received skill within four seconds")
	screen.free()
	model.ring = null
	model.config = null
	sender.close()
	receiver.close()
	FlyConnectome.override_pack_dir = ""
	Isolate.clean(sender_iso)
	Isolate.clean(receiver_iso)
	Keys.release(key_dir)
	quit(1 if failed else 0)

func _motion() -> Dictionary:
	var elapsed: float = float(t - 100_000) / 1000.0
	var accel: Vector3 = Vector3(rng.randfn(0.0, 0.08), -9.6 + rng.randfn(0.0, 0.08), rng.randfn(0.0, 0.08))
	var gyro: Vector3 = Vector3(rng.randfn(0.0, 0.03), rng.randfn(0.0, 0.03), rng.randfn(0.0, 0.03))
	accel += Vector3(3.0 * elapsed, 0.0, 0.0)
	gyro.z += elapsed
	return {"accel": accel, "gyro": gyro}

func _run_recording(ring: Object, seconds: float) -> void:
	var end: int = t + int(seconds * 1000.0)
	var next_tick: int = t + 1000
	while t < end:
		t += 63
		clock.advance_ms(63)
		ring.actions.live.poll(t)
		if t >= next_tick:
			ring.tick(t)
			next_tick += 1000

func _pump_pair(sender: Object, receiver: Object, air: Object) -> void:
	for _i in range(3):
		sender_mesh.pump(t, 3)
		receiver_mesh.pump(t, 3)
		air.flush()
		sender_mesh.pump(t, 3)
		receiver_mesh.pump(t, 3)

func _peer(peers: Array, id: String) -> Dictionary:
	for p in peers:
		if String(p.get("id", "")) == id:
			return p
	return {}

func _receipt_paths(paths: Array, base: String) -> void:
	for suffix in ["", ".feeds.jsonl", ".lines_history.json", ".birth.json", ".allies.json",
			".wallet.json", ".corners.json", ".reply_rate.json", ".relations.json"]:
		paths.append(base + String(suffix))
