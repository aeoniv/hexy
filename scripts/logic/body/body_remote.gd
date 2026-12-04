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
##   fist       -> vibrate                one_up    -> torch (on / off)
##   thumbs_up  -> song (play / stop)     crossed   -> rest (stop all)
##
## (gd6, owner) MORE SHAPES and THE USER'S MAP: hand peace / point_up / ok / call_me /
## thumbs_down; arms t_pose / hands_on_head / arm_left / arm_right (the person's own left,
## mirror-free); motion wave (a raised wrist swinging side to side past its elbow, >= WAVE_SWINGS
## swings inside WAVE_MS). What each one does, on or off, here or on a friend's phone, is the
## user's map (remote_map.gd, set on Learn's Body slot); STARTER is its default.
##
## Pure: no node, no clock of its own; a test feeds frames and times.

const RemoteMap = preload("res://scripts/logic/body/remote_map.gd")
## (b205a3) 1.5 s: the phone's pose runs at 5-9 fps, so a wave is a few frames a swing.
const WAVE_MS: int = 1500
const WAVE_SWINGS: int = 2
## A swing counts once the wrist is this far (shoulder widths) past its elbow.
const WAVE_AMP: float = 0.1

const HOLD_MS: int = 600
const COOLDOWN_MS: int = 1500
## A hand older than this is not held any more.
const HAND_FRESH_MS: int = 500
const VIS_FLOOR: float = 0.5
## (b205a3) A frame or two with no shape inside a hold (5-9 fps, one missed reading) keeps the hold.
const GAP_MS: int = 250

const NEAR: String = "near"
const FAR: String = "far"

