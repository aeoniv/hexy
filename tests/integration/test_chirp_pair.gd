extends SceneTree
## Lane ck1: two phones in one process take a rhythm through the real Together,
## ActSession and RoomClock, over a radio whose flights are 1500 ms one way and
## 300 ms the other (the radio clock settles ~600 ms wrong and says ~900 ms).
## Each phone has its own skewed clock, its own boot clock for the plugin's
## nanoseconds, its own unseen speaker delay, microphone start delay and a
## capture stamp off by a fraction of a millisecond. A stand-in IxVoice
## plays and hears the two trains through 1.4 m of air exactly as Chirp.kt's
## round answers (the matched filter itself: ChirpMatchTest.kt).
##   heard      both phones print chirp_sync with err_ms <= 5; the room clock
##              reads "air"; in truth the two room instants agree within 5 ms
##   rhythm     no buzz while the chirp is coming; after it, both phones buzz
##              the same beats, rhythm_buzz err_ms within 50, in truth within
##              a frame of each other
##   denied     a phone without the microphone permission says so; the other
##              says the chirp was not heard; both keep the radio clock and
##              buzz best effort with the real bound said
##   quiet      (ck2) a phone whose own sweep was not heard on its road (the
##              r7d case) says why with the road (source=mic), the media
##              volume's words and a dot in its numbers; the round that was
##              heard carries its road too
##   skewed     (ck4) the r11c radio: flights of 2900 and 300 ms leave the
##              radio clock ~1300 ms wrong (r11c stated 1380 and 1293). The
##              plan covers it: each train lands inside the other window
##              (under ck1's 1000 ms plan the first train would have played
##              before the later window opened), both phones chirp_sync
##              within 5 ms, with r11c's loud own and quieter other train
##              (self_snr 185.6, other_snr 31.9) and the head's stamp filled
##   echo       (ck4) a refusal keeps its decisive numbers inside the proof
##              line's 120 characters (r11c cut "... (the other" before them)

const Together = preload("res://scripts/integration/together.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")
const RoomClock = preload("res://scripts/logic/mesh/room_clock.gd")
const IxVoiceAdapter = preload("res://scripts/logic/senses/adapters/ixvoice_adapter.gd")
const HexyMsg = preload("res://scripts/logic/floor/msg.gd")
const Proof = preload("res://scripts/logic/floor/proof.gd")
const AirRound = preload("res://scripts/logic/mesh/air_round.gd")

const STEP_MS: int = 5
const WALLET_MS: int = 400
const SPEED: float = 343.0
const METRES: float = 1.4


