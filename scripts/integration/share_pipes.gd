extends Node
## (gd6, owner-approved Share redesign) 06 SHARE's pipe controller: created at startup (no mesh
## needed). Strictly one act at a time (model/share.gd active); leaving Share stops it.
## Once a second while Share is in front (and once after leaving):
##   hexy proof: share_pipes active=<act|none>
##   hexy proof: share_peers ids=<ids|none> angles=<deg|none>   (only when it changes)
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const Share = preload("res://scripts/integration/model/share.gd")

var model_of: Callable = Callable()
var clock_ms: Callable = Callable()
var _ms: int = -1
var _was_up: bool = false
var _peers_said: String = ""


func _process(_delta: float) -> void:
	var m: Object = model_of.call() if model_of.is_valid() else null
	if m == null:
		return
	tick(m, int(clock_ms.call()) if clock_ms.is_valid() else Time.get_ticks_msec())


## One frame: off Share stop the act; the proof once a second.
func tick(m: Object, now: int) -> void:
	var up: bool = int(m.get("state")) == 6
	if not up and _was_up:
		Share.stop_all(m, now)
		m.set_meta("share_open", "")
	if _ms < 0 or now - _ms >= 1000:
		if up or _was_up:
			_ms = now
			var a: String = Share.active(m)
			ProofScript.raw("share_pipes active=%s" % (a if a != "" else "none"))
			var pa: Dictionary = Share.peer_angles(m)
			var ids: PackedStringArray = []
			var angs: PackedStringArray = []
			for id: String in pa:
				ids.append(id.left(8))
				angs.append("%d" % int(float(pa[id]["angle"])))
			var said: String = "ids=%s angles=%s" % [",".join(ids) if not ids.is_empty() else "none", ",".join(angs) if not angs.is_empty() else "none"]
			if said != _peers_said:
				_peers_said = said
				ProofScript.raw("share_peers " + said)
		_was_up = up
