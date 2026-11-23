extends RefCounted

## HEXY THE MASCOT (owner GO, Muse-style "Jolly"): one clear pose per state over
## the original RD dragon, eased, never snapping. Pure logic + the eased numbers
## the stage lays on the body each frame; no allocation per frame (plain floats).
##
## STATES, first that holds wins (select):
##   thinking   the agent's turn is thinking or speaking (turn_machine)
##   finding    the turn is finding, or Teach's find pipe is active
##   listening  the chat is open, or the turn is listening
##   friend     a Hexy near is in tune (figure at most IN_TUNE lines away)
##   resting    nothing touched for REST_S, or the night (22:00..06:00)
##   idle       otherwise
## BLINK: deterministic, the intervals BLINKS (s) repeating; each blink BLINK_S.

const STATES: Array[String] = ["idle", "listening", "thinking", "finding", "friend", "resting"]
const IN_TUNE: int = 1
const REST_S: float = 60.0
const BLINKS: Array[float] = [3.2, 4.7, 5.6, 3.9, 4.4, 5.1]
const BLINK_S: float = 0.16
const EASE_S: float = 0.4
const DRAG_YAW: float = 0.6
const DRAG_PITCH: float = 0.35

## The eased pose (radians / scale), read by the stage each frame.
var state: String = "idle"
var yaw: float = 0.0
var tilt: float = 0.0
var pitch: float = 0.0
var eyes_up: float = 0.0
var lid_cap: float = 1.0
var eye_scale: float = 1.0
var glow: float = 0.0
var sway: float = 0.0
var bounce: float = 0.0
var gaze: Vector2 = Vector2.ZERO
var _t_yaw: float = 0.0
var _t_tilt: float = 0.0
var _t_pitch: float = 0.0
var _t_eyes_up: float = 0.0
var _t_lid: float = 1.0
var _t_scale: float = 1.0
var _t_glow: float = 0.0
var _t_sway: float = 0.0
var _t_gaze: Vector2 = Vector2.ZERO
var _bounce_v: float = 0.0
var _bearing: float = 0.0
var _drag: Vector2 = Vector2.ZERO
var _dragging: bool = false
var _surprise: float = 0.0


static func select(i: Dictionary) -> String:
	var turn: String = String(i.get("turn", "idle"))
	if turn == "thinking" or turn == "speaking":
		return "thinking"
	if turn == "finding" or bool(i.get("find", false)):
		return "finding"
	if bool(i.get("chat_open", false)) or turn == "listening":
		return "listening"
	if bool(i.get("friend", false)):
		return "friend"
	if float(i.get("idle_s", 0.0)) >= REST_S or bool(i.get("night", false)):
		return "resting"
	return "idle"


## {near, bearing (rad, 0 straight ahead)} of the first in-tune peer of a tick's peers.
static func friend_of(peers: Variant) -> Dictionary:
	if peers is Array:
		for p: Variant in peers:
			if not (p is Dictionary):
				continue
			var d: Variant = (p as Dictionary).get("d")
			if (d is int or d is float) and int(d) <= IN_TUNE:
				var b: Variant = (p as Dictionary).get("bearing")
				# (b194, b187: 530 errors "int(null)" stopped mascot_tick) a wedge the way Connect.wedge_of reads it
				var wv: Variant = (p as Dictionary).get("wedge")
				var w: int = int(wv) if ((wv is int or wv is float) and is_finite(float(wv)) and float(wv) >= 0.0 and float(wv) < 8.0) else -1
				var rad: float = deg_to_rad(float(b)) if (b is int or b is float) else (float(w) * PI / 3.0 if w >= 0 else 0.0)
				return {"near": true, "bearing": wrapf(rad, -PI, PI)}
	return {"near": false, "bearing": 0.0}


