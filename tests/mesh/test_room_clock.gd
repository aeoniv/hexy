extends SceneTree
const EventEnvelope = preload("res://scripts/logic/mesh/event_envelope.gd")
const MeshScript = preload("res://scripts/logic/mesh/mesh.gd")
const Air = preload("res://tests/mesh/support/clock_air.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")
const RoomClock = preload("res://scripts/logic/mesh/room_clock.gd")
const Msg = preload("res://scripts/logic/floor/msg.gd")
const Together = preload("res://scripts/integration/together.gd")
# The wall is sampled inside a deliberately slow pair of tick reads.
class BracketClock extends Clock:
	func wall_ms() -> int:
		advance_us(1250)
		var wall: int = super.wall_ms()
		advance_us(1250)
		return wall


class ActHost extends RefCounted:
	func together_cadence() -> float:
		return 100.0
	func together_steps(_from_ms: float, _to_ms: float) -> Array:
		return []
	func together_journal(_entry: Dictionary) -> Dictionary:
		return {"ok": true}
	func together_happened() -> void:
		pass


var failures: int = 0
var checks: int = 0
var largest_slew_step: float = 0.0
var late_key: int = 0


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print(("PASS: " if ok else "FAIL: ") + what)


func _initialize() -> void:
	var scratch: String = Keys.isolate("b11a_clock")
	_controls()
	var order: Array = range(Keys.COUNT)
	order.sort_custom(func(a: int, b: int) -> bool: return Ledger.hexy_id(Keys.key(a)) < Ledger.hexy_id(Keys.key(b)))
	late_key = int(order[0])
	var baseline: Dictionary = _simulation([order[1], order[2], order[3]], 0, true)
	var relabelled: Dictionary = _simulation([order[3], order[1], order[2]], 0, false)
	var shifted: Dictionary = _simulation([order[1], order[2], order[3]], 72000000, false)
	check(baseline.offsets == relabelled.offsets, "relabelling phones leaves every directed offset unchanged")
	check(baseline.offsets == shifted.offsets, "shifting every clock by 20 hours leaves every offset unchanged")
	_observer_controls()
	_jump_controls()
	_two_phone_act(scratch)
	_slow_pair(30)
	_slow_pair(300)
	Keys.release(scratch)
	Clock.use(null)
	check(checks >= 35, "all clock sections executed")
	quit(1 if failures else 0)