## gesture -> [action, range]
const STARTER: Dictionary = {
	"open_palm": ["sound", NEAR],
	"fist": ["vibrate", NEAR],
	"thumbs_up": ["song", NEAR],
	"both_up": ["photo", FAR],
	"one_up": ["torch", FAR],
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
var _wave_track: Array = []  # [ms, side] of each swing turn
var _wave_ms: int = -1
## null = the user's saved map (RemoteMap.current()); a test may set its own.
var map: Variant = null
var _hand_shape: Dictionary = {}
var _hand_ms: int = -1
var _last_name: String = ""
var _last_ms: int = -1
## The time between readings (ms, smoothed; 0 unknown): the gap bridged is 1.6 of it, so a 30 fps
## feed lets go at once and a 6 fps one keeps a hold through one missed reading.
var _feed_dt: float = 0.0
var _feed_ms: int = -1
var _cand: String = ""
var _cand_ms: int = -1
var _fired_name: String = ""
var _last_fire_ms: int = -1000000
var fires: int = 0
## (b205 A3) the shape held long enough to be found (held()), once per hold.
var _held_cand: String = ""
var _held_ms: int = -1
var _held_said: String = ""


# ── the shapes ─────────────────────────────────────────────────────────────────

static func _p(n: PackedFloat32Array, i: int) -> Vector2:
	return Vector2(n[i * 4], n[i * 4 + 1])


static func _v(n: PackedFloat32Array, i: int) -> float:
	return n[i * 4 + 3]


## {name, conf} of the arms, or {} for no shape.
static func classify_pose(n: PackedFloat32Array) -> Dictionary:
	if n.size() != 33 * 4:
		return {}
	var sh_conf: float = minf(_v(n, L_SH), _v(n, R_SH))
	if sh_conf < VIS_FLOOR:
		return {}
	var ls: Vector2 = _p(n, L_SH)
	var rs: Vector2 = _p(n, R_SH)
	var sw: float = ls.distance_to(rs)
	if sw < 0.04:
		return {}
	# (b205a3) arms raised close to the phone leave the frame at the wrists: an elbow well above
	# its shoulder is an arm up too.
	var lup_el: bool = _v(n, L_EL) >= VIS_FLOOR and _p(n, L_EL).y < ls.y - 0.35 * sw
	var rup_el: bool = _v(n, R_EL) >= VIS_FLOOR and _p(n, R_EL).y < rs.y - 0.35 * sw
	var lw_seen: bool = _v(n, L_WR) >= VIS_FLOOR
	var rw_seen: bool = _v(n, R_WR) >= VIS_FLOOR
	if (not lw_seen or not rw_seen or _v(n, NOSE) < VIS_FLOOR) and (lup_el or rup_el):
		var low_l: bool = lw_seen and _p(n, L_WR).y > (ls.y + rs.y) / 2.0 + 0.3 * sw
		var low_r: bool = rw_seen and _p(n, R_WR).y > (ls.y + rs.y) / 2.0 + 0.3 * sw
		if lup_el and rup_el:
			return {"name": "both_up", "conf": sh_conf}
		if (lup_el and low_r) or (rup_el and low_l):
			return {"name": "one_up", "conf": sh_conf}
		return {}
	var conf: float = minf(sh_conf, minf(_v(n, L_WR), _v(n, R_WR)))
	if conf < VIS_FLOOR or _v(n, NOSE) < VIS_FLOOR:
		return {}
	var nose_y: float = _p(n, NOSE).y
	var sh_y: float = (ls.y + rs.y) / 2.0
	var lw: Vector2 = _p(n, L_WR)
	var rw: Vector2 = _p(n, R_WR)
	var l_up: bool = lw.y < nose_y - 0.1 * sw
	var r_up: bool = rw.y < nose_y - 0.1 * sw
	var l_low: bool = lw.y > sh_y + 0.3 * sw
	var r_low: bool = rw.y > sh_y + 0.3 * sw
	var nose: Vector2 = _p(n, NOSE)
	var le: Vector2 = _p(n, L_EL)
	var re: Vector2 = _p(n, R_EL)
	var el_seen: bool = minf(_v(n, L_EL), _v(n, R_EL)) >= VIS_FLOOR
	# hands on head: both wrists by the head (close to the nose, not far above it), elbows out wide
	if el_seen and lw.y < sh_y - 0.3 * sw and rw.y < sh_y - 0.3 * sw and lw.y > nose_y - 0.8 * sw and rw.y > nose_y - 0.8 * sw 			and absf(lw.x - nose.x) < 0.9 * sw and absf(rw.x - nose.x) < 0.9 * sw 			and absf(le.x - nose.x) > absf(lw.x - nose.x) + 0.1 * sw and absf(re.x - nose.x) > absf(rw.x - nose.x) + 0.1 * sw:
		return {"name": "hands_on_head", "conf": conf}
	if l_up and r_up:
		return {"name": "both_up", "conf": conf}
	# an arm held out sideways at shoulder height (outward = away from the body's midline)
	var mid0: float = (ls.x + rs.x) / 2.0
	var l_out: bool = absf(lw.y - ls.y) < 0.35 * sw and (lw.x - ls.x) * signf(ls.x - mid0) > 0.8 * sw
	var r_out: bool = absf(rw.y - rs.y) < 0.35 * sw and (rw.x - rs.x) * signf(rs.x - mid0) > 0.8 * sw
	if l_out and r_out:
		return {"name": "t_pose", "conf": conf}
	if l_out and r_low:
		return {"name": "arm_left", "conf": conf}
	if r_out and l_low:
		return {"name": "arm_right", "conf": conf}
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


## (b205a3) The landmark with its depth: a fist seen knuckles-on folds in z, not in the picture.
static func _h3(h: PackedFloat32Array, i: int) -> Vector3:
	return Vector3(h[i * 3], h[i * 3 + 1], h[i * 3 + 2])


## {name, conf} of one hand, or {} for no shape.
static func classify_hand(h: PackedFloat32Array) -> Dictionary:
	if h.size() != 21 * 3:
		return {}
	var w: Vector2 = _h(h, WRIST)
	var w3: Vector3 = _h3(h, WRIST)
	var palm: float = w3.distance_to(_h3(h, 9))
	if palm < 0.01:
		return {}
	var ext: int = 0
	var fold: int = 0
	var margin: float = 0.0
	var st: Array = []  # per finger: 1 out, -1 folded, 0 between
	for f: Array in FINGERS:
		var tip: float = w3.distance_to(_h3(h, int(f[2])))
		var pip: float = w3.distance_to(_h3(h, int(f[1])))
		var r: float = (tip - pip) / palm
		if r > 0.25:
			ext += 1
			st.append(1)
		elif r < 0.05:
			fold += 1
			st.append(-1)
		else:
			st.append(0)
		margin += minf(absf(r), 0.5) / 0.5
	var conf: float = clampf(margin / 4.0, 0.0, 1.0)
	var t_tip: Vector2 = _h(h, THUMB[3])
	var t_mcp: Vector2 = _h(h, THUMB[1])
	var thumb_out: bool = _h3(h, THUMB[3]).distance_to(_h3(h, 5)) > 0.6 * palm
	var thumb_up: bool = thumb_out and t_tip.y < t_mcp.y - 0.5 * palm and t_tip.y < _h(h, 5).y - 0.3 * palm
	var thumb_down: bool = thumb_out and t_tip.y > t_mcp.y + 0.5 * palm and t_tip.y > _h(h, 5).y + 0.3 * palm
	# ok / pinch: the thumb tip on the index tip, the other three out
	if t_tip.distance_to(_h(h, 8)) < 0.35 * palm and st[1] == 1 and st[2] == 1 and st[3] == 1:
		return {"name": "ok", "conf": conf}
	if ext == 4:
		return {"name": "open_palm", "conf": conf}
	# (b205a3) a folded hand is three folds and none out: one finger half-read is still a fist
	if ext == 0 and fold >= 3:
		if thumb_up:
			return {"name": "thumbs_up", "conf": conf}
		if thumb_down:
			return {"name": "thumbs_down", "conf": conf}
		return {"name": "fist", "conf": conf}
	if st[0] == 1 and st[1] == 1 and st[2] != 1 and st[3] != 1 and not thumb_out:
		return {"name": "peace", "conf": conf}
	if st[0] == 1 and st[1] != 1 and st[2] != 1 and st[3] != 1 and fold >= 2 and _h(h, 8).y < w.y - 0.5 * palm:
		return {"name": "point_up", "conf": conf}
	if st[0] != 1 and st[1] != 1 and st[2] != 1 and st[3] == 1 and thumb_out:
		return {"name": "call_me", "conf": conf}
	return {}


# ── the hold ───────────────────────────────────────────────────────────────────

func _reading(now_ms: int) -> void:
	if now_ms < 0:
		return
	if _feed_ms >= 0 and now_ms > _feed_ms:
		var dt: float = float(now_ms - _feed_ms)
		_feed_dt = dt if _feed_dt <= 0.0 else lerpf(_feed_dt, dt, 0.3)
	if now_ms != _feed_ms:
		_feed_ms = now_ms


func feed_pose(norm: PackedFloat32Array, now_ms: int = -1) -> void:
	_reading(now_ms)
	_pose_shape = classify_pose(norm)
	if now_ms >= 0:
		var side: int = wave_side(norm)
		if side != 0 and (_wave_track.is_empty() or int(_wave_track[-1][1]) != side):
			_wave_track.append([now_ms, side])
		while not _wave_track.is_empty() and now_ms - int(_wave_track[0][0]) > WAVE_MS:
			_wave_track.pop_front()
		# swings = side changes inside the window
		if _wave_track.size() - 1 >= WAVE_SWINGS:
			_wave_ms = now_ms


## The side (-1 / +1) a raised wrist sits of its elbow, past WAVE_AMP; 0 when no wrist is raised
## (above its elbow and its shoulder) or it is near the middle.
static func wave_side(n: PackedFloat32Array) -> int:
	if n.size() != 33 * 4:
		return 0
	var sw: float = _p(n, L_SH).distance_to(_p(n, R_SH))
	if sw < 0.04:
		return 0
	for pair: Array in [[L_WR, L_EL, L_SH], [R_WR, R_EL, R_SH]]:
		var wr: Vector2 = _p(n, int(pair[0]))
		var el: Vector2 = _p(n, int(pair[1]))
		if _v(n, int(pair[0])) < VIS_FLOOR or _v(n, int(pair[1])) < VIS_FLOOR:
			continue
		if wr.y < el.y and wr.y < _p(n, int(pair[2])).y:
			var dx: float = (wr.x - el.x) / sw
			if absf(dx) >= WAVE_AMP:
				return 1 if dx > 0.0 else -1
	return 0


## True while a wave was seen inside the last WAVE_MS.
func waving(now_ms: int) -> bool:
	return _wave_ms >= 0 and now_ms - _wave_ms <= WAVE_MS / 2


func feed_hand(lms: PackedFloat32Array, now_ms: int) -> void:
	_reading(now_ms)
	_hand_shape = classify_hand(lms)
	_hand_ms = now_ms


## The shape held now ({} none), bridging a GAP_MS blink of no shape (5-9 fps on the phone).
func current(now_ms: int) -> Dictionary:
	var s: Dictionary = _current(now_ms)
	if not s.is_empty():
		_last_name = String(s.get("name", ""))
		_last_ms = now_ms
		return s
	if _last_name != "" and now_ms - _last_ms <= mini(GAP_MS, int(1.6 * _feed_dt)):
		return {"name": _last_name, "conf": 0.5}
	return {}


## The arms win over a hand (a far body is the deliberate one).
func _current(now_ms: int) -> Dictionary:
	if waving(now_ms):
		return {"name": "wave", "conf": 1.0}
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
	var m: Dictionary = map if map is Dictionary else RemoteMap.current()
	var e: Dictionary = m.get(name, {}) if m.get(name) is Dictionary else {}
	if e.is_empty() or not bool(e.get("on", false)):
		return {}
	_fired_name = name
	_last_fire_ms = now_ms
	fires += 1
	return {"name": name, "conf": float(s.get("conf", 0.0)), "range": RemoteMap.range_of(name), "action": String(e.action),
		"target": String(e.get("target", RemoteMap.ME))}


## (b205 A3, found by doing) The shape held HOLD_MS now, whatever the user's map says, once per
## hold ("" none): Live lands it on the ring the first time (commands.gd discover).
func held(now_ms: int) -> String:
	var name: String = String(current(now_ms).get("name", ""))
	if name != _held_cand:
		_held_cand = name
		_held_ms = now_ms
		_held_said = ""
	if name == "" or name == _held_said or now_ms - _held_ms < HOLD_MS:
		return ""
	_held_said = name
	return name