class Stage:
	extends RefCounted
	var t: int = 0
	var queue: Array = []
	var wires: Dictionary = {}
	var rounds: Array = []
	var slow_to: String = ""
	## (ck4) the slow way's flight, ms (r11c's radio: 2900)
	var slow_ms: int = 1500

	func flight(from: String) -> int:
		return slow_ms if from != slow_to else 300

	func deliver() -> void:
		var keep: Array = []
		var due: Array = []
		for row: Dictionary in queue:
			(due if int(row.at) <= t else keep).append(row)
		queue = keep
		for row: Dictionary in due:
			var to = wires.get(row.to)
			if to == null:
				continue
			if String(row.kind) == "wallet":
				to.wallet_heard.emit(row.from, row.msg)
			else:
				to.clock.receive(row.from, row.msg, to.local())

	## The air: each round answers once its window is over, from where both
	## trains really were.
	func air_step() -> void:
		for r: Dictionary in rounds:
			if bool(r.answered) or t < int(r.frame0) + int(r.window) + 300:
				continue
			r["answered"] = true
			var me = r.voice
			var self_ns: Array = []
			var other_ns: Array = []
			var other: Dictionary = {}
			for o: Dictionary in rounds:
				if o.voice != me:
					other = o
			for j in AirRound.TRAIN:
				var own_t: float = float(r.emit_true) + 200.0 * j + 0.1
				self_ns.append(me.stamp(own_t))
				if not other.is_empty():
					var arr: float = float(other.emit_true) + 200.0 * j + METRES / SPEED * 1000.0
					if arr >= float(r.frame0) and arr + float(AirRound.SWEEP_MS) <= float(r.frame0) + float(r.window):
						other_ns.append(me.stamp(arr))
			var ok: bool = other_ns.size() == AirRound.TRAIN and String(me.other_why) == ""
			var why: String = "" if ok else (String(me.other_why) if String(me.other_why) != "" else
				"other quality 1.10 (needs 1.80) snr 4.2 at 2210 ms: no chirp in this window; the other phone's chirp was not heard")
			var answer: Dictionary = {"ok": ok, "why": why, "self_snr": 185.6, "self_peak": 0.814, "other_snr": 31.9,
				"self_ns": self_ns, "other_ns": other_ns if ok else [], "precise": true, "source": "unprocessed",
				"window_ms": float(r.window), "ask_ms": (float(r.emit_true) - float(r.frame0) - float(me.out_ms)), "play_ms": (float(r.emit_true) - float(r.frame0) - float(me.out_ms)) + 0.4, "emit_ms": (float(r.emit_true) - float(r.frame0) - float(me.out_ms)) + 3.0,
				"first_read_ms": 21.0, "head": 21600, "frames": 21600, "underruns": 0, "track": "static",
				"self_at_ms": (float(r.emit_true) - float(r.frame0)), "other_at_ms": -1.0}
			if bool(me.own_missed):
				answer = {"ok": false, "self_ns": [], "other_ns": [], "precise": true, "source": "mic",
					"effects": "ns=off,aec=off,agc=absent", "volume": 5, "volume_max": 15,
					"self_snr": 2.1, "self_peak": 0.014, "other_snr": 0.0,
					"why": "the media volume is 5 of 15: turn it up to half or more; own snr 2.1 (needs 6.0) peak 0.014 at 1412 ms: no chirp in this window; this phone did not hear its own chirp"}
			me.emit_signal("chirp_round_done", JSON.stringify(answer))


class Wire:
	extends RefCounted
	signal wallet_heard(id: String, msg: Dictionary)
	signal linked(id: String)
	signal pumped(now_ms: int)
	var key: CryptoKey
	var id: String = ""
	var sky: Stage
	var skew: int = 0
	var who: Array = []
	var peers: Dictionary = {}
	var clock = RoomClock.new()
	var beacons_ok: bool = true

	func local() -> int:
		return sky.t + skew

	func room_time() -> Dictionary:
		return clock.status(local())

	func local_to_room(ms: float) -> Variant:
		return clock.to_room(ms, local())

	func room_to_local(ms: float) -> Variant:
		return clock.to_local(ms, local())

	func gathering() -> Dictionary:
		return {"gathered": who.size() >= 2, "who": who.duplicate(), "count": who.size()}

	func is_linked(peer: String) -> bool:
		return peers.has(peer)

	func send_wallet(to: String, msg: Dictionary) -> bool:
		if not peers.has(to):
			return false
		sky.queue.append({"at": sky.t + WALLET_MS, "kind": "wallet", "from": id, "to": to, "msg": msg.duplicate(true)})
		return true

	func air_heard(peer: String, round_id: String, self_us: Array, other_us: Array, read_ms: float) -> bool:
		return peers.has(peer) and clock.air_heard(peer, round_id, self_us, other_us, read_ms, local())

	func air_status(peer: String) -> Dictionary:
		return clock.air_status(peer, local())

	func clock_tick() -> void:
		var direct: Array = peers.keys()
		clock.prune(direct, local())
		clock.discipline(who, local())
		var p: Dictionary = clock.beacon(local(), direct)
		if p.is_empty():
			return
		var wire: Variant = JSON.parse_string(JSON.stringify(p))
		beacons_ok = beacons_ok and HexyMsg.room_clock_valid({"chirp": wire})
		for peer: String in direct:
			sky.queue.append({"at": sky.t + sky.flight(id), "kind": "beacon", "from": id, "to": peer, "msg": wire})


