extends "res://tests/integration/test_wiring_mesh.gd"
## (gd6, build 756: the A22 linked at 19:01:34.9 and said "A Hexy near" at
## 19:01:49.2, 14 s later, and drew no blip at all) THE RADAR SHOWS A LINK AT ONCE.
##   1. a link up, before any hello: a dim, hollow, untouchable blip on the
##      radar's next draw, and the screen is woken for it (found_changed);
##   2. its hello proves the Hexy: within 2 s of the link (one beat) it is a
##      bright blip in the same place and "A Hexy near" is said, while the
##      connection act still waits its mesh.link_after_s (10 s here).
const ConnectScript = preload("res://scripts/integration/model/connect.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")


class FakeModel extends Object:
	var tick: Dictionary = {}
	var _now_ms: int = 0


func _marks(r: Object, fm: FakeModel) -> Array:
	fm.tick = r.last_tick
	fm._now_ms = clock.ticks_ms()
	return ConnectScript.radar_marks(fm)


func run_case() -> void:
	var a = new_ring(0, false)
	a.config.set_value("mesh.link_after_s", 10)
	var woke: Array = [0]
	# a alone: the mesh starts, nobody there
	clock.advance_ms(1000)
	a.tick(clock.ticks_ms())
	a.mesh.found_changed.connect(func() -> void: woke[0] += 1)
	var b = new_ring(1, false)
	b.config.set_value("mesh.link_after_s", 10)
	b.tick(clock.ticks_ms())  # b starts: the link comes up on both ends, no hello delivered yet
	var link_ms: int = clock.ticks_ms()
	check(woke[0] >= 1, "the link wakes the screen at once (found_changed x%d)" % woke[0])
	var found: Variant = a.mesh.found()
	check(found is Array and (found as Array).size() == 1 and String(found[0].hexy) == "", "the link is found before any hello %s" % str(found))
	# the redraw the wake asks for: the same instant, a's tick then the radar
	a.tick(clock.ticks_ms())
	var fm := FakeModel.new()
	var shown: Array = _marks(a, fm)
	check(shown.size() == 1 and String(shown[0].level) == "dim" and bool(shown[0].hollow) and not bool(shown[0].touchable),
		"a dim, hollow, untouchable blip on that frame %s" % str(shown))
	var slot0: int = int(shown[0].slot) if not shown.is_empty() else -1
	# the hellos land: one beat (1 s) later the Hexy is proven, bright, and near
	air.flush()
	clock.advance_ms(1000)
	a.tick(clock.ticks_ms())
	b.tick(clock.ticks_ms())
	air.flush()
	var peers: Array = a.last_tick.get("peers", []) as Array
	var row: Dictionary = peers[0] if not peers.is_empty() else {}
	check(bool(row.get("direct", false)) and row.get("last_seen_ms") is int, "proven within %d ms of the link %s" % [clock.ticks_ms() - link_ms, str(row)])
	check(not bool(row.get("linked", true)), "the connection act still waits its 10 s (linked=%s)" % str(row.get("linked")))
	shown = _marks(a, fm)
	var bright: Array = shown.filter(func(mk: Dictionary) -> bool: return String(mk.level) == "bright")
	check(bright.size() == 1 and String(bright[0].id) == String(row.get("id", "?")) and int(bright[0].slot) == slot0,
		"the blip turns bright in the place its link had (slot %d) %s" % [slot0, str(shown)])
	check(shown.size() == 1, "the dim link mark is gone once proven (%d marks)" % shown.size())
	var said: bool = false
	for l: Dictionary in a.actions._tc_lines:
		if String(l.text) in [ActionsScript.AUTO_SAID, ActionsScript.ASK_SAID]:
			said = true
	check(said and clock.ticks_ms() - link_ms <= 2000, "\"A Hexy near\" within 2 s of the link (%d ms) %s" % [clock.ticks_ms() - link_ms, str(a.actions._tc_lines)])
	fm.free()
