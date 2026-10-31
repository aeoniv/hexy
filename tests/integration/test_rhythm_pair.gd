extends SceneTree
## Two linked phones take the rhythm offer through the real Together and
## ActSession holders. The existing Tangle rule mints once per line and day.

const Together = preload("res://scripts/integration/together.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")
const RoomClock = preload("res://scripts/logic/mesh/room_clock.gd")
const SafeWrite = preload("res://scripts/logic/journal/safe_write.gd")
const Proof = preload("res://scripts/logic/floor/proof.gd")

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
	var clock = RoomClock.new()

	func room_time() -> Dictionary:
		return clock.status(now)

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
	var journal_path: String = ""
	var wallet_path: String = ""

	func _init(key: CryptoKey, folder: String) -> void:
		journal_path = folder.path_join("journal.json")
		wallet_path = folder.path_join("wallet.json")
		wallet = Wallet.new("", key, wallet_path)
		wallet.load_web()
		var loaded: Dictionary = SafeWrite.read_json(journal_path)
		if bool(loaded.get("ok", false)) and loaded.get("value") is Array:
			reports = loaded.value

	func together_cadence() -> Variant:
		return 100.0

	func together_steps(_from_ms: float, _to_ms: float) -> Array:
		return []

	func together_journal(entry: Dictionary) -> Dictionary:
		for old: Dictionary in reports:
			if String(old.get("completion_id", "")) == String(entry.get("completion_id", "")):
				return {"ok": false, "duplicate": true}
		reports.append(entry.duplicate(true))
		if not SafeWrite.write_json(journal_path, reports):
			return {"ok": false}
		var coin: Dictionary = {"minted": false, "why": "fed nothing", "balance": wallet.balance(wallet.me)}
		if bool(entry.get("feeds", false)):
			var got: Dictionary = wallet.mint(entry, {"frame": "local_day", "day": 20261015})
			coin = {"minted": bool(got.get("ok", false)), "why": String(got.get("reason", "")), "balance": wallet.balance(wallet.me)}
		return {"ok": true, "coin": coin}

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
	var test_user: String = "user://tests/rhythm_pair_%d" % OS.get_process_id()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(test_user))
	var phones: Array = []
	for i in range(2):
		var mesh := Wire.new()
		mesh.key = Keys.key(i)
		mesh.air = air
		var host := Host.new(mesh.key, test_user.path_join("p%d" % i))
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(test_user.path_join("p%d" % i)))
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
		mesh.clock.reset(mesh.id)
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
	_pair_clocks(a.mesh, b.mesh, 76000)
	check(a.mesh.room_time().ready and b.mesh.room_time().ready
		and a.mesh.room_time().epoch == b.mesh.room_time().epoch
		and absf(float(a.mesh.clock.advertisement().get("bias_ms", 0.0))
			- float(b.mesh.clock.advertisement().get("bias_ms", 0.0))) >= 30.0,
		"both Together holders read the real RoomClock epoch and distinct biases")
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
	_pair_clocks(a.mesh, b.mesh, 100000, 3)
	for phone: Dictionary in phones:
		_set_room_now(phone.mesh, at + 16)
	check(a.hold.pulse_rhythm() and b.hold.pulse_rhythm(), "both foreground frames buzz near the room instant")
	var ga: Dictionary = a.hold.tick(int(a.mesh.now))
	var gb: Dictionary = b.hold.tick(int(b.mesh.now))
	check(ga.phase == "running" and gb.phase == "running" and ga.go and gb.go and not ga.buzz and not gb.buzz,
		"shell ticks start both phones without a second buzz")
	check(a.buzz.size() == 1 and b.buzz.size() == 1 and int(a.buzz[0][1]) == Together.BUZZ_MS
		and int(b.buzz[0][1]) == Together.BUZZ_MS
		and absf(float(a.mesh.room_time().instant_ms) - float(b.mesh.room_time().instant_ms)) < 50.0,
		"both buzz on the first room beat within 50 ms")
	_pair_clocks(a.mesh, b.mesh, 106000 + Together.RHYTHM_LEN_MS - 20000, 10)
	for phone: Dictionary in phones:
		_set_room_now(phone.mesh, at + Together.RHYTHM_LEN_MS)
		hold_end(phone)
	check(a.host.reports.is_empty() and b.host.reports.is_empty()
		and a.host.wallet.balance(a.host.wallet.me) == 0 and b.host.wallet.balance(b.host.wallet.me) == 0,
		"neither phone journals or mints before queued peer reports arrive")
	air.flush()
	for phone: Dictionary in phones:
		phone.hold.tick(int(phone.mesh.now))
	# (ck3) every judged rhythm ends with exactly one coin line on each phone
	var coins: Array = Proof.tail.filter(func(l: String) -> bool: return l.contains("coin_mint") or l.contains("coin_none"))
	check(coins.size() == 2 and coins.all(func(l: String) -> bool: return l.contains("coin_mint") and l.contains("act=rhythm balance=1")),
		"one coin_mint line on each phone %s" % str(coins))
	for phone: Dictionary in phones:
		check(phone.host.reports.size() == 1, "one report on each phone")
		if phone.host.reports.is_empty():
			continue
		check(String(phone.host.reports[0].act) == "together rhythm"
			and (phone.host.reports[0].evidence.roster as Array).size() == 2 and not (phone.host.reports[0].evidence.result as Dictionary).is_empty(),
			"each journal feed has the pair roster and a sensed result")
		check((phone.hold.session.results(int(phone.mesh.now)) as Dictionary).size() == 2, "both reports reach each phone")
		check(phone.host.wallet.balance(phone.host.wallet.me) == 1, "one coin on each phone")
		_set_room_now(phone.mesh, at + Together.RHYTHM_LEN_MS + 50)
		phone.hold.tick(int(phone.mesh.now))
		check(phone.host.reports.size() == 1 and phone.host.wallet.balance(phone.host.wallet.me) == 1,
			"repeat ticks neither report nor mint again")
		check(Proof.tail.filter(func(l: String) -> bool: return l.contains("coin_mint") or l.contains("coin_none")).size() == 2,
			"repeat ticks say no second coin line")
		phone.hold.close()
		var reopened := Host.new(phone.mesh.key, test_user.path_join("p%d" % phones.find(phone)))
		check(reopened.reports.size() == 1 and reopened.wallet.balance(reopened.wallet.me) == 1,
			"journal and wallet survive reopening")
		check(bool(reopened.together_journal(reopened.reports[0]).get("duplicate", false))
			and reopened.wallet.balance(reopened.wallet.me) == 1,
			"the same act id cannot mint after restart")
	_late_join(dir, test_user)
	Keys.release(dir)
	quit(1 if bad else 0)