## Chirp.kt's round, played by the test's air. Native ns = this phone's Clock
## us x 1000 + its boot gap; a capture stamp is off by cap_ms.
class FakeVoice:
	extends RefCounted
	signal heard_partial(text: String)
	signal heard(text: String)
	signal listen_ended(why: String)
	signal spoke_done()
	signal voice_error(why: String)
	signal tts_changed(ready: bool)
	signal pulse_done()
	signal pulse_degraded(why: String)
	signal chirp_window(pcm: PackedByteArray, t0_ns: int, precise: bool)
	signal chirp_sent(t_ns: int, precise: bool)
	signal chirp_pattern(t_ns: int, precise: bool)
	signal chirp_fault(why: String)
	signal chirp_round_done(json: String)
	var version: String = IxVoiceAdapter.REQUIRES
	var permission: bool = true
	var wire: Wire
	var sky: Stage
	var boot_ns: int = 0
	var out_ms: float = 0.0
	var mic_ms: float = 0.0
	var cap_ms: float = 0.0
	var calls: int = 0
	## (ck2) This phone's own train is not heard (Chirp.kt's answer for it).
	var own_missed: bool = false
	## (ck4) Chirp.kt's refusal of the other train, as it would say it ("" heard).
	var other_why: String = ""

	func plugin_version() -> String:
		return version

	func has_mic_permission() -> bool:
		return permission

	func chirp_now_nanos() -> int:
		return wire.local() * 1000000 + boot_ns

	func chirp_round(window_ms: int, emit_at_ms: int, _up: bool) -> void:
		calls += 1
		var frame0: float = float(sky.t) + mic_ms
		sky.rounds.append({"voice": self, "asked": sky.t, "frame0": frame0, "window": window_ms,
			"emit_true": frame0 + float(emit_at_ms) + out_ms, "answered": false})

	## A true instant (ms) as this phone's native stamp, ns.
	func stamp(true_ms: float) -> int:
		return int(roundf((true_ms + float(wire.skew) + cap_ms) * 1000000.0)) + boot_ns


class Host:
	extends RefCounted
	var entries: Array = []

	func together_cadence() -> Variant:
		return 100.0

	func together_steps(_from_ms: float, _to_ms: float) -> Array:
		return []

	func together_journal(entry: Dictionary) -> Dictionary:
		entries.append(entry)
		return {"ok": true, "coin": {"minted": true, "why": "", "balance": entries.size()}}

	func together_happened() -> void:
		pass


var bad: bool = false
var lines: Array = []
var times: Array = []


func check(ok: bool, what: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + what)
	if not ok:
		bad = true


func _initialize() -> void:
	var dir: String = Keys.isolate("chirp_pair")
	_heard_pair(dir)
	_denied_pair(dir)
	_quiet_pair(dir)
	_skewed_pair(dir)
	_echo_pair(dir)
	Keys.release(dir)
	quit(1 if bad else 0)


