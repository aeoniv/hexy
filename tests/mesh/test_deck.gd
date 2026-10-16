extends SceneTree
const DeckPart := preload("res://scripts/logic/mesh/deck.gd")
var checks := 0
var failures := 0
var phones: Dictionary = {}
var offsets := {"a": 0.0, "b": 740.0, "c": -1300.0}
var joined: Array = ["a", "b", "c"]
var queue: Array = []
var capture: Array = []

func check(ok: bool, label: String) -> void:
	checks += 1
	if ok:
		print("PASS: ", label)
	if not ok:
		failures += 1
		printerr("FAIL: ", label)

func reset() -> void:
	phones = {"a": DeckPart.new("a"), "b": DeckPart.new("b"), "c": DeckPart.new("c")}
	queue.clear()
	capture.clear()

## Shell's handed-in mapping. These distinct local clock readings are
## converted ONCE, before calling the deck, as room_clock.to_room does.
func room_now(id: String, local_ms: float) -> float:
	return local_ms + float(offsets[id])

func put(src: String, result: Dictionary) -> void:
	for row: Dictionary in result.send:
		check(joined.has(row.to) and row.to != src, "only joined recipients")
		var packet := {"src": src, "to": row.to, "msg": JSON.parse_string(JSON.stringify(row.msg))}
		queue.append(packet)
		capture.append(packet.duplicate(true))

func deliver(room_ms: float, index: int = 0, drop: bool = false, drift: Variant = null) -> Dictionary:
	var p: Dictionary = queue[index]
	queue.remove_at(index)
	if drop:
		return {}
	var local_ms: float = room_ms - float(offsets[p.to])
	var result: Dictionary = phones[p.to].on_event(p.src, p.msg, room_now(p.to, local_ms), joined, drift)
	put(p.to, result)
	return result

func start_three() -> void:
	put("a", phones.a.start("hash-of-ready-track", 240000, 10000, 7000, joined))
	deliver(7100, 1, false, 120.0) # shuffle and different delivery times
	deliver(7250, 0, false, -30.0)

func _initialize() -> void:
	test_stages()
	test_clock_and_join()
	test_drift()
	test_transport()
	print("TOTAL deck: %d checks, %d failed" % [checks, failures])
	quit(1 if failures else 0)

func test_stages() -> void:
	var d := DeckPart.new("a", 246000000)
	for delay in [-2001.0, -2000.0, -1.0, 5001.0]:
		var r := d.accept_cue("song", 60000, 10000 + delay, 10000, 203000000)
		check(not r.ok and r.action == "refuse" and r.reason != "", "negative or outside cue refused with reason")
		check(d.state(10000).track == null, "refused cue does not arm")
	for delay in [0.0, 1.0, 3000.0, 5000.0]:
		var r := d.accept_cue("song", 60000, 10000 + delay, 10000, 203000000)
		check(r.ok and r.due_ms == 10000 + delay - 43, "cue keeps its corrected command time even when already due")
	# Correction may cross the upper bound after acceptance; cannot rescue an
	# invalid original delay. These catch the order, not just the arithmetic.
	var slow := DeckPart.new("b", 0)
	check(slow.accept_cue("song", 60000, 15000, 10000, 500000000).due_ms == 15500, "valid delay can move beyond bound after lag")
	check(not d.accept_cue("song", 60000, 15001, 10000, 0).ok, "lag cannot rescue invalid clock delay")
	d.accept_cue("song", 60000, 10000, 7000)
	check(d.playback_due(9999).wait_ms == 1, "playback waits until due")
	check(d.playback_due(11500).seek_ms == 1500, "exactly 1500 late seeks")
	check(d.playback_due(11501).action == "none", "cue disarmed after play")
	d.accept_cue("song", 60000, 10000, 7000)
	var late := d.tick(11501)
	check(not late.ok and "1500" in late.reason, "1501 late playback refused")
	check(d.tick(11502).action == "none", "refused playback disarmed")
	check(d.join_song("song", 60000, 10000, 70000).action == "stop", "mid-song path stops at exact end")
	check(d.join_song("song", 60000, 10000, 80000).action == "stop", "ended song not misclassified as late cue")
	check(d.join_song("song", 60000, 10000, 60000).seek_ms == 50000, "mid-song seek has no lateness cap")
	check(d.tick(70000).action == "stop", "running song stops at end")
	for value in [null, NAN, "30", {}, []]:
		var bend := DeckPart.pitch_bend(value)
		check(bend.rate == 1.0 and bend.bend_case == "unknown drift", "unknown drift named")
	for value in [INF, -INF, 200.01, -200.01]:
		var bend := DeckPart.pitch_bend(value)
		check(bend.rate == 1.0 and bend.bend_case == "outside 200 ppm", "outside drift including infinity named")
	for value in [-200.0, 0.0, 200.0]:
		var bend := DeckPart.pitch_bend(value)
		check(bend.rate == 1.0 + value * 1e-6 and bend.bend_case == "bent", "inside drift inclusive edges")

