extends Node
## (gd6, owner-approved Learn redesign) 04 LEARN's pipe controller: created at startup (no mesh
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
## needed). Strictly one slot's sensors at a time (model/learn_slots.gd); off Learn none.
## Once a second while Learn is in front (and once after leaving):
##   hexy proof: learn_pipes active=<slot|none> sensors=<sensors|none>
const LearnSlots = preload("res://scripts/integration/model/learn_slots.gd")

var model_of: Callable = Callable()
var clock_ms: Callable = Callable()
var _ms: int = -1
var _was_up: bool = false


func _process(_delta: float) -> void:
	var m: Object = model_of.call() if model_of.is_valid() else null
	if m == null:
		return
	var now: int = int(clock_ms.call()) if clock_ms.is_valid() else Time.get_ticks_msec()
	tick(m, now)


## One frame: off Learn stop the pipe; the proof once a second.
func tick(m: Object, now: int) -> void:
	LearnSlots.step(m, now)
	var up: bool = int(m.get("state")) == 4
	if _ms < 0 or now - _ms >= 1000:
		if up or _was_up:
			_ms = now
			ProofScript.raw("learn_pipes active=%s sensors=%s" % [LearnSlots.active(m) if LearnSlots.active(m) != "" else "none", LearnSlots.sensors(m)])
		_was_up = up