func _phones(dir: String, k0: int, k1: int, tag: String) -> Dictionary:
	var sky := Stage.new()
	sky.t = 1000
	var phones: Array = []
	var skews: Array = [100000, 61234]
	var boots: Array = [50_000_000_000_000, 9_000_000_000_000]
	var outs: Array = [23.4, 41.7]
	var mics: Array = [80.0, 140.0]
	var caps: Array = [0.4, -0.3]
	for i in 2:
		var w := Wire.new()
		w.key = Keys.key(k0 if i == 0 else k1)
		w.sky = sky
		w.skew = skews[i]
		var host := Host.new()
		var hold = Together.new(w, dir.path_join("%s%d.allies.json" % [tag, i]), host)
		# (connect refactor) this file counts the acts' own rounds: the meeting's round is off here
		# (tests/ui/test_connect_refactor.gd holds it)
		hold.meet_enabled = false
		hold.air_wait_max_ms = 600000  # (gd6) this file proves the chirp-first path
		var phone: Dictionary = {"wire": w, "host": host, "hold": hold, "buzz": [], "said": []}
		hold.buzz = func(_ms: int) -> bool:
			(phone.buzz as Array).append(sky.t)
			return true
		hold.voice = func(line: String) -> bool:
			(phone.said as Array).append([sky.t, line])
			return true
		hold.local_us = func() -> int: return w.local() * 1000
		var v := FakeVoice.new()
		v.wire = w
		v.sky = sky
		v.boot_ns = boots[i]
		v.out_ms = outs[i]
		v.mic_ms = mics[i]
		v.cap_ms = caps[i]
		hold.air_door = IxVoiceAdapter.new(v)
		phone["voice"] = v
		hold.tick(w.local())
		w.id = hold.session.my_id()
		w.clock.reset(w.id)
		sky.wires[w.id] = w
		phones.append(phone)
	var a: Dictionary = phones[0] if String(phones[0].wire.id) < String(phones[1].wire.id) else phones[1]
	var b: Dictionary = phones[1] if a == phones[0] else phones[0]
	for p: Dictionary in phones:
		p.wire.who = [a.wire.id, b.wire.id]
	a.wire.peers[b.wire.id] = true
	b.wire.peers[a.wire.id] = true
	# The smaller id's packets are the slow ones: the radio offset lands ~600 ms off.
	sky.slow_to = b.wire.id
	return {"sky": sky, "a": a, "b": b}


func _run(w: Dictionary, ms: int) -> void:
	var sky: Stage = w.sky
	var end: int = sky.t + ms
	while sky.t < end:
		sky.t += STEP_MS
		sky.deliver()
		for p: Dictionary in [w.a, w.b]:
			if sky.t % 50 == 0:
				p.wire.clock_tick()
			p.hold.pulse_rhythm()
			if sky.t % 1000 == 0:
				p.hold.tick(p.wire.local())
		sky.air_step()
		for l: String in Proof.tail:
			lines.append(l)
			times.append(sky.t)
		Proof.tail.clear()


## In truth, how far apart the two phones' room instants are, ms.
static func _true_gap(w: Dictionary) -> float:
	var ra: Variant = w.a.wire.room_time().instant_ms
	var rb: Variant = w.b.wire.room_time().instant_ms
	if ra == null or rb == null:
		return INF
	return absf(float(ra) - float(rb))


func _start_rhythm(w: Dictionary) -> void:
	check(bool(w.a.hold.start("rhythm").ok), "the smaller id starts a rhythm on the radio clock")
	_run(w, WALLET_MS + 20)
	check(bool(w.b.hold.join(w.a.wire.id).ok), "the other phone joins the offer")


