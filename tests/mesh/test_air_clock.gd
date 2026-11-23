extends SceneTree
## Lane ck1: the pair clock out of air, every GDScript part on synthetic
## numbers (the matched filter itself is proven on synthesized PCM by
## android_plugin/ixvoice/src/test/kotlin/.../ChirpMatchTest.kt).
##   ChirpClock.air_round   four microphone arrivals -> offset; the bound's
##                          terms; malformed rounds refused
##   AirRound               the same plan on both phones from signed joins,
##                          a late start refused, ns -> Clock stamps
##   RoomClock              a radio pair off by 600 ms (asymmetric flights)
##                          steps to the air: one phone steps, the other
##                          waits for its advertisement, both read "air"
##                          with a bound under 5 ms and agree in truth
##   HexyMsg                beacons with air stamps pass the wire check;
##                          malformed ones do not

const Chirp := preload("res://scripts/logic/mesh/wire_clock.gd")
const AirRound := preload("res://scripts/logic/mesh/air_round.gd")
const ActSession := preload("res://scripts/logic/mesh/act_session.gd")
const RoomClock := preload("res://scripts/logic/mesh/room_clock.gd")
const HexyMsg := preload("res://scripts/logic/floor/msg.gd")

var bad: bool = false


func check(ok: bool, what: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + what)
	if not ok:
		bad = true


func _initialize() -> void:
	_air_round_math()
	_plan_and_stamps()
	_room_steps_to_air()
	_wire_check()
	quit(1 if bad else 0)


## One synthetic round: the peer's clock runs `theta_ms` ahead; both speakers
## have their own unseen output delay; the phones are `metres` apart. Times in
## us on each phone's own clock. Returns [my_self, my_other, peer_self, peer_other].
static func _round(theta_ms: float, metres: float, my_emit_ms: float, peer_emit_ms: float,
		move_m_per_s: float = 0.0) -> Array:
	var flight: float = metres / 343.0 * 1000.0
	var body: float = 0.1
	var my_self: Array = []
	var my_other: Array = []
	var peer_self: Array = []
	var peer_other: Array = []
	for j in AirRound.TRAIN:
		var me_t: float = my_emit_ms + 200.0 * j + 21.3
		var peer_t: float = peer_emit_ms + 200.0 * j + 37.9
		# The distance grows while the trains play, if the phones move.
		var f_me: float = flight + move_m_per_s * (me_t / 1000.0) / 343.0 * 1000.0
		var f_peer: float = flight + move_m_per_s * (peer_t / 1000.0) / 343.0 * 1000.0
		my_self.append((me_t + body) * 1000.0)
		peer_other.append((me_t + f_me + theta_ms) * 1000.0)
		peer_self.append((peer_t + body + theta_ms) * 1000.0)
		my_other.append((peer_t + f_peer) * 1000.0)
	return [my_self, my_other, peer_self, peer_other]


