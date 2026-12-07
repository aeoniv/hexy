extends SceneTree
## OWN TEST (2026-12-07, owner: "the other phone always answers before its camera takes the
## picture"; A22 build ac830cb2 armed 0.8 s after its offer and kept a lone photo). Two phones
## (together.gd on the stand-in air of test_shot_wire.gd), the shot's ask before any act:
##   - the tap asks (shot_wait): no act, no camera on either phone; the starter's line says it waits
##   - the asked phone holds the offer (yes / no) and warms no camera, past the old instant too
##   - its yes (shot_yes_sent -> shot_yes_heard): the act starts NOW, its instant the usual lead
##     from the yes; the asked phone joins it (shot_yes_join) and only then both cameras warm
##   - its no: shot_declined_all on the starter, no act, no photo
##   - nobody answers within the offer's lapse: shot_wait_lapsed, no act, no photo
##   - the starter's stop while waiting: shot_wait_cancelled

const Together = preload("res://scripts/integration/together.gd")
const ShotGate = preload("res://scripts/logic/mesh/shot_gate.gd")
const IxCap = preload("res://scripts/logic/senses/adapters/ixcap_adapter.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")
const Proof = preload("res://scripts/logic/floor/proof.gd")
const W = preload("res://tests/integration/test_shot_wire.gd")

var failed: bool = false
var air = W.Air.new()
var phones: Array = []
var room: int = 0


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	var dir: String = Keys.isolate("shot_ask_pair")
	for i in range(2):
		var mesh = W.Wire.new()
		mesh.key = Keys.key(i)
		mesh.air = air
		var hold = Together.new(mesh, dir.path_join("p%d.allies.json" % i), W.Host.new())
		var cap = W.FakeCap.new()
		cap.dir = dir.path_join("cam%d" % i)
		DirAccess.make_dir_recursive_absolute(cap.dir)
		cap.tag = "a" if i == 0 else "b"
		cap.local = func() -> int: return room
		var clk = W.FakeClock.new()
		var door = IxCap.new(cap)
		door.bind_deps(func(_k: String) -> bool: return true, clk, func() -> int: return room)
		hold.camera = door
		hold.moments_dir = dir.path_join("moments%d" % i)
		hold.voice = func(_line: String) -> bool: return true
		hold.buzz = func(_ms: int) -> bool: return true
		hold.tick(0)
		mesh.id = String(hold.session.my_id())
		air.meshes[mesh.id] = mesh
		phones.append({"mesh": mesh, "hold": hold, "cap": cap})
	for ph: Dictionary in phones:
		for other: Dictionary in phones:
			if other != ph:
				ph.mesh.links[other.mesh.id] = true
		ph.mesh.who = phones.map(func(p: Dictionary) -> String: return p.mesh.id)
	check(bool(phones[0].hold.session.ask_shots), "the product's Together asks every shot")
	_test_yes()
	_test_no()
	_test_lapse()
	_test_stop()
	for ph: Dictionary in phones:
		ph.hold.close()
	quit(1 if failed else 0)


func _id(i: int) -> String:
	return String(phones[i].mesh.id)


func _step(t: int) -> Array:
	room = t
	var out: Array = []
	air.flush()
	for ph: Dictionary in phones:
		ph.mesh.clock = {"ready": true, "instant_ms": t}
	for ph: Dictionary in phones:
		out.append(ph.hold.tick(t))
	for ph: Dictionary in phones:
		ph.cap.tick()
	air.flush()
	return out


func _proofs(mark: int, word: String) -> Array:
	var out: Array = []
	for i in range(mark, Proof.tail.size()):
		if String(Proof.tail[i]).contains(word):
			out.append(String(Proof.tail[i]))
	return out


func _texts(tg: Variant) -> Array:
	return ((tg as Dictionary).get("lines", []) as Array).map(func(l: Dictionary) -> String: return String(l.text)) if tg is Dictionary else []