func _heard_pair(dir: String) -> void:
	lines.clear()
	times.clear()
	var w: Dictionary = _phones(dir, 4, 5, "heard")
	_run(w, 30000)
	var radio_gap: float = _true_gap(w)
	var st: Dictionary = w.a.wire.room_time()
	check(bool(st.ready) and String(st.source) == "radio" and radio_gap > 300.0 and float(st.error_bound_ms) > radio_gap,
		"the radio clock is ready, %.0f ms wrong in truth, and says %.0f" % [radio_gap, float(st.error_bound_ms)])
	var t_start: int = w.sky.t
	_start_rhythm(w)
	_run(w, 30000)
	var a8: String = Proof.peer8(w.a.wire.id)
	var b8: String = Proof.peer8(w.b.wire.id)
	var syncs: Array = lines.filter(func(l: String) -> bool: return l.contains("chirp_sync"))
	check(syncs.size() == 2, "two chirp_sync lines, one per phone %s" % str(syncs))
	var errs: Array = []
	for l: String in syncs:
		var m: RegExMatch = RegEx.create_from_string("chirp_sync peer=([0-9a-f]{8}) offset_ms=(-?[0-9.]+) err_ms=([0-9.]+) heard=%d$" % AirRound.TRAIN).search(l)
		if m != null:
			errs.append(float(m.get_string(3)))
	check(errs.size() == 2 and float(errs.max()) <= 5.0, "both chirp_sync lines say err_ms <= 5 (%s)" % str(errs))
	var roads: Array = lines.filter(func(l: String) -> bool: return l.contains("chirp_road") and l.contains("source=unprocessed"))
	check(roads.size() == 2, "(ck2) both phones say the road they recorded on %s" % str(roads))
	# (ck3) where each own train was asked for and left, in its window
	var plays: Array = lines.filter(func(l: String) -> bool: return l.contains("chirp_play"))
	var play_ok: bool = plays.size() == 2
	for l: String in plays:
		var m: RegExMatch = RegEx.create_from_string("w=([0-9]+) ask=([0-9]+) play=([0-9]+) emit=([0-9]+) r1=21 h=21600/21600 u=0 static s=([0-9]+) o=-1$").search(l)
		play_ok = play_ok and m != null and int(m.get_string(4)) + 450 <= int(m.get_string(1)) and int(m.get_string(5)) >= int(m.get_string(2))
	check(play_ok, "(ck3) both phones say where their own train left, inside the window %s" % str(plays))
	check(syncs.any(func(l: String) -> bool: return l.contains("peer=" + a8)) and syncs.any(func(l: String) -> bool: return l.contains("peer=" + b8)),
		"each phone names the other")
	var sa: Dictionary = w.a.wire.room_time()
	var sb: Dictionary = w.b.wire.room_time()
	var gap: float = _true_gap(w)
	check(String(sa.source) == "air" and String(sb.source) == "air" and float(sa.error_bound_ms) <= 5.0 and float(sb.error_bound_ms) <= 5.0,
		"both room clocks read the air within 5 ms (%.2f, %.2f)" % [float(sa.error_bound_ms), float(sb.error_bound_ms)])
	check(gap <= 5.0 and gap <= float(sa.error_bound_ms), "in truth the two room instants agree within %.3f ms" % gap)
	check(w.a.wire.beacons_ok and w.b.wire.beacons_ok, "every beacon passed the wire check after a JSON trip")
	check(int(w.a.voice.calls) == 1 and int(w.b.voice.calls) == 1, "one pair round on each phone")
	var waits: Array = lines.filter(func(l: String) -> bool: return l.contains("rhythm_wait"))
	check(waits.size() == 2, "both phones held the beat for the chirp (%d)" % waits.size())
	var buzz_lines: Array = lines.filter(func(l: String) -> bool: return l.contains("rhythm_buzz"))
	var buzz_ok: bool = buzz_lines.size() == 2
	for l: String in buzz_lines:
		var m: RegExMatch = RegEx.create_from_string("rhythm_buzz [a-f0-9]{8} at=[0-9]+ err_ms=(-?[0-9]+)$").search(l)
		buzz_ok = buzz_ok and m != null and absi(int(m.get_string(1))) <= 50
	check(buzz_ok, "rhythm_buzz on both phones, err_ms within 50 %s" % str(buzz_lines))
	var clock_lines: Array = lines.filter(func(l: String) -> bool: return l.contains("rhythm_clock") and l.contains("source=air"))
	check(clock_lines.size() == 2, "both phones say the rhythm runs on the air clock")
	var ba: Array = w.a.buzz
	var bb: Array = w.b.buzz
	# The larger id steps first and may buzz a few beats before the smaller
	# reads its advertisement; every beat the smaller buzzes, both buzz.
	check(ba.size() >= 8 and bb.size() >= 8, "both phones buzz the rest of the rhythm (%d, %d)" % [ba.size(), bb.size()])
	var worst: int = 0
	var pairs: int = 0
	var fewer: Array = ba if ba.size() <= bb.size() else bb
	var more: Array = bb if fewer == ba else ba
	for ta: int in fewer:
		var best: int = 1 << 30
		for tb: int in more:
			best = mini(best, absi(ta - tb))
		if best < 300:
			pairs += 1
			worst = maxi(worst, best)
	check(pairs >= fewer.size() - 1 and worst <= STEP_MS + 1, "in truth each beat buzzes on both phones within a frame (%d ms, %d pairs)" % [worst, pairs])
	var synced_ok: bool = true
	for k in lines.size():
		var l: String = lines[k]
		if not l.contains("chirp_sync peer="):
			continue
		# A line naming the other phone was printed by this one.
		var mine: Array = ba if l.contains("peer=" + b8) else bb
		synced_ok = synced_ok and not mine.is_empty() and int(mine[0]) >= int(times[k]) and int(times[k]) > t_start
	check(synced_ok, "no phone buzzes before its own chirp_sync")
	var muted: bool = true
	for p: Dictionary in [w.a, w.b]:
		for said: Array in p.said:
			for r: Dictionary in w.sky.rounds:
				if r.voice == p.voice and int(said[0]) >= int(r.asked) and float(said[0]) < float(r.frame0) + float(r.window):
					muted = false
	check(muted, "nothing is said aloud while the microphones listen")
	# (ck3) past the rhythm's end and both reports: exactly one coin line per phone
	_run(w, 30000)
	var coin_lines: Array = lines.filter(func(l: String) -> bool: return l.contains("coin_mint") or l.contains("coin_none"))
	check(coin_lines.size() == 2 and coin_lines.all(func(l: String) -> bool: return l.contains("coin_mint") and l.contains("act=rhythm")),
		"(ck3) one coin line on each phone after the judged rhythm %s" % str(coin_lines))