func _two_phone_act(scratch: String) -> void:
	largest_slew_step = 0.0
	var air = Air.new()
	air.auto = false
	var phones: Array = []
	var hosts: Array = []
	var holds: Array = []
	for i in range(2):
		air.use_phone(i, 0)
		var mesh = MeshScript.new()
		mesh.link = air.link()
		mesh.key = Keys.key(i)
		check(mesh.start("pair%d" % i).ok, "a pair phone starts with its signing key")
		phones.append(mesh)
		var host := ActHost.new()
		hosts.append(host)
		var hold := Together.new(mesh, scratch.path_join("pair%d.allies.json" % i), host)
		hold.voice = func(_line: String) -> bool: return true
		hold.buzz = func(_ms: int) -> bool: return true
		holds.append(hold)
		check(hold.holds_session(), "each pair phone holds an ActSession receiver")
	for at in range(0, 30001, 100):
		_tick(air, phones, at)
	air.use_phone(0, 30000)
	var a_clock: Dictionary = phones[0].room_clock_time()
	air.use_phone(1, 30000)
	var b_clock: Dictionary = phones[1].room_clock_time()
	var bound: float = maxf(float(a_clock.get("error_bound_ms", 0.0)), float(b_clock.get("error_bound_ms", 0.0)))
	var a_id: String = String(phones[0].my_id())
	var b_id: String = String(phones[1].my_id())
	var expected_epoch: String = a_id if a_id < b_id else b_id
	air.use_phone(0, 30000)
	var a_bias: float = float(phones[0].wmn.room_clock.advertisement().get("bias_ms", 0.0))
	air.use_phone(1, 30000)
	var b_bias: float = float(phones[1].wmn.room_clock.advertisement().get("bias_ms", 0.0))
	var aligned_bias_error: float = absf((float(air.local_ms(0, 30000)) + a_bias)
		- (float(air.local_ms(1, 30000)) + b_bias))
	check(a_clock.ready and b_clock.ready and a_clock.epoch == b_clock.epoch
		and a_clock.epoch == expected_epoch
		and aligned_bias_error <= bound
		and absf(float(a_clock.instant_ms) - float(b_clock.instant_ms)) <= bound,
		"two real mesh clocks agree on the smaller-id epoch and aligned bias within the stated error bound")
	var a_gathering: Dictionary = phones[0].gathering()
	var b_gathering: Dictionary = phones[1].gathering()
	check(not a_gathering.gathered and not b_gathering.gathered
		and a_gathering.count == 2 and b_gathering.count == 2,
		"two real mesh clocks are ready while the company gathering stays closed")
	air.use_phone(0, 30000)
	var answer: Dictionary = holds[0].start("rhythm")
	check(bool(answer.get("ok", false)) and not String(answer.get("act", "")).is_empty()
		and answer.get("at") is int, "two clocked phones start rhythm through Together and ActSession: %s" % String(answer.get("reason", "")))
	for at in range(30100, 30501, 100):
		_tick(air, phones, at)
	air.use_phone(1, 30500)
	var offer: Dictionary = holds[1].session.current(holds[1].room_now())
	check(offer.get("act") == answer.get("act") and offer.get("at") == answer.get("at")
		and offer.get("state") == "offered", "signed start reaches B with the same act id and instant")
	air.use_phone(1, 30500)
	var joined: Dictionary = holds[1].join(a_id)
	check(bool(joined.get("ok", false)), "B joins the signed offer: %s" % String(joined.get("reason", "")))
	for at in range(30600, 36101, 100):
		_tick(air, phones, at)
	var expected_roster: Array = [a_id, b_id]
	expected_roster.sort()
	for i in range(2):
		air.use_phone(i, 36100)
		var state: Dictionary = holds[i].tick(air.local_ms(i, 36100))
		var current: Dictionary = holds[i].session.current(holds[i].room_now())
		check(current.get("act") == answer.get("act") and current.get("at") == answer.get("at")
			and state.get("phase") == "running" and state.get("roster") == expected_roster,
			"both phones run the same signed rhythm with the two-member roster")
	air.use_phone(0, 36100)
	check(bool(holds[0].stop().get("ok", false)), "starter stops the running rhythm")
	for at in range(36200, 37101, 100):
		_tick(air, phones, at)
	_pair_return(air, phones, holds, 1, 37200, expected_epoch)
	_pair_return(air, phones, holds, 0, 75200, expected_epoch)
	check(largest_slew_step <= 0.101, "pair departures and returns preserve the 1 ms/s slew limit")
	for hold in holds:
		hold.close()
	for phone in phones:
		air.use_phone(phones.find(phone), 113200)
		phone.stop()
	air.delayed.clear()
	for radio in air._links:
		radio.air = null
	air._links.clear()