func _air_round_math() -> void:
	var c = Chirp.new()
	var r: Array = _round(431.25, 1.7, 100000.0, 102650.0)
	check(c.air_round(r[0], r[1], r[2], r[3], 0.05, 5000), "a whole round is taken")
	var got: Dictionary = c.air_reading(5000)
	check(absf(float(got.offset_ms) - 431.25) < 0.01,
		"the offset is the peer's lead, flight and output delays cancelled (%.4f)" % float(got.offset_ms))
	check(String(got.source) == "air" and int(got.samples) == AirRound.TRAIN and bool(got.ready), "all the train's samples, read as the air")
	var floor_ms: float = 2.0 * Chirp.AIR_STAMP_MS + Chirp.AIR_BODY_MS
	check(float(got.error_bound_ms) >= floor_ms and float(got.error_bound_ms) < 3.0,
		"the bound holds the stamp and body allowances and no more (%.3f)" % float(got.error_bound_ms))
	var later: Dictionary = c.air_reading(5000 + 100000)
	check(absf(float(later.error_bound_ms) - float(got.error_bound_ms) - 4.0) < 0.01,
		"100 s later the bound has grown by 40 ppm (4 ms)")
	check(c.air_reading(5000 + Chirp.AIR_FRESH_MS + 1).is_empty(), "past AIR_FRESH_MS there is no reading")
	var moving = Chirp.new()
	var mv: Array = _round(-12.5, 2.0, 100000.0, 102650.0, 1.0)
	moving.air_round(mv[0], mv[1], mv[2], mv[3], 0.0, 0)
	var mr: Dictionary = moving.air_reading(0)
	var truth_err: float = absf(float(mr.offset_ms) + 12.5)
	check(float(mr.motion_ms) > 1.0 and float(mr.error_bound_ms) >= truth_err,
		"a phone walking at 1 m/s widens the bound past its real error (motion %.2f, err %.2f, bound %.2f)"
			% [float(mr.motion_ms), truth_err, float(mr.error_bound_ms)])
	check(float(mr.error_bound_ms) > 5.0, "a walking pair cannot claim 5 ms")
	var short: Array = (r[0] as Array).slice(0, 2)
	check(not Chirp.new().air_round(short, r[1], r[2], r[3], 0.0, 0), "two samples are not a round")
	check(not Chirp.new().air_round(r[0], r[1], r[2], [NAN, 1.0, 2.0], 0.0, 0), "a NaN is not a stamp")
	check(not Chirp.new().air_round(r[0], r[1], [9e18, 9e18, 9e18], r[3], 0.0, 0), "two bases a day apart are not air")