## How open the lids are at time t (s): 1 open, 0 shut mid-blink.
static func lid(t: float) -> float:
	var total: float = 0.0
	for b: float in BLINKS:
		total += b
	var tt: float = fposmod(t, total)
	var edge: float = 0.0
	for b: float in BLINKS:
		edge += b
		var left: float = edge - tt
		if left >= 0.0:
			if left < BLINK_S:
				return absf(left - BLINK_S * 0.5) / (BLINK_S * 0.5)
			return 1.0
	return 1.0


## A drag of `px` (box pixels) as the body's (yaw, pitch), clamped.
static func drag_clamp(px: Vector2, box: float) -> Vector2:
	var s: float = maxf(box, 1.0)
	return Vector2(clampf(px.x / s * 1.6, -DRAG_YAW, DRAG_YAW), clampf(px.y / s * 1.0, -DRAG_PITCH, DRAG_PITCH))


## Sets the state's targets. `bearing`: the friend's / the find target's (rad).
func set_state(s: String, bearing: float = 0.0) -> bool:
	var changed: bool = s != state
	state = s
	_bearing = clampf(bearing, -0.7, 0.7)
	_t_yaw = 0.0
	_t_tilt = 0.0
	_t_eyes_up = 0.0
	_t_lid = 1.0
	_t_glow = 0.0
	_t_sway = 0.02
	_t_gaze = Vector2.ZERO
	match s:
		"listening":
			_t_tilt = 0.18
			_t_gaze = Vector2(0.0, 0.1)
		"thinking":
			_t_eyes_up = 1.0
			_t_sway = 0.06
			_t_gaze = Vector2(0.3, 0.8)
		"finding":
			_t_yaw = _bearing
			_t_gaze = Vector2(signf(_bearing) * 0.8, 0.0)
		"friend":
			_t_yaw = _bearing
			_t_glow = 1.0
			_t_gaze = Vector2(signf(_bearing) * 0.6, 0.0)
		"resting":
			_t_lid = 0.45
			_t_sway = 0.01
	if changed and s == "idle":
		_surprise = 0.0
	return changed


## A tap: look at you and bounce (widened eyes for a moment).
func tap() -> void:
	_bounce_v = 1.6
	_surprise = 1.0
	_t_gaze = Vector2.ZERO


## A drag step (box pixels since the drag began) and its release.
func drag(px: Vector2, box: float) -> void:
	_drag = drag_clamp(px, box)
	_dragging = true


func release() -> void:
	_dragging = false
	_drag = Vector2.ZERO


func dragging() -> bool:
	return _dragging


## One frame: everything eases toward its target (EASE_S to settle).
func step(dt_in: float) -> void:
	var dt: float = clampf(dt_in, 0.0, 0.05)
	var a: float = 1.0 - exp(-maxf(dt, 0.0) * 3.0 / EASE_S)
	var ty: float = _drag.x if _dragging else _t_yaw
	var tp: float = _drag.y if _dragging else 0.0
	yaw += (ty - yaw) * a
	pitch += (tp - pitch) * a
	tilt += (_t_tilt - tilt) * a
	eyes_up += (_t_eyes_up - eyes_up) * a
	lid_cap += (_t_lid - lid_cap) * a
	_surprise = maxf(_surprise - dt * 1.5, 0.0)
	eye_scale += ((1.0 + 0.35 * _surprise) - eye_scale) * a
	glow += (_t_glow - glow) * a
	sway += (_t_sway - sway) * a
	var tg: Vector2 = Vector2(clampf(_drag.x / DRAG_YAW, -1.0, 1.0), clampf(-_drag.y / DRAG_PITCH, -1.0, 1.0)) if _dragging else _t_gaze
	gaze += (tg - gaze) * a
	# the landing bounce: a damped spring
	_bounce_v += (-40.0 * bounce - 7.0 * _bounce_v) * dt
	bounce += _bounce_v * dt


func proof(t: float) -> String:
	return "mascot state=%s gaze=%.2f,%.2f blink=%.2f" % [state, gaze.x, gaze.y, lid(t)]