## The same signed JSON envelope as the phone, with Nearby-sized flight times.
func _slow_pair(wall_gap_ms: int) -> void:
	var air = Air.new()
	air.auto = false
	air.offsets = [10000, 10000 + wall_gap_ms]
	air.ppm = [0.0, 0.0]
	air.delay_min_ms = 500
	air.delay_jitter_ms = 1201
	air.delay_forward_ms = 300
	var phones: Array = []
	for i in range(2):
		air.use_phone(i, 0)
		var mesh = MeshScript.new()
		mesh.link = air.link()
		mesh.key = Keys.key(i)
		check(mesh.start("slow%d" % i).ok, "slow pair starts with its signing key")
		phones.append(mesh)
	var ready_at: int = -1
	for at in range(0, 20001, 100):
		_tick(air, phones, at)
		if ready_at < 0:
			var both: bool = true
			for i in range(2):
				air.use_phone(i, at)
				both = both and bool(phones[i].room_clock_time().ready)
			if both:
				ready_at = at
	var states: Array = []
	var bounds: Array = []
	for i in range(2):
		air.use_phone(i, 20000)
		states.append(phones[i].room_clock_time())
		bounds.append(float(states[i].get("error_bound_ms", 0.0)))
	var difference: float = absf(float(states[0].get("instant_ms", 0.0))
		- float(states[1].get("instant_ms", 0.0)))
	check(air.clock_messages > 0 and air.wire_bad == 0,
		"slow pair sends valid signed JSON room-clock envelopes")
	check(ready_at >= 0 and ready_at <= 20000 and states[0].ready and states[1].ready,
		"slow asymmetric pair with %d ms wall gap is ready by 20 seconds (at %d ms)" % [wall_gap_ms, ready_at])
	check(difference <= maxf(bounds[0], bounds[1]),
		"slow pair's measured instant difference stays inside its reported bound")
	check(maxf(bounds[0], bounds[1]) > 50.0,
		"slow Nearby packets do not claim a 50 ms agreement bound")
	for i in range(2):
		air.use_phone(i, 20000)
		phones[i].stop()
	air.delayed.clear()
	for radio in air._links:
		radio.air = null
	air._links.clear()


func _pair_return(air, phones: Array, holds: Array, departing: int, leave_at: int, epoch: String) -> void:
	var survivor: int = 1 - departing
	air.use_phone(departing, leave_at)
	phones[departing].stop()
	for at in range(leave_at, leave_at + 8101, 100):
		_tick(air, phones, at)
	air.use_phone(survivor, leave_at + 8100)
	var alone: Dictionary = phones[survivor].room_clock_time()
	var gathering: Dictionary = phones[survivor].gathering()
	check(not alone.ready and not gathering.gathered and gathering.count == 1
		and phones[survivor].clock_for(phones[departing].my_id()).is_empty(),
		"either partner leaving removes room readiness and gathering")
	air.use_phone(survivor, leave_at + 8100)
	var refused: Dictionary = holds[survivor].start("rhythm")
	check(not bool(refused.get("ok", false)), "a lone phone cannot start rhythm")
	var return_at: int = leave_at + 8200
	air.use_phone(departing, return_at)
	check(bool(phones[departing].start("pair%d" % departing).get("ok", false)),
		"departed phone returns with its signing key")
	for at in range(return_at, return_at + 29801, 100):
		_tick(air, phones, at)
	var end_at: int = return_at + 29800
	var states: Array = []
	var biases: Array = []
	var bound: float = 0.0
	for i in range(2):
		air.use_phone(i, end_at)
		var state: Dictionary = phones[i].room_clock_time()
		states.append(state)
		var error_bound: Variant = state.get("error_bound_ms")
		if error_bound is int or error_bound is float:
			bound = maxf(bound, float(error_bound))
		air.use_phone(i, end_at)
		biases.append(float(phones[i].wmn.room_clock.advertisement().get("bias_ms", 0.0)))
		air.use_phone(i, end_at)
		var reading: Dictionary = phones[i].clock_for(phones[1 - i].my_id())
		check(bool(reading.get("ready", false)) and int(reading.get("samples", 0)) >= 4,
			"return builds fresh signed clock rounds on each phone")
	var aligned: float = absf(float(air.local_ms(0, end_at)) + float(biases[0])
		- float(air.local_ms(1, end_at)) - float(biases[1]))
	check(states[0].ready and states[1].ready and states[0].epoch == states[1].epoch
		and states[0].epoch == epoch and aligned <= bound
		and absf(float(states[0].instant_ms) - float(states[1].instant_ms)) <= bound,
		"returned pair shares its epoch and aligned bias within the clock bound")
	for i in range(2):
		air.use_phone(i, end_at)
		check(not phones[i].gathering().gathered and phones[i].gathering().count == 2,
			"returned partner restores the pair clock without a company gathering")