func _plan_and_stamps() -> void:
	var a: String = "aa".repeat(32)
	var b: String = "bb".repeat(32)
	var joined: Dictionary = {a: 100000, b: 101250}
	var pa: Dictionary = AirRound.plan("0123456789abcdef0123456789abcdef", joined, a, b)
	var pb: Dictionary = AirRound.plan("0123456789abcdef0123456789abcdef", joined, b, a)
	check(pa.round == pb.round and pa.at == pb.at and int(pa.at) == 101250 + AirRound.LEAD_MS,
		"both phones plan one round at the later join plus the lead (%s)" % str(pa.round))
	check(bool(pa.up) and not bool(pb.up) and int(pa.emit_ms) == AirRound.FIRST_MS and int(pb.emit_ms) == AirRound.SECOND_MS,
		"the smaller id plays the rising train first, the other the falling one second")
	# (ck4) THE GEOMETRY, walked: the other phone's window opens d ms after this
	# one's, every d within SKEW_MS; each train's speaker delay 150 to 250 ms
	# (r11c: 158 and 202). Each train lands wholly inside both windows, after
	# MARGIN_MS, the two never overlap, and the other train never sits in the
	# guard the own train's search keeps (500 before, OWN_GUARD_AFTER_MS after).
	var geometry_ok: bool = true
	var worst: Array = []
	for d: int in range(-AirRound.SKEW_MS, AirRound.SKEW_MS + 1, 50):
		for lat: Array in [[150, 250], [250, 150], [200, 200]]:
			# window L opens at 0, window F at d; L's train at FIRST + lat0, F's at d + SECOND + lat1
			var l_train: float = float(AirRound.FIRST_MS + int(lat[0]))
			var f_train: float = float(d + AirRound.SECOND_MS + int(lat[1]))
			for w0: float in [0.0, float(d)]:
				for t: float in [l_train, f_train]:
					geometry_ok = geometry_ok and t - w0 >= float(AirRound.MARGIN_MS) and t + AirRound.TRAIN_MS <= w0 + AirRound.WINDOW_MS
			var apart: float = f_train - l_train
			geometry_ok = geometry_ok and apart >= float(AirRound.OWN_GUARD_AFTER_MS) and apart >= 500.0 + AirRound.TRAIN_MS
			if worst.is_empty() or apart < float(worst[0]):
				worst = [apart, d]
	check(geometry_ok, "(ck4) for every skew within %d ms each train lands in both windows, apart from the other's guard (closest %s)" % [AirRound.SKEW_MS, str(worst)])
	check(AirRound.SKEW_MS == int(ActSession.MAX_CLOCK_ERR_MS),
		"(ck4) the plan covers the bound every act runs under (%d = ActSession.MAX_CLOCK_ERR_MS)" % AirRound.SKEW_MS)
	check(AirRound.WINDOW_MS <= AirRound.PLUGIN_WINDOW_MAX_MS, "the window fits the plugin's bound (%d of %d ms)" % [AirRound.WINDOW_MS, AirRound.PLUGIN_WINDOW_MAX_MS])
	check(AirRound.plan("x", {a: 1}, a, b).is_empty(), "no plan before both joins are held")
	var ok: Dictionary = AirRound.start_now(pa, float(pa.at) + 300.0, 1380.0)
	check(bool(ok.ok) and int(ok.window_ms) == AirRound.WINDOW_MS - 300 and int(ok.emit_ms) == AirRound.FIRST_MS - 300,
		"a start 300 ms late under r11c's 1380 ms bound keeps the room's schedule")
	var wide: Dictionary = AirRound.start_now(pa, float(pa.at) + 1900.0, 2400.0)
	check(not bool(wide.ok) and String(wide.why).begins_with("bound 2400 + late 1900 > %d ms" % (AirRound.SKEW_MS + AirRound.LATE_MS)),
		"(ck4) a bound plus lateness past the plan is refused, the numbers first (%s)" % String(wide.why))
	var late: Dictionary = AirRound.start_now(pa, float(pa.at) + 4100.0)
	check(not bool(late.ok) and String(late.why).contains("late 4100"), "a start past the skew is refused in words")
	# (b186, b185 duo) the slow phone's start: bound 2033, late 931 now fits
	check(bool(AirRound.start_now(pa, float(pa.at) + 931.0, 2033.0).ok) and AirRound.WINDOW_MS <= AirRound.PLUGIN_WINDOW_MAX_MS,
		"bound 2033 + late 931 fits the plan, the window inside the plugin's 12 s")
	var pin: Dictionary = AirRound.pin(5_000_000, 7_005_000_200_000, 5_000_100)
	check(int(pin.gap_ns) == 7_000_000_150_000 and is_equal_approx(float(pin.read_ms), 0.05),
		"the pin is the bracket's middle and half its width")
	var st: Dictionary = AirRound.stamps({"ok": true, "self_ns": [7_000_001_150_000, 7_000_201_150_000, 7_000_401_150_000, 7_000_601_150_000],
		"other_ns": [7_000_003_150_000, 7_000_203_150_000, 7_000_403_150_000, 7_000_603_150_000]}, int(pin.gap_ns))
	check(bool(st.ok) and is_equal_approx(float(st.self_us[0]), 1000.0) and is_equal_approx(float(st.other_us[2]), 403_000.0),
		"native ns become this phone's Clock us %s" % str(st))
	var refused: Dictionary = AirRound.stamps({"ok": false, "why": "other snr 4.2 (needs 6.0) peak 0.004 at 2210 ms: no chirp in this window; the other phone's chirp was not heard"}, 0)
	check(not bool(refused.ok) and String(refused.why).begins_with("other snr 4.2 (needs 6.0)"), "the native's reason is kept")
	check(not bool(AirRound.stamps({"ok": true, "self_ns": [1, 2], "other_ns": [1, 2, 3]}, 0).ok), "a short answer is malformed")


