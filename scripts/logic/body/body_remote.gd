extends RefCounted
## (gd6, owner: "the whole body is Hexy's remote control") THE STARTER SET.
##
## Six gestures, one per strut, read from the landmarks the port already receives
## (pose_sense pose_changed: 33 x (x, y, z, vis) in NORMALIZED image space, y down;
## hand_changed: 21 x (x, y, z)). No gesture_seen signal is used: the shapes are read
## here. A shape fires once after it is held HOLD_MS, never inside COOLDOWN_MS of the
## last fire, and not again until it is let go.
##
##   near (phone in hand: the hand)       far (~1.5 m, phone propped: the arms)
##   open_palm  -> sound (chirp)          both_up   -> photo (shot)
##   fist       -> vibrate                one_up    -> song (play / stop)
##   thumbs_up  -> song (play / stop)     crossed   -> rest (stop all)
##
## Pure: no node, no clock of its own; a test feeds frames and times.

const HOLD_MS: int = 600
const COOLDOWN_MS: int = 1500
## A hand older than this is not held any more.
const HAND_FRESH_MS: int = 500
const VIS_FLOOR: float = 0.5

const NEAR: String = "near"
const FAR: String = "far"

## gesture -> [action, range]
const STARTER: Dictionary = {
	"open_palm": ["sound", NEAR],
	"fist": ["vibrate", NEAR],
	"thumbs_up": ["song", NEAR],
	"both_up": ["photo", FAR],
	"one_up": ["song", FAR],
	"crossed": ["rest", FAR],
}

# pose indices (MediaPipe)
const NOSE: int = 0
const L_SH: int = 11
const R_SH: int = 12
const L_EL: int = 13
const R_EL: int = 14
const L_WR: int = 15
const R_WR: int = 16
# hand indices
const WRIST: int = 0
const THUMB: Array[int] = [1, 2, 3, 4]
const FINGERS: Array = [[5, 6, 8], [9, 10, 12], [13, 14, 16], [17, 18, 20]]  # mcp, pip, tip

var _pose_shape: Dictionary = {}
var _hand_shape: Dictionary = {}
var _hand_ms: int = -1
var _cand: String = ""
var _cand_ms: int = -1
var _fired_name: String = ""
var _last_fire_ms: int = -1000000
var fires: int = 0


# ── the shapes ─────────────────────────────────────────────────────────────────

static func _p(n: PackedFloat32Array, i: int) -> Vector2:
	return Vector2(n[i * 4], n[i * 4 + 1])


static func _v(n: PackedFloat32Array, i: int) -> float:
	return n[i * 4 + 3]


## {name, conf} of the arms, or {} for no shape.
static func classify_pose(n: PackedFloat32Array) -> Dictionary:
	if n.size() != 33 * 4:
		return {}
	var conf: float = minf(minf(_v(n, L_SH), _v(n, R_SH)), minf(_v(n, L_WR), _v(n, R_WR)))
	if conf < VIS_FLOOR or _v(n, NOSE) < VIS_FLOOR:
		return {}
	var ls: Vector2 = _p(n, L_SH)
	var rs: Vector2 = _p(n, R_SH)
	var sw: float = ls.distance_to(rs)
	if sw < 0.04:
		return {}
	var nose_y: float = _p(n, NOSE).y
	var sh_y: float = (ls.y + rs.y) / 2.0
	var lw: Vector2 = _p(n, L_WR)
	var rw: Vector2 = _p(n, R_WR)
	var l_up: bool = lw.y < nose_y - 0.1 * sw
	var r_up: bool = rw.y < nose_y - 0.1 * sw
	var l_low: bool = lw.y > sh_y + 0.3 * sw
	var r_low: bool = rw.y > sh_y + 0.3 * sw
	if l_up and r_up:
		return {"name": "both_up", "conf": conf}
	if (l_up and r_low) or (r_up and l_low):
		return {"name": "one_up", "conf": conf}
	# crossed: each wrist past the body's midline toward the other shoulder, at chest height
	var mid_x: float = (ls.x + rs.x) / 2.0
	var l_side: float = signf(ls.x - mid_x)
	var chest: bool = lw.y > sh_y - 0.2 * sw and lw.y < sh_y + 1.6 * sw and rw.y > sh_y - 0.2 * sw and rw.y < sh_y + 1.6 * sw
	if chest and signf(lw.x - mid_x) == -l_side and signf(rw.x - mid_x) == l_side \
			and absf(lw.x - mid_x) > 0.15 * sw and absf(rw.x - mid_x) > 0.15 * sw \
			and minf(_v(n, L_EL), _v(n, R_EL)) >= VIS_FLOOR:
		return {"name": "crossed", "conf": conf}
	return {}