## (gd6, build 746: the Fold joined late and buzzed 1985 ms off) a late joiner's first buzz is
## the next beat of the shared grid, never more than LATE_BUZZ_MS off.
func _late_join(dir: String, test_user: String) -> void:
	var air := Air.new()
	var phones: Array = []
	for i in range(2):
		var mesh := Wire.new()
		mesh.key = Keys.key(i)
		mesh.air = air
		var host := Host.new(mesh.key, test_user.path_join("late%d" % i))
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(test_user.path_join("late%d" % i)))
		var hold = Together.new(mesh, dir.path_join("late%d.allies.json" % i), host)
		var phone: Dictionary = {"mesh": mesh, "host": host, "hold": hold, "buzz": []}
		hold.buzz = func(ms: int) -> bool:
			phone.buzz.append([mesh.now, ms])
			return true
		hold.voice = func(_line: String) -> bool: return true
		hold.tick(mesh.now)
		mesh.id = hold.session.my_id()
		mesh.clock.reset(mesh.id)
		air.by_id[mesh.id] = mesh
		phones.append(phone)
	var a: Dictionary = phones[0]
	var b: Dictionary = phones[1]
	a.mesh.who = [a.mesh.id, b.mesh.id]
	b.mesh.who = a.mesh.who.duplicate()
	a.mesh.peers[b.mesh.id] = true
	b.mesh.peers[a.mesh.id] = true
	_pair_clocks(a.mesh, b.mesh, 76000)
	var r2: Dictionary = a.hold.start("rhythm")
	check(bool(r2.get("ok", false)), "late join: A22 starts a rhythm (%s)" % str(r2))
	var cur: Dictionary = a.hold.session.current(a.hold.room_now())
	var at_2: int = int(cur.get("at", 0))
	var period: int = int((cur.get("args", {}) as Dictionary).get("period_ms", 1000))
	_pair_clocks(a.mesh, b.mesh, 100000, 3)
	_set_room_now(b.mesh, at_2 + 1985)
	air.flush()
	b.hold.tick(int(b.mesh.now))
	b.hold.join(a.mesh.id)
	air.flush()
	b.hold.tick(int(b.mesh.now))
	var b_buzz0: int = b.buzz.size()
	b.hold.pulse_rhythm()
	check(String(b.hold.session.current(b.hold.room_now()).get("state", "")) == "joined" and b.buzz.size() == b_buzz0,
		"the Fold joins 1985 ms after the instant: no late buzz now")
	var next_beat: int = at_2 + int(ceilf(1985.0 / float(period))) * period
	var mark: int = Proof.tail.size()
	_set_room_now(b.mesh, next_beat + 20)
	b.hold.pulse_rhythm()
	var late: Array = Proof.tail.slice(mark).filter(func(l: String) -> bool: return l.contains("rhythm_buzz"))
	check(b.buzz.size() == b_buzz0 + 1 and not late.is_empty() and late.all(func(l: String) -> bool: return absi(int(String(l).get_slice("err_ms=", 1))) <= Together.LATE_BUZZ_MS),
		"its first buzz is the next grid beat, at most %d ms off %s" % [Together.LATE_BUZZ_MS, str(late)])
	for phone: Dictionary in phones:
		phone.hold.close()


func _pair_clocks(a: Wire, b: Wire, first: int, rounds: int = 12) -> void:
	var members: Array = [a.id, b.id]
	for i in range(rounds):
		var base: int = first + i * 2000
		var ap: Dictionary = a.clock.beacon(base, [b.id])
		var bp: Dictionary = b.clock.beacon(base + 40, [a.id])
		b.clock.receive(a.id, ap, base + 50)
		a.clock.receive(b.id, bp, base + 10)
		a.clock.discipline(members, base + 10)
		b.clock.discipline(members, base + 50)
	# Each wire's local time differs; RoomClock's bias maps them to one epoch.
	a.now = first + rounds * 2000
	b.now = first + rounds * 2000 + 40


func _set_room_now(mesh: Wire, instant: int) -> void:
	mesh.now = int(roundf(float(instant) - float(mesh.clock.advertisement().get("bias_ms", 0.0))))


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