func _denied_pair(dir: String) -> void:
	lines.clear()
	times.clear()
	var w: Dictionary = _phones(dir, 6, 7, "denied")
	w.b.voice.permission = false
	_run(w, 30000)
	_start_rhythm(w)
	_run(w, 30000)
	var fails: Array = lines.filter(func(l: String) -> bool: return l.contains("chirp_sync failed "))
	check(fails.any(func(l: String) -> bool: return l.ends_with("why=the microphone permission is not granted")),
		"the phone without the permission says so %s" % str(fails))
	check(fails.any(func(l: String) -> bool: return l.contains("why=other quality 1.10 (needs 1.80) snr 4.2 at 2210 ms")),
		"the other phone says the chirp was not heard, its numbers first")
	check(not lines.any(func(l: String) -> bool: return l.contains("chirp_sync peer=")), "no phone claims a chirp clock")
	check(String(w.a.wire.room_time().source) == "radio" and bool(w.a.wire.room_time().ready), "the radio clock stays, ready")
	check(int(w.b.voice.calls) == 0, "a phone without the permission never opens the microphone")
	var best: Array = lines.filter(func(l: String) -> bool: return l.contains("rhythm_clock") and l.contains("best_effort"))
	check(best.size() == 2, "both phones buzz best effort and print the bound %s" % str(best))
	var said: bool = false
	for p: Dictionary in [w.a, w.b]:
		var view: Dictionary = p.hold.tick(p.wire.local())
		for l: Dictionary in view.get("lines", []):
			if String(l.text) == "rhythm · best effort: the two clocks are not matched yet":
				said = true
	check(said, "(build 746) the act's line says plainly the clocks are not matched (the numbers stay in the proof)")
	check((w.a.buzz as Array).size() > 0 and (w.b.buzz as Array).size() > 0, "both phones still buzz")


