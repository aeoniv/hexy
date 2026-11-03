extends "res://tests/integration/test_wiring_mesh.gd"
## (gd6, build 754: a Hexy lying beside the A22 went dim, then gone, heard about once a minute)
## a linked peer next to the phone stays bright: its heartbeat (the figure every
## Presence.HEARTBEAT_MS) refreshes it at least every 2 s, for a whole minute, from the
## first blip within 5 s of "A Hexy near".
const Presence = preload("res://scripts/logic/mesh/presence.gd")


func run_case() -> void:
	var a = new_ring(0, true)
	var b = new_ring(1, true)
	var first: int = -1
	for i in range(8):
		beat(1)
		var peers: Variant = a.last_tick.get("peers")
		if first < 0 and peers is Array and not (peers as Array).is_empty() and (peers[0] as Dictionary).get("last_seen_ms") != null:
			first = i + 1
	check(first > 0 and first <= 5, "the first blip within 5 s (%d s)" % first)
	var worst: int = 0
	var bands: Dictionary = {}
	for i in range(60):
		beat(1)
		var p: Dictionary = (a.last_tick.get("peers", []) as Array)[0] if not (a.last_tick.get("peers", []) as Array).is_empty() else {}
		var seen: Variant = p.get("last_seen_ms")
		var age: int = clock.ticks_ms() - int(seen) if seen != null else 999999
		worst = maxi(worst, age)
		bands[String(p.get("band", "none"))] = true
	check(worst <= 2000 + 1000, "a linked peer is heard at least every 2 s for 60 s (worst age %d ms)" % worst)
	check(bands.keys() == ["here"], "and stays bright (here) the whole minute %s" % str(bands.keys()))
	# (ixmesh/7) the Fold folded: its engine stops (no figure heartbeat), its radio still says
	# alive every 2 s; the A22 keeps it bright
	worst = 0
	bands = {}
	for i in range(30):
		clock.advance_ms(1000)
		a.tick(clock.ticks_ms())
		if i % 2 == 0:
			air.alive(b.mesh.link)
		air.flush()
		var p: Dictionary = (a.last_tick.get("peers", []) as Array)[0] if not (a.last_tick.get("peers", []) as Array).is_empty() else {}
		var seen: Variant = p.get("last_seen_ms")
		worst = maxi(worst, clock.ticks_ms() - int(seen) if seen != null else 999999)
		bands[String(p.get("band", "none"))] = true
	check(worst <= 3000 and bands.keys() == ["here"], "its engine paused, its radio's heartbeat keeps it bright for 30 s (worst age %d ms, %s)" % [worst, str(bands.keys())])
	# and without it (no radio heartbeat either), it goes dim: the band is honest
	for i in range(20):
		clock.advance_ms(1000)
		a.tick(clock.ticks_ms())
		air.flush()
	var gone: Dictionary = (a.last_tick.get("peers", []) as Array)[0] if not (a.last_tick.get("peers", []) as Array).is_empty() else {}
	check(String(gone.get("band", "")) != "here", "silent for 20 s, it is no longer bright (%s)" % str(gone.get("band")))