func _test_yes() -> void:
	var a: Dictionary = phones[0]
	var b: Dictionary = phones[1]
	_step(100000)
	Proof.tail.clear()
	var mark: int = 0
	var r: Dictionary = a.hold.start("shot", {"peer": _id(1)})
	check(bool(r.ok) and not _proofs(mark, "shot_wait id=").is_empty(), "the tap asks: shot_wait (%s)" % str(r))
	var tg: Array = _step(100000)
	check(a.hold.session.current(100000).is_empty(), "asked: no act on the starter yet")
	var sw: Variant = (tg[0] as Dictionary).get("shot_wait")
	check(sw is Dictionary and String(sw.peer) == _id(1), "the tick says the starter waits (Share's line and its stop) (%s)" % str(sw))
	check(_texts(tg[0]).any(func(t: String) -> bool: return t.begins_with("shot · waiting for") and t.ends_with("to say yes")),
		"the starter's line says it waits for them (%s)" % str(_texts(tg[0])))
	var offer: Variant = (tg[1] as Dictionary).get("offer")
	check(offer is Dictionary and String(offer.kind) == "shot" and String(offer.by) == _id(0) and String(offer.act).begins_with("ask:"),
		"the asked phone holds the offer: yes / no (%s)" % str(offer))
	check(not _proofs(mark, "shot_ask_heard").is_empty(), "proof: shot_ask_heard")
	# the old instant (tap + lead) passes with no answer: nothing armed, nothing taken
	for t in [101000, 103000, 104500, 105000]:
		_step(t)
	check(a.cap.calls.is_empty() and b.cap.calls.is_empty(), "no camera warmed on either phone before the yes (%s / %s)" % [str(a.cap.calls), str(b.cap.calls)])
	check(_proofs(mark, "shot_arm").is_empty() and _proofs(mark, "shot_prepare").is_empty(), "no shot_arm, no shot_prepare before the yes")
	# the yes at 105000: the act starts from that moment
	var j: Dictionary = b.hold.join(_id(0))
	check(bool(j.ok) and not _proofs(mark, "shot_yes_sent").is_empty(), "the asked phone says yes: shot_yes_sent")
	_step(105000)
	check(not _proofs(mark, "shot_yes_heard").is_empty(), "proof: shot_yes_heard")
	check((a.hold.tick(105000) as Dictionary).get("shot_wait") == null, "the yes ends the wait")
	var cur: Dictionary = a.hold.session.current(105000)
	check(String(cur.get("kind", "")) == "shot" and int(cur.get("at", -1)) == int(ShotGate.instant(105000)),
		"the act starts on the yes, its instant the usual lead from it (%s)" % str(cur.get("at")))
	_step(105050)
	var cb: Dictionary = b.hold.session.current(105050)
	check(String(cb.get("state", "")) == "joined" and not _proofs(mark, "shot_yes_join by=").is_empty() and _proofs(mark, "shot_yes_join")[0].contains("joined=true"),
		"the asked phone joins the shot it said yes to (%s)" % str(_proofs(mark, "shot_yes_join")))
	check(a.cap.calls.has("prepare_lens") and b.cap.calls.has("prepare_lens"), "both cameras warm only after the yes")
	var arms: Array = _proofs(mark, "shot_arm")
	check(arms.size() == 2 and arms.all(func(l: String) -> bool: return int(l.get_slice("lead_ms=", 1).get_slice(" ", 0)) >= 3000),
		"both arm with the usual lead from the yes (%s)" % str(arms))
	for t in [105200, 107000, 108000, 109500, 110500]:
		_step(t)
	check(a.cap.calls.count("record") == 1 and b.cap.calls.count("record") == 1, "both phones take the shot")
	for t in range(111000, 116000, 200):
		_step(t)


func _test_no() -> void:
	var a: Dictionary = phones[0]
	var b: Dictionary = phones[1]
	a.cap.calls.clear()
	b.cap.calls.clear()
	_step(200000)
	Proof.tail.clear()
	var mark: int = 0
	check(bool(a.hold.start("shot", {"peer": _id(1)}).ok), "a second tap asks again")
	_step(200000)
	var l: Dictionary = b.hold.leave()
	check(bool(l.ok) and not _proofs(mark, "shot_decline_sent").is_empty(), "the asked phone says no: shot_decline_sent")
	var tg: Array = _step(200100)
	check(not _proofs(mark, "shot_declined_all id=").is_empty(), "all declined: shot_declined_all")
	check(_texts(tg[0]).any(func(t: String) -> bool: return t.ends_with("said no")), "the starter's line says so (%s)" % str(_texts(tg[0])))
	for t in [201000, 204500, 206000]:
		_step(t)
	check(a.hold.session.current(206000).is_empty() or String(a.hold.session.current(206000).get("kind", "")) != "shot" or int(a.hold.session.current(206000).get("at", 0)) < 200000,
		"declined: no new act")
	check(not a.cap.calls.has("record") and not b.cap.calls.has("record") and a.cap.calls.is_empty(), "declined: no lone photo (%s)" % str(a.cap.calls))


func _test_lapse() -> void:
	var a: Dictionary = phones[0]
	var b: Dictionary = phones[1]
	a.cap.calls.clear()
	b.cap.calls.clear()
	_step(300000)
	Proof.tail.clear()
	var mark: int = 0
	check(bool(a.hold.start("shot", {"peer": _id(1)}).ok), "a third tap asks")
	_step(300000)
	_step(300000 + Together.SHOT_WAIT_MS + 100)
	check(not _proofs(mark, "shot_wait_lapsed id=").is_empty(), "nobody said yes within the lapse: shot_wait_lapsed")
	check(not _proofs(mark, "shot_ask_lapsed id=").is_empty(), "the asked phone's open ask lapses too")
	check(a.cap.calls.is_empty() and b.cap.calls.is_empty(), "lapsed: no camera, no lone photo")
	# a late yes after the lapse starts nothing
	var late: Dictionary = b.hold.join(_id(0))
	_step(300000 + Together.SHOT_WAIT_MS + 200)
	check(_proofs(mark, "shot_yes_heard").is_empty() and a.cap.calls.is_empty(), "a late answer starts nothing (%s)" % str(late))


func _test_stop() -> void:
	var a: Dictionary = phones[0]
	_step(400000)
	Proof.tail.clear()
	var mark: int = 0
	a.hold.start("shot", {"peer": _id(1)})
	check(bool(a.hold.stop().ok) and not _proofs(mark, "shot_wait_cancelled id=").is_empty(), "the starter's stop while waiting: shot_wait_cancelled")
	var tg: Array = _step(400100)
	check(not _proofs(mark, "shot_ask_withdrawn").is_empty() and (tg[1] as Dictionary).get("offer") == null,
		"the asked phone's yes / no goes with the cancel: shot_ask_withdrawn")
	phones[1].hold.join(_id(0))
	_step(400200)
	check(_proofs(mark, "shot_yes_heard").is_empty(), "a yes after the cancel starts nothing")
