extends "res://tests/integration/test_wiring_mesh.gd"
## OWN TEST (gd6 fix, Fold build 696: a Hexy near, "no step cadence on this phone", the
## rule's rhythm did nothing): A RHYTHM NEVER FAILS FOR WANT OF A CADENCE. Two real rings
## over simulated air, linked, neither with a step cadence:
##   start     act_start rhythm: ok (the shared offer when the room clock lets it, else
##             on this phone at once), never "no step cadence"
##   rule      a rule's fire (Trigger.run, the screen's road) with the Hexy near: ok
##   alone     solo with no cadence: 1 s a beat ("rhythm_start members=1 via=solo period_ms=1000")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Trigger = preload("res://scripts/integration/model/trigger.gd")


func _proof(prefix: String) -> Array:
	return ProofScript.tail.filter(func(l): return String(l).begins_with("hexy proof: " + prefix))


func run_case() -> void:
	var a = new_ring(0, true)
	var b = new_ring(1, true)
	beat(3)
	check(a.mesh.is_linked(b.mesh.my_id()), "the two Hexys are linked")
	check(a.actions.together_cadence() == null, "no step cadence on this phone")
	ProofScript.tail.clear()
	var r: Dictionary = a.act("act_start", {"kind": "rhythm"})
	check(bool(r.get("ok", false)) and not String(r.get("reason", "")).contains("cadence"), "act_start rhythm with no cadence: ok (%s)" % String(r.get("reason", "")))
	var shared: bool = a.together.session != null and String(a.together.session.current(a.together.room_now()).get("kind", "")) == "rhythm"
	check(shared or a.together.solo_kind() == "rhythm", "it runs: the shared offer (%s) or on this phone (%s)" % [str(shared), a.together.solo_kind()])
	if not shared:
		check(_proof("rhythm_start members=1 via=solo period_ms=1000").size() == 1, "on this phone, 1 s a beat %s" % str(_proof("rhythm_")))
	# the rule's fire on the screen's road, the Hexy near
	var m = ScreenModel.new()
	m.ring = b
	m.update(b.tick(clock.ticks_ms()), clock.ticks_ms())
	check(Trigger.peer_near(m), "the screen sees the Hexy near")
	ProofScript.tail.clear()
	check(Trigger.run(m, "rhythm", clock.ticks_ms(), "", "yes"), "a rule's rhythm fires with no cadence %s" % str(ProofScript.tail.slice(maxi(0, ProofScript.tail.size() - 4))))
	check(not m.logged.any(func(l): return String(l).contains("no step cadence")) and not m._said.any(func(d): return String((d as Dictionary).get("text", "")).contains("no step cadence")),
		"never 'no step cadence on this phone'")
	m.ring = null
	# alone: solo, 1 s a beat
	var c = new_ring(2, true)
	ProofScript.tail.clear()
	var s: Dictionary = c.act("act_start", {"kind": "rhythm", "args": {"solo": true}})
	check(bool(s.get("ok", false)) and _proof("rhythm_start members=1 via=solo period_ms=1000").size() == 1, "alone, no cadence: solo at 1 s a beat (%s)" % String(s.get("reason", "")))
