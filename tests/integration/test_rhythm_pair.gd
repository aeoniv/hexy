extends SceneTree
## Two linked phones take the rhythm offer through the real Together and
## ActSession holders. The existing Tangle rule mints once per line and day.

const Together = preload("res://scripts/integration/together.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")

class Air:
	extends RefCounted
	var by_id: Dictionary = {}
	var queue: Array = []

	func flush() -> void:
		while not queue.is_empty():
			var row: Dictionary = queue.pop_front()
			if by_id.has(row.to):
				by_id[row.to].wallet_heard.emit(row.from, row.msg)


class Wire:
	extends RefCounted
	signal wallet_heard(id: String, msg: Dictionary)
	signal linked(id: String)
	signal pumped(now_ms: int)
	var key: CryptoKey
	var id: String = ""
	var air: Air
	var now: int = 100000
	var who: Array = []
	var peers: Dictionary = {}

	func room_time() -> Dictionary:
		return {"ready": who.size() >= 2, "instant_ms": now if who.size() >= 2 else null}

	func gathering() -> Dictionary:
		return {"gathered": who.size() >= 2, "who": who.duplicate(), "count": who.size()}

	func is_linked(peer: String) -> bool:
		return peers.has(peer)

	func send_wallet(to: String, msg: Dictionary) -> bool:
		if not peers.has(to):
			return false
		air.queue.append({"from": id, "to": to, "msg": msg.duplicate(true)})
		return true


class Host:
	extends RefCounted
	const Wallet = preload("res://scripts/logic/journal/tangle.gd")
	var wallet = null
	var reports: Array = []
	var happened: int = 0

	func _init(key: CryptoKey) -> void:
		wallet = Wallet.new("", key, "")

	func together_cadence() -> Variant:
		return 100.0

	func together_steps(_from_ms: float, _to_ms: float) -> Array:
		return []

	func together_journal(entry: Dictionary) -> Dictionary:
		reports.append(entry.duplicate(true))
		if bool(entry.get("feeds", false)):
			wallet.mint(entry, {"frame": "local_day", "day": 20261015})
		return {"ok": true}

	func together_happened() -> void:
		happened += 1


class Ring:
	extends RefCounted
	var together = null

	func act(id: String, args: Dictionary) -> Dictionary:
		match id:
			"act_start": return together.start(String(args.get("kind", "")), args.get("args", {}) if args.get("args") is Dictionary else {})
			"act_join": return together.join(String(args.get("by", "")))
			"act_leave": return together.leave()
			"act_stop": return together.stop()
		return {"ok": false, "reason": "not built: " + id}


var bad: bool = false


func check(ok: bool, what: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + what)
	if not ok:
		bad = true