func test_clock_and_join() -> void:
	reset()
	start_three()
	for id: String in phones:
		var local_due := 10000.0 - float(offsets[id])
		check(phones[id].state(9000).due_ms == 10000, "three local bases name one room instant")
		check(phones[id].tick(room_now(id, local_due - 1)).action == "wait", "each phone waits on its local base")
		check(phones[id].tick(room_now(id, local_due)).seek_ms == 0, "each starts at common instant")
	var arriving := DeckPart.new("late")
	var r := arriving.join_song("hash-of-ready-track", 240000, 10000, 45000)
	check(r.seek_ms == 35000 and r.seek_ms == phones.a.position(45000), "late joiner 35 seconds in lands on current sample")
	# A cue delayed in the router is receipt, not a mid-song join.
	reset()
	put("a", phones.a.start("song", 60000, 10000, 7000, joined))
	var missed := deliver(10001)
	check(not missed.ok and "after its instant" in missed.reason, "delayed cue rejected at receipt")
	deliver(10001, 0, true)
	check(phones.c.state(10001).track == null, "dropped cue does not invent track state")

func test_drift() -> void:
	reset()
	start_three()
	for id: String in phones:
		phones[id].tick(10000)
	# Source sign: measured ppm = sender crystal minus follower crystal.
	# b is +30 ppm fast; c is -120 ppm slow. Integrate the actual player
	# position in one-second steps for 180 s, both with and without returned rate.
	var errors := {"b": 30.0, "c": -120.0}
	var corrected := {"b": 0.0, "c": 0.0}
	var straight := {"b": 0.0, "c": 0.0}
	var max_error := 0.0
	for second in range(1, 181):
		var now := 10000.0 + second * 1000.0
		phones.a.tick(now)
		for id: String in errors:
			phones[id].tick(now)
			var crystal: float = 1.0 + float(errors[id]) * 1e-6
			corrected[id] += 1000.0 * crystal * float(phones[id].state(now).rate)
			straight[id] += 1000.0 * crystal
			var error: float = absf(float(corrected[id]) - float(phones.a.position(now)))
			max_error = maxf(max_error, error)
	check(max_error < 0.01, "stepped 3-minute bend stays below 0.01 ms error")
	check(absf(straight.b - 180000.0) > 5.0 and absf(straight.c - 180000.0) > 20.0, "unbent controls leave same error bound")
	check(phones.a.state(190000).rate == 1.0, "starter remains reference rate 1")

func test_transport() -> void:
	reset()
	start_three()
	for id: String in phones:
		phones[id].tick(10000)
	var before: Dictionary = phones.a.state(12000)
	check(not phones.a.request_pause("outsider", 12000, joined).ok, "unjoined pause refused")
	check(phones.a.state(12000) == before, "unjoined pause changes nothing")
	# Joined b presses on its own base. Stamp once, then delay deliveries.
	var pause: Dictionary = phones.b.request_pause("b", room_now("b", 12000 - offsets.b), joined)
	check(pause.instant_ms == 12500 and pause.position_ms == 2500, "pause stores position at flip, not press")
	put("b", pause)
	var replay: Dictionary = queue[0].duplicate(true)
	deliver(12400, 1)
	deliver(12499)
	for id: String in phones:
		check(phones[id].tick(12499).action == "none" and phones[id].state(12499).mode == "playing", "pause never flips early")
		var r: Dictionary = phones[id].tick(12500)
		check(r.action == "pause" and r.seek_ms == 2500, "all three pause at one instant")
		check(phones[id].position(15000) == 2500, "paused position held")
	before = phones.a.state(16000)
	check(not phones.a.request_resume("outsider", 16000, joined).ok and phones.a.state(16000) == before, "unjoined resume changes nothing")
	var resume: Dictionary = phones.c.request_resume("c", 16000, joined)
	check(resume.instant_ms == 16500 and resume.position_ms == 2500, "resume stamps 500 out from stored position")
	put("c", resume)
	deliver(16100, 1)
	deliver(16400)
	for id: String in phones:
		check(phones[id].tick(16499).action == "none" and phones[id].state(16499).mode == "paused", "resume never flips early")
		var r: Dictionary = phones[id].tick(16500)
		check(r.action == "seek" and r.seek_ms == 2500, "three resumes start from stored position")
		check(phones[id].position(17500) == 3500, "same position after resume")
	var stale: Dictionary = phones[replay.to].on_event(replay.src, replay.msg, 17500, joined)
	check(stale.action == "none" and phones[replay.to].state(17500).flip_ms == null, "old pause cannot undo resume")
	var forged: Dictionary = replay.msg.duplicate(true)
	forged.generation = 100
	before = phones.a.state(17500)
	check(not phones.a.on_event("outsider", forged, 17500, joined).ok and phones.a.state(17500) == before, "unjoined wire command changes nothing")
	# A late pause tick freezes the stamped position, not delivery position.
	put("a", phones.a.request_pause("a", 18000, joined))
	deliver(19000)
	check(phones.b.tick(19000).seek_ms == 4500, "late pause still freezes at stamped position")
	deliver(19000)
	phones.a.tick(19000)
	phones.c.tick(19000)
	put("b", phones.b.request_resume("b", 20000, joined))
	deliver(21000)
	check(phones.a.tick(21000).seek_ms == 5000, "late resume seeks from stored position plus elapsed time")
	deliver(21000)