func _controls() -> void:
	var c = RoomClock.new()
	c.reset("a")
	c.discipline(["a"], 0)
	var alone: Dictionary = c.status(0)
	check(not alone.ready and alone.epoch == "" and alone.instant_ms == null,
		"one member alone never establishes a ready room clock")
	c.beacon(0, ["b"])
	check(not c.receive("b", {"s": 36000000, "e": {}}, 10) and c.offset("b", 10).is_empty(),
		"missing echo has no offset, even with a ten-hour clock gap")
	check(not c.receive("b", {"s": 36000001, "e": {"a": [999, 36000000]}}, 20), "echo must name a stamp actually sent")
	for i in range(1, 6):
		var t: int = i * 2000
		c.beacon(t, ["b"])
		c.receive("b", {"s": t + 36000020, "e": {"a": [t, t + 36000010]}}, t + 30)
	check(c.offset("b", 10030).get("ready", false), "four fresh narrow rounds open readiness")
	c.discipline(["a", "b"], 10030)
	var unready: Dictionary = c.status(10030)
	check(not unready.ready and unready.epoch == "a" and unready.instant_ms == null and unready.error_bound_ms == null,
		"a ready peer offset without its room advertisement leaves room time unavailable")
	c.receive("b", {"s": 36011000, "e": {"a": [10000, 36010010]}}, 11010)
	var repeated: Dictionary = c.offset("b", 11010)
	check(repeated.get("samples", 0) == 5 and repeated.get("age_ms", 0) == 980,
		"repeated fresh echo neither adds a sample nor renews freshness")
	check(c.offset("b", 16031).is_empty(), "stale offset is absent, not a confident cached median")
	c.receive("b", {"s": 36012000, "e": {}}, 12000)
	check(c.offset("b", 12000).is_empty(), "a missing echo revokes an already ready offset immediately")
	check(not c.receive("b", {"s": 36020000, "e": {"a": [10000, 36010010]}}, 20000)
		and c.offset("b", 20000).is_empty(), "an echo older than six seconds cannot resurrect an offset")
	check(c.to_room(12000.0, 12000) == null, "room conversion absent before a ready room")
	var noisy := ChirpClock.new()
	for i in range(40):
		noisy.round_trip(i * 2000, i * 2000 + 20 + (40 if i % 2 else 0), i * 2000 + 90, i * 2000 + 100)
	check(noisy.sample_count() == 32 and noisy.reading(78100).ready
		and noisy.reading(78100).error_bound_ms > 50.0,
		"last 32 broad rounds retain an honest bound when ready")
	check(not Msg.room_clock_valid({"chirp": {"s": "bad", "e": {}}}), "wire schema refuses a nonnumeric stamp")
	check(not Msg.room_clock_valid({"chirp": {"s": 1, "e": {"x": [1, -1]}}}), "wire schema refuses a malformed echo")


func _tick(air, phones: Array, at: int) -> void:
	air.advance(at)
	for i in range(phones.size()):
		if phones[i] != null and phones[i].started:
			air.use_phone(i, at)
			var before: Dictionary = phones[i].wmn.room_clock.advertisement()
			phones[i].pump(air.local_ms(i, at), null)
			var after: Dictionary = phones[i].wmn.room_clock.advertisement()
			if not before.is_empty() and not after.is_empty():
				largest_slew_step = maxf(largest_slew_step, absf(float(after.bias_ms) - float(before.bias_ms)))


func _simulation(keys: Array, shift: int, transitions: bool) -> Dictionary:
	var air = Air.new()
	air.auto = false
	air.shift_ms = shift
	var phones: Array = []
	var radios: Array = []
	for i in range(3):
		air.use_phone(i, 0)
		var mesh = MeshScript.new()
		var radio = air.link()
		radios.append(radio)
		mesh.link = radio
		mesh.key = Keys.key(keys[i])
		check(mesh.start("phone%d" % i).ok, "stand-in phone starts with a signing key")
		phones.append(mesh)
	var snapshots: Array = []
	for at in range(0, 600001, 500):
		_tick(air, phones, at)
		if at in [10000, 60000, 600000]:
			var snap: Dictionary = _measure(air, phones, at, transitions)
			snapshots.append(snap.offsets)
	check(air.clock_messages >= 897 and air.wire_bad == 0, "two-second stamps travel in signed one-hop envelopes")
	if transitions:
		_transitions(air, phones, radios)
	for phone in phones:
		if phone != null:
			phone.stop()
	air.delayed.clear()
	for radio in air._links:
		radio.air = null
	air._links.clear()
	return {"offsets": snapshots}