func _initialize() -> void:
	var air := Air.new()
	var dir: String = Keys.isolate("rhythm_pair")
	var phones: Array = []
	for i in range(2):
		var mesh := Wire.new()
		mesh.key = Keys.key(i)
		mesh.air = air
		var host := Host.new(mesh.key)
		var hold = Together.new(mesh, dir.path_join("p%d.allies.json" % i), host)
		var ring := Ring.new()
		ring.together = hold
		var model = ScreenModel.new()
		model.ring = ring
		model.state = 6
		var phone: Dictionary = {"mesh": mesh, "host": host, "hold": hold, "model": model, "buzz": []}
		hold.buzz = func(ms: int) -> bool:
			phone.buzz.append([mesh.now, ms])
			return true
		hold.voice = func(_line: String) -> bool: return true
		check(hold.tick(mesh.now) is Dictionary, "session is built")
		mesh.id = hold.session.my_id()
		air.by_id[mesh.id] = mesh
		phones.append(phone)
	var a: Dictionary = phones[0]
	var b: Dictionary = phones[1]
	a.mesh.who = [a.mesh.id]
	check(not bool(a.hold.start("rhythm").ok), "a lone phone cannot start")
	a.mesh.who = [a.mesh.id, b.mesh.id]
	b.mesh.who = a.mesh.who.duplicate()
	a.mesh.peers[b.mesh.id] = true
	b.mesh.peers[a.mesh.id] = true
	_update_model(a, b)
	_update_model(b, a)
	a.model.face_tap({"do": "to", "id": b.mesh.id, "name": "Fold"}, 100000)
	check(String(a.model.face_view(6).get("selected_peer", "")) == b.mesh.id, "Share picks the linked peer")
	a.model.face_tap({"do": "activity_door", "act": "rhythm"}, 100000)
	var started: Dictionary = a.hold.session.current(100000)
	check(String(started.get("kind", "")) == "rhythm", "Share's rhythm door starts the pair")
	air.flush()
	var offer: Dictionary = b.hold.tick(100000)
	check(offer.phase == "offered" and offer.offer is Dictionary and String(offer.offer.by) == a.mesh.id, "b holds a join offer")
	_update_model(b, a)
	b.model.face_tap({"do": "join_offer"}, 100000)
	check(b.hold.session.allies().has(a.mesh.id), "Fold joins from Share's offer")
	air.flush()
	var ta: Dictionary = a.hold.tick(100000)
	var tb: Dictionary = b.hold.tick(100000)
	check(ta.phase == "counting" and tb.phase == "counting" and ta.count == tb.count and ta.roster.size() == 2,
		"both count down with two members")
	var at: int = int(started.at)
	check(int(b.hold.session.current(100000).at) == at, "both hold the signed start instant")
	for phone: Dictionary in phones:
		phone.mesh.now = at + 16
	check(a.hold.pulse_rhythm() and b.hold.pulse_rhythm(), "both foreground frames buzz near the room instant")
	var ga: Dictionary = a.hold.tick(at + 16)
	var gb: Dictionary = b.hold.tick(at + 16)
	check(ga.phase == "running" and gb.phase == "running" and ga.go and gb.go and not ga.buzz and not gb.buzz,
		"shell ticks start both phones without a second buzz")
	check(a.buzz == [[at + 16, Together.BUZZ_MS]] and b.buzz == a.buzz, "both buzz on the first beat within 50 ms")
	for phone: Dictionary in phones:
		phone.mesh.now = at + Together.RHYTHM_LEN_MS
		hold_end(phone)
	air.flush()
	for phone: Dictionary in phones:
		check(phone.host.reports.size() == 1 and String(phone.host.reports[0].act) == "together rhythm", "one report on each phone")
		check((phone.host.reports[0].evidence.roster as Array).size() == 2 and not (phone.host.reports[0].evidence.result as Dictionary).is_empty(),
			"each journal feed has the pair roster and a sensed result")
		check((phone.hold.session.results(int(phone.mesh.now)) as Dictionary).size() == 2, "both reports reach each phone")
		check(phone.host.wallet.balance(phone.host.wallet.me) == 1, "one coin on each phone")
		phone.hold.tick(at + Together.RHYTHM_LEN_MS + 50)
		check(phone.host.reports.size() == 1 and phone.host.wallet.balance(phone.host.wallet.me) == 1,
			"repeat ticks neither report nor mint again")
		phone.hold.close()
	quit(1 if bad else 0)


func hold_end(phone: Dictionary) -> void:
	phone.hold.tick(int(phone.mesh.now))


func _update_model(phone: Dictionary, other: Dictionary) -> void:
	var tk: Dictionary = Fakes.nothing()
	tk.merge({"mesh": {"state": "on", "why": null, "allow": false},
		"peers": [{"id": other.mesh.id, "name": "Fold", "band": "here", "wedge": null, "hops": 1,
			"direct": true, "linked": true, "via": "", "skills": []}],
		"room_time": phone.mesh.room_time(), "together": phone.hold.tick(int(phone.mesh.now)),
		"together_seams": phone.hold.seams()}, true)
	phone.model.update(tk, int(phone.mesh.now))
