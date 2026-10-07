extends Node3D
## THE HOLDER (orig D:/GitHub/hexy/scripts/creature/creature.gd 29-40, 102-147):
## one slow swell of the whole body over the parts' own motion, set by the
## stillness dwell (0..1: a still body breathes slower and deeper); a flare
## when a line turns; a held breath on hesitation. Breathing is opt-in
## evidence: no dwell, no swell.
const Character = preload("res://scripts/creature/hexy_character_3d.gd")
const BREATH_SLOW_HZ: float = 0.18
const BREATH_FAST_HZ: float = 0.55
const BREATH_AMP: float = 0.022
const PULSE_GAIN: float = 0.09
const PULSE_FALL: float = 3.2
const HESITATE_FALL: float = 0.7
const HESITATE_PAUSE: float = 0.15
var body: Node3D = Character.new()
var breath: Variant = null
var breath_phase: float = 0.0
var flare: float = 0.0
var hesitation: float = 0.0
const SETTLE_S: float = 4.0
var liveliness: float = 0.0
## (bg1) THE BREATH AT REST. Liveliness settles the parts after a drive
## change, and it used to scale the swell too, so a constant drive (a phone on
## a table) stopped the breath 4 s after the last change: the A22 showed a
## still body for 30 s. The holder's swell is one scale per frame (no
## physics step), so it keeps breathing at rest, slow and deep by the dwell:
## REST_SWELL x dwell, about 1.1 mm (0.06 measured 0.73 mm) at the head's top on the A22 at dwell 0.94;
## (vs1) 0.09 -> 0.15: the whole body is framed now, the head about 0.58 as large on screen
## (tests/creature/test_rest_breath.gd measures it through the stage's camera).
const REST_SWELL: float = 0.15


func _init() -> void:
	body.name = "Body"
	add_child(body)


## Orig 112-115: one flare for a line that just turned; the brain is thrown
## up and every joint rings.
func pulse() -> void:
	flare = 1.0
	body.brain.apply_touch_impulse(Vector3.UP, 0.7)
	var n: int = 0
	for part: String in body.joints:
		if part != "head":
			body.joints[part].apply_impulse(0.6, n)
		n += 1


## Orig 150-153: a held breath, the brain leaning back.
func hesitate(strength: float = 1.0) -> void:
	hesitation = maxf(hesitation, clampf(strength, 0.0, 1.0))
	body.hesitate(hesitation)
	body.brain.apply_touch_impulse(Vector3.BACK, 0.4 * hesitation)


## The drive changed: lively again (falls to 0 over SETTLE_S, as the parts).
func wake() -> void:
	liveliness = 1.0


func _process(delta: float) -> void:
	if breath == null and flare <= 0.0 and hesitation <= 0.0:
		if scale != Vector3.ONE:
			scale = Vector3.ONE
		return
	var dt: float = clampf(delta, 0.0, 0.05)
	hesitation = maxf(0.0, hesitation - dt * HESITATE_FALL)
	flare = maxf(0.0, flare - dt * PULSE_FALL)
	liveliness = maxf(0.0, liveliness - dt / SETTLE_S)
	if breath == null:
		breath_phase = 0.0
		scale = Vector3.ONE * (1.0 + flare * PULSE_GAIN)
		return
	var dwell: float = clampf(float(breath), 0.0, 1.0)
	var clock: float = delta * (1.0 - clampf(hesitation, 0.0, 1.0) * (1.0 - HESITATE_PAUSE))
	breath_phase = fmod(breath_phase + clock * TAU * lerpf(BREATH_FAST_HZ, BREATH_SLOW_HZ, dwell), TAU)
	scale = Vector3.ONE * (1.0 + sin(breath_phase) * swell(dwell) + flare * PULSE_GAIN)


## The swell's amplitude now: the lively breath, never less than the rest breath.
func swell(dwell: float) -> float:
	return maxf(BREATH_AMP * (0.4 + dwell) * liveliness, REST_SWELL * dwell)
