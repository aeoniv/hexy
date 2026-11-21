extends SceneTree
## (game step 2) One next step from a hexagram, by the weakest lens; done checked by a sense.
const Q := preload("res://scripts/logic/q6/quest.gd")
var failures: int = 0
var checks: int = 0

func check(ok: bool, label: String) -> void:
	checks += 1
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

func _initialize() -> void:
	# the rhythm's levels choose the lens: 1 body, 2 light, 3 sound, 4 place, 5 people, 6 rest
	var body: Dictionary = Q.pick(0b000111, [0.1, 0.9, 0.5, 0.9, 0.9, 0.9])
	check(body.lens == "body" and body.check == "motion" and String(body.text) == Q.MOVES[0b111], "body weakest: a movement from the lower trigram (%s)" % body.text)
	var rest: Dictionary = Q.pick(0b000010, [0.9, 0.9, 0.5, 0.9, 0.9, 0.05])
	check(rest.lens == "rest" and rest.check == "still" and String(rest.text) == Q.RESTS[0b010], "rest weakest: a breath (%s)" % rest.text)
	var place: Dictionary = Q.pick(0b101000, [0.9, 0.1, 0.5, 0.2, 0.9, 0.9])
	check(place.lens == "place" and place.check == "walk" and int(place.deg) == 180 and int(place.metres) == 100 and int(place.steps) == 134, "place weakest: Li above -> south, 100 m (%s)" % place.text)
	var alone: Dictionary = Q.pick(0, [0.9, 0.9, 0.5, 0.9, 0.0, 0.9])
	check(alone.lens != "person", "no peer near: never a person to meet")
	var met: Dictionary = Q.pick(0, [0.9, 0.9, 0.5, 0.9, 0.0, 0.9], {"id": "abc", "name": "Mira"})
	check(met.lens == "person" and String(met.text).begins_with("Mira is near") and met.check == "near", "peer near and people weakest: meet them")
	# no rhythm yet: the figure's own lines stand in (yin = weak)
	check(Q.pick(0b111110).lens == "body" and Q.pick(0b011111).lens == "rest", "with no rhythm the hexagram's yin line is the weak lens")
	# done, by the sense
	check(not Q.checked(body, {"moving_s": 3.0}) and Q.checked(body, {"moving_s": 9.0}), "a movement counts after %d s of motion" % Q.MOVE_S)
	check(not Q.checked(rest, {"still_s": 10.0}) and Q.checked(rest, {"still_s": 31.0}), "a rest counts after %d s held still" % Q.REST_STILL_S)
	check(not Q.checked(place, {"steps": 60, "on_course_frac": 1.0}) and Q.checked(place, {"steps": 130, "on_course_frac": 0.8}) and not Q.checked(place, {"steps": 130, "on_course_frac": 0.3}), "a place counts by steps on course")
	check(Q.checked(met, {"peer_near": true}) and not Q.checked(met, {"peer_near": false}), "a meeting counts when the peer is near on the radar")
	print("PASS %d/%d" % [checks - failures, checks])
	quit(1 if failures > 0 else 0)