func _measure(air, phones: Array, at: int, report: bool) -> Dictionary:
	var offsets: Array = []
	var bounds: Array = []
	var error: float = 0.0
	var rms: float = 0.0
	var ready: int = 0
	var absent: int = 0
	for i in range(3):
		air.use_phone(i, at)
		var row: Array = []
		var bound_row: Array = []
		for j in range(3):
			if i == j:
				bound_row.append(0.0)
				row.append(0)
				continue
			var reading: Dictionary = phones[i].clock_for(phones[j].my_id())
			if reading.is_empty():
				absent += 1
				row.append(null)
				continue
			bound_row.append(float(reading.error_bound_ms))
			var want: int = air.local_ms(j, at) - air.local_ms(i, at)
			var delta: float = absf(float(reading.offset_ms) - want)
			error = maxf(error, delta)
			rms += delta * delta
			ready += 1 if reading.ready else 0
			row.append(reading.offset_ms)
		offsets.append(row)
		bounds.append(bound_row)
	check(absent == 0, "offset to each direct phone is present at %d s" % (at / 1000))
	if absent != 0:
		return {"offsets": offsets}
	var anti: float = 0.0
	for i in range(3):
		for j in range(3):
			anti = maxf(anti, absf(float(offsets[i][j] + offsets[j][i])))
	var cycle: float = absf(float(offsets[0][1] + offsets[1][2] + offsets[2][0]))
	# 4 ms maximum half-asymmetry + <2 ms median drift lag + 1 ms rounding.
	check(error <= 7.0 and (at < 60000 or ready == 6), "offsets within 7 ms budget; all ready by 60 s (%d s)" % (at / 1000))
	for i in range(3):
		for j in range(i + 1, 3):
			check(absf(float(offsets[i][j] + offsets[j][i])) <= bounds[i][j] + bounds[j][i],
				"antisymmetry within stated bounds at %d s" % (at / 1000))
	check(cycle <= bounds[0][1] + bounds[1][2] + bounds[2][0],
		"triangle within stated bounds at %d s" % (at / 1000))
	var instants: Array = []
	for i in range(3):
		air.use_phone(i, at)
		var room: Dictionary = phones[i].room_clock_time()
		if at >= 60000:
			var gathering: Dictionary = phones[i].gathering()
			var events: Array = phones[i].take_gatherings()
			check(gathering.gathered and gathering.count == 3 and gathering.who.size() == 3,
				"three real mesh stacks sense the same direct gathering")
			check(events.size() == (1 if at == 60000 else 0), "gathering start is delivered once across mesh ticks")
			check(gathering.get("clock_base") == Clock.BASE and gathering.get("clock_id") == phones[i].my_id()
				and phones[i].gathering_company().get("clock_base") == Clock.BASE,
				"mesh gathering and company expose local clock provenance")
			check(gathering.figure == null, "clock-only peers do not invent figures for the journal")
		if room.ready:
			instants.append(float(room.instant_ms))
			var local: float = float(air.local_ms(i, at)) + 500.0
			check(absf(float(phones[i].room_clock_to_local(phones[i].room_clock_to_room(local))) - local) < 0.001,
				"room/local conversion round trips")
	if at >= 60000:
		check(instants.size() == 3 and instants.max() - instants.min() <= 12.0, "three phones agree on room instant within 12 ms")
	if report:
		print("MEASURE seconds=%d max_error_ms=%.3f rms_ms=%.3f antisymmetry_ms=%.3f triangle_ms=%.3f ready=%d/6 room_spread_ms=%s" %
			[at / 1000, error, sqrt(rms / 6.0), anti, cycle, ready,
			str(instants.max() - instants.min()) if instants.size() == 3 else "absent"])
	return {"offsets": offsets}