## (ck2) The r7d case: one phone's own sweep is not heard on its road.
func _quiet_pair(dir: String) -> void:
	lines.clear()
	times.clear()
	var w: Dictionary = _phones(dir, 2, 3, "quiet")
	w.a.voice.own_missed = true
	_run(w, 30000)
	_start_rhythm(w)
	# (ck2) the joiner's countdown between ticks: a mark at once, then each one left down to 1
	var marks: Array = []
	for i in 2000:
		_run(w, STEP_MS)
		var c: Variant = w.b.hold.pulse_count()
		if c is int and (marks.is_empty() or int(marks[marks.size() - 1]) != int(c)):
			marks.append(int(c))
		if i == 0:
			check(c is int, "the joiner reads its countdown at once, between ticks (%s)" % str(c))
	var steady: bool = not marks.is_empty() and int(marks[marks.size() - 1]) == 1
	for k in range(1, marks.size()):
		steady = steady and int(marks[k]) == int(marks[k - 1]) - 1
	check(steady, "the joiner's marks run down to 1, none skipped %s" % str(marks))
	_run(w, 30000)
	var fails: Array = lines.filter(func(l: String) -> bool: return l.contains("chirp_sync failed "))
	var own: Array = fails.filter(func(l: String) -> bool: return l.contains("chirp_sync failed source=mic why=the media volume is 5 of 15: turn it up to half or more; own snr 2.1 (needs 6.0)"))
	check(own.size() == 1, "the quiet phone says its road, the volume first, then why %s" % str(fails))
	var road: Array = lines.filter(func(l: String) -> bool: return l.contains("chirp_road") and l.contains("source=mic"))
	check(road.size() == 1 and String(road[0]).contains("effects=ns=off,aec=off,agc=absent") and String(road[0]).contains("volume=5/15")
		and String(road[0]).contains("self_peak=0.014") and not RegEx.create_from_string("[0-9],[0-9]").search(String(road[0])),
		"its road line: the effects, the volume and its numbers with a dot %s" % str(road))
	check(fails.any(func(l: String) -> bool: return l.contains("why=the other phone's chirp stamps never came back")),
		"the other phone says the stamps never came back %s" % str(fails))
	check(not lines.any(func(l: String) -> bool: return l.contains("chirp_sync peer=")), "no phone claims a chirp clock")
	check(String(w.a.wire.room_time().source) == "radio" and bool(w.a.wire.room_time().ready), "the radio clock stays, ready")