## Two room clocks over a radio whose flights are 1500 ms one way and 300 ms
## the other: the radio offset is 600 ms off and says ~900 ms. Then one round.
func _room_steps_to_air() -> void:
	var a_id: String = "11".repeat(32)
	var b_id: String = "99".repeat(32)
	var a = RoomClock.new()
	var b = RoomClock.new()
	a.reset(a_id)
	b.reset(b_id)
	# True time T; A's local = T + 50000, B's local = T + 20000 (B is 30 s behind).
	var skew_a: int = 50000
	var skew_b: int = 20000
	var members: Array = [a_id, b_id]
	var queue: Array = []
	var t: int = 0
	for step in range(0, 40000, 50):
		t = step
		_flush(queue, t, a, b, skew_a, skew_b)
		var pa: Dictionary = a.beacon(t + skew_a, [b_id])
		if not pa.is_empty():
			queue.append({"at": t + 1500, "to": "b", "p": JSON.parse_string(JSON.stringify(pa))})
		var pb: Dictionary = b.beacon(t + skew_b, [a_id])
		if not pb.is_empty():
			queue.append({"at": t + 300, "to": "a", "p": JSON.parse_string(JSON.stringify(pb))})
		a.discipline(members, t + skew_a)
		b.discipline(members, t + skew_b)
	var sa: Dictionary = a.status(t + skew_a)
	var sb: Dictionary = b.status(t + skew_b)
	var radio_gap: float = absf((float(t + skew_a) + float(a.advertisement().bias_ms)) - (float(t + skew_b) + float(b.advertisement().bias_ms)))
	check(bool(sa.ready) and bool(sb.ready) and String(sa.source) == "radio", "the radio pair is ready")
	check(radio_gap > 500.0 and float(sa.error_bound_ms) > radio_gap and float(sb.error_bound_ms) > 500.0,
		"in truth the radio pair is %.0f ms apart and says %.0f" % [radio_gap, float(sa.error_bound_ms)])
	# One pair round at true 40000: A's train at +1400 ms, B's at +4050 ms.
	var r: Array = _round(float(skew_b - skew_a), 1.2, float(40000 + 1400 + skew_a), float(40000 + 4050 + skew_a))
	# r is on A's base for A and on (A's base + theta) = B's base for B: good.
	check(a.air_heard(b_id, "act0-1", r[0], r[1], 0.05, t + skew_a), "A hands in its own stamps")
	check(b.air_heard(a_id, "act0-1", r[2], r[3], 0.05, t + skew_b), "B hands in its own stamps")
	check(not a.air_heard(b_id, "act0-1", [1.0], r[1], 0.0, t + skew_a), "a short hand-in is refused")
	var a_bias_before: float = float(a.advertisement().bias_ms)
	var wire_ok: bool = true
	var seen_b_air: bool = false
	var a_air_while_b_radio: bool = false
	for step in range(40000, 52000, 50):
		t = step
		_flush(queue, t, a, b, skew_a, skew_b)
		var pa: Dictionary = a.beacon(t + skew_a, [b_id])
		if not pa.is_empty():
			wire_ok = wire_ok and HexyMsg.room_clock_valid({"chirp": JSON.parse_string(JSON.stringify(pa))})
			queue.append({"at": t + 1500, "to": "b", "p": JSON.parse_string(JSON.stringify(pa))})
		var pb: Dictionary = b.beacon(t + skew_b, [a_id])
		if not pb.is_empty():
			wire_ok = wire_ok and HexyMsg.room_clock_valid({"chirp": JSON.parse_string(JSON.stringify(pb))})
			queue.append({"at": t + 300, "to": "a", "p": JSON.parse_string(JSON.stringify(pb))})
		a.discipline(members, t + skew_a)
		b.discipline(members, t + skew_b)
		if String(b.status(t + skew_b).source) == "air":
			seen_b_air = true
		if String(a.status(t + skew_a).source) == "air" and String(b.air_status(a_id, t + skew_b).reading.get("round", "")) == "":
			a_air_while_b_radio = true
	sa = a.status(t + skew_a)
	sb = b.status(t + skew_b)
	var room_a: float = float(t + skew_a) + float(a.advertisement().bias_ms)
	var room_b: float = float(t + skew_b) + float(b.advertisement().bias_ms)
	check(wire_ok, "every beacon with air stamps, after a JSON trip, passes the wire check")
	check(seen_b_air and not a_air_while_b_radio, "the larger id steps first; the smaller never reads air before it")
	check(absf(float(a.advertisement().bias_ms) - a_bias_before) < 2.0, "the smaller id kept its own clock (moved %.3f ms)"
		% absf(float(a.advertisement().bias_ms) - a_bias_before))
	check(bool(sa.ready) and bool(sb.ready) and String(sa.source) == "air" and String(sb.source) == "air",
		"both phones read the air (%s, %s)" % [sa.why, sb.why])
	check(float(sa.error_bound_ms) <= 5.0 and float(sb.error_bound_ms) <= 5.0,
		"both bounds are under 5 ms (%.2f, %.2f)" % [float(sa.error_bound_ms), float(sb.error_bound_ms)])
	check(absf(room_a - room_b) <= 1.0 and absf(room_a - room_b) <= float(sa.error_bound_ms),
		"in truth the two room instants now agree within %.3f ms" % absf(room_a - room_b))
	var st: Dictionary = a.air_status(b_id, t + skew_a)
	check(bool(st.aligned) and String(st.reading.round) == "act0-1" and int(st.reading.samples) == AirRound.TRAIN, "air_status names the round")
	# The radio dropping for a while does not drop the air.
	for step in range(52000, 64000, 50):
		t = step
		a.prune([b_id], t + skew_a)
		b.prune([a_id], t + skew_b)
		a.discipline(members, t + skew_a)
		b.discipline(members, t + skew_b)
	check(String(a.status(t + skew_a).source) == "air" and bool(a.status(t + skew_a).ready),
		"twelve seconds without a beacon: still the air, still ready")
	a.prune([], t + skew_a)
	check(a.air_status(b_id, t + skew_a).reading.is_empty(), "a peer that is gone takes its air with it")