func _transitions(air, phones: Array, radios: Array) -> void:
	largest_slew_step = 0.0
	var before: Array = []
	for i in range(3):
		air.use_phone(i, 600000)
		if not phones[i].room_clock_time().ready:
			check(false, "ready room required before membership transition measurements")
			return
		before.append(phones[i].room_clock_time().instant_ms)
	# A fourth id lower than the current root must adopt the established time.
	var fourth = MeshScript.new()
	air.use_phone(3, 600000)
	fourth.link = air.link()
	fourth.key = Keys.key(late_key)
	check(fourth.start("late").ok, "fourth stand-in joins")
	phones.append(fourth)
	_tick(air, phones, 600000)
	var join_step: float = 0.0
	for i in range(3):
		air.use_phone(i, 600000)
		join_step = maxf(join_step, absf(float(phones[i].wmn.room_clock.advertisement().bias_ms) + air.local_ms(i, 600000) - float(before[i])))
		check(join_step < 0.001,
			"joining at the same instant steps an existing room clock by 0 ms")
	for at in range(600100, 620001, 100):
		_tick(air, phones, at)
	var step: float = 0.0
	for i in range(3):
		air.use_phone(i, 620000)
		var value: Variant = phones[i].room_clock_time().instant_ms
		check(value != null, "existing phone regains room readiness after joining exchange")
		if value != null:
			step = maxf(step, absf(float(value) - float(before[i]) - (air.local_ms(i, 620000) - air.local_ms(i, 600000))))
	check(step <= 20.001, "join correction obeys 1 ms/s slew, no epoch jump")
	print("MEASURE join_bias_change_over_20s_ms=%.3f" % step)
	air.use_phone(3, 620000)
	var root: String = String(fourth.room_clock_time().epoch)
	check(root == phones[0].my_id() and fourth.my_id() < root, "a lower-id arrival adopts the established room epoch")
	var departing: int = -1
	for i in range(phones.size()):
		if phones[i].my_id() == root:
			departing = i
	check(departing >= 0, "initial anchor is identified for departure test")
	var survivor: int = (departing + 1) % 3
	air.use_phone(survivor, 620000)
	var bias_before: Dictionary = phones[survivor].wmn.room_clock.advertisement()
	phones[departing].stop()
	phones[departing] = null
	_tick(air, phones, 620000)
	air.use_phone(survivor, 620000)
	var bias_after: Dictionary = phones[survivor].wmn.room_clock.advertisement()
	var leave_step: float = absf(float(bias_before.bias_ms) - float(bias_after.bias_ms))
	check(bias_before == bias_after, "anchor departure at same instant changes room time by exactly 0 ms")
	for at in range(620100, 636001, 100):
		_tick(air, phones, at)
	var instants: Array = []
	for i in range(phones.size()):
		if phones[i] != null:
			air.use_phone(i, 636000)
			var state: Dictionary = phones[i].room_clock_time()
			if state.ready:
				instants.append(state.instant_ms)
	check(instants.size() == 3 and instants.max() - instants.min() <= 12.0, "survivors retain one room time after anchor leaves")
	check(largest_slew_step <= 0.101, "every 100 ms update changes existing room bias by at most 0.1 ms")
	print("MEASURE join_step_ms=%.3f anchor_leave_step_ms=%.3f largest_100ms_slew_ms=%.3f survivor_spread_ms=%s" %
		[join_step, leave_step, largest_slew_step, str(instants.max() - instants.min()) if instants.size() == 3 else "absent"])
	# Even a current direct signer's stamp is refused when marked relayed.
	var observer: int = survivor
	var sender: int = (observer + 1) % phones.size()
	while phones[sender] == null or sender == observer:
		sender = (sender + 1) % phones.size()
	air.use_phone(observer, 636000)
	var sender_id: String = phones[sender].my_id()
	var reading: Dictionary = phones[observer].clock_for(sender_id)
	phones[observer].wmn._room_clock_heard({"src": sender_id, "kind": Msg.KIND_ROOM_CLOCK,
		"hops": 1, "t0": 1, "body": {"chirp": {"s": 999999999, "e": {}}}})
	check(phones[observer].clock_for(sender_id) == reading, "a relayed clock stamp cannot change even a directly linked peer's offset")
	var relay: int = -1
	for i in range(phones.size()):
		if phones[i] != null and i != sender and i != observer:
			relay = i
	var forwarded: Dictionary = phones[sender].wmn.fabric._envelope(Msg.KIND_ROOM_CLOCK,
		{"chirp": {"s": air.local_ms(sender, 636100), "e": {}, "room": {}}}, 1, EventEnvelope.PROV_SELF)
	check(EventEnvelope.check(forwarded) == "" and int(forwarded.hops) == 0
		and phones[observer].wmn.fabric._peer_src.get(phones[relay].link.endpoint) == phones[relay].my_id(),
		"forwarding control has a valid signature, zero hops and a proven different endpoint signer")
	air.inject(phones[relay].link, JSON.stringify(forwarded))
	air.advance(636050)
	air.use_phone(observer, 636050)
	var after_forward: Dictionary = phones[observer].clock_for(sender_id)
	check(not reading.is_empty() and not after_forward.is_empty()
		and reading.samples == after_forward.samples and reading.offset_ms == after_forward.offset_ms,
		"signed stamp forwarded over another endpoint is refused even with hops zero and a direct link to its signer")
	# A line topology cannot produce a clock offset to a relayed-only phone.
	var live: Array = []
	for i in range(phones.size()):
		if phones[i] != null:
			live.append(i)
	var left: int = live[0]
	var right: int = live[2]
	air.reach(phones[left].link, phones[right].link, false)
	air.use_phone(left, 636000)
	check(phones[left].clock_for(phones[right].my_id()).is_empty(), "link loss removes offset immediately even when peer remains relayed")
	# Drop the remaining direct links too; a pair would still be a room.
	for i in range(live.size()):
		for j in range(i + 1, live.size()):
			air.reach(phones[live[i]].link, phones[live[j]].link, false)
	for at in range(636100, 644001, 100):
		_tick(air, phones, at)
	for i in live:
		air.use_phone(i, 644000)
		var events: Array = phones[i].take_gatherings()
		var ends: int = 0
		for event in events:
			ends += 1 if event.kind == "end" else 0
		check(not phones[i].gathering().gathered and ends == 1, "mesh room losing every direct link ends gathering once after grace")