## (ck4) The r11c radio: the clock ~1300 ms wrong, stating a bound past ck1's
## 1000 ms plan. The trains still land inside both windows, and the pair
## agrees within 5 ms.
func _skewed_pair(dir: String) -> void:
	lines.clear()
	times.clear()
	var w: Dictionary = _phones(dir, 0, 1, "skewed")
	w.sky.slow_ms = 2900
	_run(w, 40000)
	var radio_gap: float = _true_gap(w)
	var bounds: Array = [float(w.a.wire.room_time().get("error_bound_ms", 0.0)), float(w.b.wire.room_time().get("error_bound_ms", 0.0))]
	check(radio_gap > 1200.0 and float(bounds.min()) > 1000.0 and float(bounds.max()) < AirRound.SKEW_MS,
		"(ck4) the radio clock is %.0f ms wrong in truth and states %s, past ck1's 1000 and inside %d" % [radio_gap, str(bounds), AirRound.SKEW_MS])
	_start_rhythm(w)
	_run(w, 35000)
	# Where each train sat in the other phone's window, ms after its first frame.
	var first_in: float = INF
	var second_in: float = INF
	var inside: bool = w.sky.rounds.size() == 2
	for r: Dictionary in w.sky.rounds:
		for o: Dictionary in w.sky.rounds:
			if o.voice == r.voice:
				continue
			var at: float = float(o.emit_true) + METRES / SPEED * 1000.0 - float(r.frame0)
			inside = inside and at >= float(AirRound.MARGIN_MS) and at + float(AirRound.TRAIN_MS) <= float(r.window)
			if float(o.emit_true) < float(r.emit_true):
				first_in = at
			else:
				second_in = at
	check(inside, "(ck4) each train lands inside the other phone's window, past its margin (first %.0f, second %.0f of %d ms)" % [
		first_in, second_in, AirRound.WINDOW_MS])
	# ck1's plan (FIRST 1400, SECOND 4050, WINDOW 5900) at the same skew: the
	# same "at", so each train moves by the change of its own emit.
	var old_first: float = first_in - float(AirRound.FIRST_MS - 1400)
	var old_second: float = second_in - float(AirRound.SECOND_MS - 4050)
	check(old_first < float(AirRound.MARGIN_MS) or old_second + float(AirRound.TRAIN_MS) > 5900.0,
		"(ck4) under ck1's plan a train would have missed: the first at %.0f ms (the microphones took 103 and 136 ms to deliver a first frame on r11c), the second ending at %.0f of 5900 ms" % [
			old_first, old_second + float(AirRound.TRAIN_MS)])
	var syncs: Array = lines.filter(func(l: String) -> bool: return l.contains("chirp_sync"))
	var errs: Array = []
	for l: String in syncs:
		var m: RegExMatch = RegEx.create_from_string("chirp_sync peer=([0-9a-f]{8}) offset_ms=(-?[0-9.]+) err_ms=([0-9.]+) heard=%d$" % AirRound.TRAIN).search(l)
		if m != null:
			errs.append(float(m.get_string(3)))
	check(errs.size() == 2 and float(errs.max()) <= 5.0, "(ck4) both phones chirp_sync within 5 ms over the 1.3 s radio %s" % str(syncs))
	var gap: float = _true_gap(w)
	check(gap <= 5.0, "(ck4) in truth the two room instants agree within %.3f ms" % gap)
	var roads: Array = lines.filter(func(l: String) -> bool: return l.contains("chirp_road") and l.contains("self_snr=185.6") and l.contains("other_snr=31.9"))
	check(roads.size() == 2, "(ck4) a loud own train and a quieter other one, both taken %s" % str(roads))
	var plays: Array = lines.filter(func(l: String) -> bool: return l.contains("chirp_play") and not l.contains("emit=-1"))
	check(plays.size() == 2, "(ck4) the head's stamp is filled on both phones %s" % str(plays))
	var w_ok: bool = plays.size() == 2
	for l: String in plays:
		var m: RegExMatch = RegEx.create_from_string(" w=([0-9]+) ").search(l)
		w_ok = w_ok and m != null and absi(int(m.get_string(1)) - AirRound.WINDOW_MS) <= 1000
	check(w_ok, "(ck4) both windows are the plan's %d ms" % AirRound.WINDOW_MS)


## (ck4) Chirp.kt's refusal of the other train is cut at 120 characters on the
## proof line: its gate, value, limit and place come first.
func _echo_pair(dir: String) -> void:
	lines.clear()
	times.clear()
	var w: Dictionary = _phones(dir, 6, 7, "echo")
	w.a.voice.other_why = "other shape 1.31 (max 1.00) snr 43.0 at 4239 ms: no chirp of this shape in this window (the opposite sweep matches as well); the other phone's chirp was not heard"
	_run(w, 30000)
	_start_rhythm(w)
	_run(w, 30000)
	var fails: Array = lines.filter(func(l: String) -> bool: return l.contains("chirp_sync failed "))
	var cut: Array = fails.filter(func(l: String) -> bool: return l.contains("why=other shape 1.31 (max 1.00) snr 43.0 at 4239 ms"))
	check(cut.size() == 1 and String(cut[0]).length() <= Proof.PREFIX.length() + Proof.DETAIL_MAX,
		"(ck4) the refusal's numbers survive the 120-character cut %s" % str(fails))