func _flush(queue: Array, t: int, a, b, skew_a: int, skew_b: int) -> void:
	var keep: Array = []
	for row: Dictionary in queue:
		if int(row.at) > t:
			keep.append(row)
			continue
		if String(row.to) == "a":
			a.receive(b.id, row.p, t + skew_a)
		else:
			b.receive(a.id, row.p, t + skew_b)
	queue.clear()
	queue.append_array(keep)


func _wire_check() -> void:
	var ok: Dictionary = {"chirp": {"s": 1000, "e": {}, "room": {"epoch": "ab", "bias_ms": 1.5, "air": {"cd": "r1"}},
		"air": {"cd": {"r": "r1", "s": [1.0, 2.0, 3.0, 4.0], "o": [4, 5, 6, 7], "u": 0.05}}}}
	check(HexyMsg.room_clock_valid(ok), "a beacon with air stamps and an air advertisement passes")
	var shapes: Array = [
		{"cd": {"r": "r1", "s": [1, 2], "o": [4, 5, 6], "u": 0.0}},
		{"cd": {"r": "r1", "s": [1, 2, 3.5], "o": [4, 5, 6], "u": 0.0}},
		{"cd": {"r": 7, "s": [1, 2, 3], "o": [4, 5, 6], "u": 0.0}},
		{"cd": {"r": "r1", "s": [1, 2, 3], "o": [4, 5, 6], "u": -1.0}},
		[1, 2, 3],
	]
	for shape: Variant in shapes:
		var p: Dictionary = ok.duplicate(true)
		p.chirp["air"] = shape
		check(not HexyMsg.room_clock_valid(p), "a malformed air part is refused: %s" % JSON.stringify(shape))
	var adv: Dictionary = ok.duplicate(true)
	adv.chirp.room["air"] = {"cd": 5}
	check(not HexyMsg.room_clock_valid(adv), "a malformed air advertisement is refused")