func _jump_controls() -> void:
	# Actual facade and injected Clock; no second system-time reader.
	for jump in [1, -1, 3, -3, 5, -5, 50, -50, 1000, -1000, 2000, -2000, 4000, -4000]:
		var clock = Clock.fake(10000)
		Clock.use(clock)
		var mesh = MeshScript.new()
		mesh.wmn = MeshScript.WmnScript.new()
		mesh.started = true
		mesh.wmn._started = true
		var c = mesh.wmn.room_clock
		c.reset("a")
		# Tick establishes the production clock observer via the public read.
		mesh.room_clock_time()
		for i in range(4):
			clock.advance_ms(2000)
			var now: int = clock.ticks_ms()
			c.beacon(now, ["b", "c"])
			for who in ["b", "c"]:
				c.receive(who, {"s": now + 10, "e": {"a": [now, now + 10]},
					"room": {"epoch": "a", "bias_ms": 0.0}}, now + 20)
			clock.advance_ms(20)
			c.discipline(["a", "b", "c"], clock.ticks_ms())
		check(mesh.room_clock_time().ready, "jump control begins with a ready room")
		var old_stamp: int = clock.ticks_ms() - 20
		# Elapsed time keeps a backwards jump monotonic: the gap detector,
		# not just the backwards-tick guard, must catch it.
		var bound_before: float = float(mesh.room_clock_time().error_bound_ms)
		var round_bound: float = float(c._peers["b"].reading(clock.ticks_ms()).error_bound_ms)
		clock.advance_ms(1100)
		var true_instant: float = float(clock.ticks_ms())
		if absi(jump) == 2000:
			clock.set_wall_ms(clock.wall_ms() + jump)
		else:
			clock._fake_ticks_us += jump * 1000
		var unseen: Dictionary = mesh.room_clock_time()
		if absi(jump) == 1 or absi(jump) == 3 or absi(jump) == 5 or absi(jump) == 50 or absi(jump) == 1000:
			check(not unseen.ready or absf(float(unseen.instant_ms) - true_instant) <= float(unseen.error_bound_ms),
				"%d ms jump never leaves a ready room outside its stated bound" % jump)
		if absi(jump) == 1:
			check(unseen.ready and bound_before >= round_bound + 2.0
				and float(unseen.error_bound_ms) >= round_bound + 2.0,
				"%d ms hidden jump reserves 2 ms above measured round error" % jump)
			# The retained intersection prevents successive small jumps creeping away.
			clock._fake_ticks_us += jump * 1000
			var twice: Dictionary = mesh.room_clock_time()
			check(not twice.ready or absf(float(twice.instant_ms) - true_instant) <= float(twice.error_bound_ms),
				"two %d ms jumps cannot leave an out-of-bound ready room" % jump)
		check(mesh.room_clock_to_room(float(clock.ticks_ms())) == null and mesh.room_clock_to_local(18000.0) == null,
			"clock jump revokes conversions before a tick or delivery")
		var state: Dictionary = mesh.room_clock_time()
		check(not state.ready and state.instant_ms == null and c.offset("b", clock.ticks_ms()).is_empty(),
			"%d ms jump clears pre-jump offsets and room instant immediately" % jump)
		check(not c.receive("b", {"s": old_stamp + 11, "e": {"a": [old_stamp, old_stamp + 10]}}, clock.ticks_ms()),
			"a delayed pre-jump echo cannot seed the new history")
		if jump == -4000:
			clock.advance_ms(old_stamp - clock.ticks_ms())
			check(c.beacon(clock.ticks_ms(), ["b", "c"]).is_empty(),
				"backwards ticks cannot reuse a pre-jump sent stamp")
		for i in range(4):
			clock.advance_ms(2000)
			var now: int = clock.ticks_ms()
			c.beacon(now, ["b", "c"])
			for who in ["b", "c"]:
				c.receive(who, {"s": now + 10, "e": {"a": [now, now + 10]},
					"room": {"epoch": "a", "bias_ms": 0.0}}, now + 20)
			clock.advance_ms(20)
			c.discipline(["a", "b", "c"], clock.ticks_ms())
			check(mesh.room_clock_time().ready == (i == 3), "only four fresh post-jump rounds rebuild readiness")
		mesh.started = false
		mesh.wmn._started = false
		mesh.wmn.free()
		mesh.wmn = null


