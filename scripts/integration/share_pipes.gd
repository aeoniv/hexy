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
	tick(m, int(clock_ms.call()) if clock_ms.is_valid() else Clock.now_ms())


## (b176) While Share looks, the near Hexy's newest picture goes onto Share's face.
var screen_of: Callable = Callable()
var shell_of: Callable = Callable()
var _peek_seq: String = ""


func _peek_show(_m: Object, up: bool, now: int) -> void:
	var sh: Object = shell_of.call() if shell_of.is_valid() else null
	var pk: Variant = sh.get("peek") if sh != null else null
	if not up or not (pk is Object) or not bool((pk as Object).get("watching")):
		return
	var f: Dictionary = (pk as Object).call("newest", now)
	if f.is_empty():
		return
	var key: String = "%s:%d" % [String(f.src), int(f.seq)]
	if key == _peek_seq:
		return
	var sc: Object = screen_of.call() if screen_of.is_valid() else null
	var cube: Variant = sc.get("cube") if sc != null else null
	var fc: Variant = cube.get("face") if cube is Object else null
	if fc is Object and (fc as Object).has_method("peek_frame") and bool(fc.call("peek_frame", f.jpg)):
		_peek_seq = key
		if (cube as Object).has_method("_redraw_face"):
			cube.call("_redraw_face")


## One frame: off Share stop the act; the proof once a second.
func tick(m: Object, now: int) -> void:
	var up: bool = int(m.get("state")) == 6
	_peek_show(m, up, now)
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
