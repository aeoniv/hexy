extends "res://tests/integration/test_wiring_mesh.gd"
const BrainScript = preload("res://scripts/logic/brain/brain.gd")

class NoRadarCharacter extends CharacterScript:
	func get_fly_state() -> Dictionary:
		return {}

func run_case() -> void:
	var a = new_ring(0)
	var b = new_ring(1)
	beat(3)
	for r: Object in [a, b]:
		check(r.last_tick.seats == r.senses.seats(), "linked tick carries both real elections")
		for side: String in ["human", "hexy"]:
			var vote: Dictionary = r.last_tick.seats[side]
			check(vote.margin >= 0.0 and vote.margin <= 1.0 and (not vote.present or (vote.seat >= 0 and vote.seat <= 7)), "seat and margin bounds for " + side)
		check(r.last_tick.radar == BrainScript.radar_of(r.brain.character.get_fly_state().get("cx_activity")), "linked tick carries the brain's eight measured sectors")
		check(r.last_tick.radar.size() == 8, "radar has eight sectors")
	# Empty telemetry is a genuine absent election; prevent the next sample replacing it.
	a.senses.reset()
	a.senses.tick(clock.ticks_ms(), {})
	var out: Dictionary = a.tick(clock.ticks_ms())
	check(not out.seats.human.present and out.seats.human.seat == null and not out.seats.hexy.present and out.seats.hexy.seat == null, "all-zero elections elect nothing in the linked tick")
	a.brain.character = NoRadarCharacter.new()
	check(a.tick(clock.ticks_ms()).radar == null, "absent brain sector reading stays absent in a linked tick")
	var d = new_ring(2)
	deny(d)
	d.senses.tick(clock.ticks_ms(), {})
	check(not d.tick(clock.ticks_ms()).seats.human.present, "missing human senses never create a seat")