func _observer_controls() -> void:
	var clock := BracketClock.new()
	clock._fake = true
	clock._fake_ticks_us = 10000250
	clock._fake_wall_us = 1790000000000750
	Clock.use(clock)
	var c = RoomClock.new(true)
	c.reset("a")
	for i in range(4):
		clock.advance_ms(2000)
		var now: int = clock.ticks_ms()
		c.beacon(now, ["b"])
		c.receive("b", {"s": now + 10, "e": {"a": [now, now + 10]}}, now + 20)
		clock.advance_ms(20)
	var reading: Dictionary = c.offset("b", clock.ticks_ms())
	check(not reading.is_empty() and reading.ready,
		"fractional wall truncation and 2.5 ms read brackets preserve fresh rounds")
	check(not reading.is_empty() and reading.error_bound_ms == 18.0,
		"2.5 ms read span reserves 7 ms hidden change above the 11 ms round bound")
	# (build 730) a wall read stalled 2.1 s across is dropped: the bound stays the measured one
	c.observe_read(clock.ticks_us(), clock.wall_ms(), clock.ticks_us() + 2135000)
	check(c.offset("b", clock.ticks_ms()).get("error_bound_ms") == 18.0,
		"a stalled wall read (2.1 s bracket) does not widen the bound to ~4270 ms")
	clock._fake_ticks_us += 10000
	check(c.offset("b", clock.ticks_ms()).is_empty(),
		"10 ms discontinuity beyond measured read jitter discards mapping")