static func _h(h: PackedFloat32Array, i: int) -> Vector2:
	return Vector2(h[i * 3], h[i * 3 + 1])


## {name, conf} of one hand, or {} for no shape.
static func classify_hand(h: PackedFloat32Array) -> Dictionary:
	if h.size() != 21 * 3:
		return {}
	var w: Vector2 = _h(h, WRIST)
	var palm: float = w.distance_to(_h(h, 9))
	if palm < 0.01:
		return {}
	var ext: int = 0
	var fold: int = 0
	var margin: float = 0.0
	for f: Array in FINGERS:
		var tip: float = w.distance_to(_h(h, int(f[2])))
		var pip: float = w.distance_to(_h(h, int(f[1])))
		var r: float = (tip - pip) / palm
		if r > 0.25:
			ext += 1
		elif r < 0.0:
			fold += 1
		margin += minf(absf(r), 0.5) / 0.5
	var conf: float = clampf(margin / 4.0, 0.0, 1.0)
	var t_tip: Vector2 = _h(h, THUMB[3])
	var t_mcp: Vector2 = _h(h, THUMB[1])
	var thumb_out: bool = t_tip.distance_to(_h(h, 5)) > 0.6 * palm
	var thumb_up: bool = thumb_out and t_tip.y < t_mcp.y - 0.5 * palm and t_tip.y < _h(h, 5).y - 0.3 * palm
	if ext == 4:
		return {"name": "open_palm", "conf": conf}
	if fold == 4:
		if thumb_up:
			return {"name": "thumbs_up", "conf": conf}
		if not thumb_out:
			return {"name": "fist", "conf": conf}
	return {}


# ── the hold ───────────────────────────────────────────────────────────────────

func feed_pose(norm: PackedFloat32Array) -> void:
	_pose_shape = classify_pose(norm)


func feed_hand(lms: PackedFloat32Array, now_ms: int) -> void:
	_hand_shape = classify_hand(lms)
	_hand_ms = now_ms


## The shape held now ({} none): the arms win over a hand (a far body is the deliberate one).
func current(now_ms: int) -> Dictionary:
	if not _pose_shape.is_empty():
		return _pose_shape
	if _hand_ms >= 0 and now_ms - _hand_ms <= HAND_FRESH_MS:
		return _hand_shape
	return {}


## The fire due now: {} or {name, conf, range, action}. Call on every frame.
func tick(now_ms: int) -> Dictionary:
	var s: Dictionary = current(now_ms)
	var name: String = String(s.get("name", ""))
	if name != _cand:
		_cand = name
		_cand_ms = now_ms
		if name != _fired_name:
			_fired_name = ""
	if name == "" or name == _fired_name:
		return {}
	if now_ms - _cand_ms < HOLD_MS or now_ms - _last_fire_ms < COOLDOWN_MS:
		return {}
	_fired_name = name
	_last_fire_ms = now_ms
	fires += 1
	var row: Array = STARTER[name]
	return {"name": name, "conf": float(s.get("conf", 0.0)), "range": String(row[1]), "action": String(row[0])}
