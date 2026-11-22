extends RefCounted

## THE LÓNG'S WIRES (owner 2026-11-20): eight subtle, eased movements of Hexy at
## home, each driven from data the tick already holds. Static functions are the
## pure maps (tested); an instance eases them frame by frame (plain floats, no
## allocation per frame) and the stage lays the result on lung_body.gd.
##
## INPUTS (read(tick)):
##   dip      rhythm.nudge {dip, end}: a forecast dip, fired once per window end
##   bpm      together {phase running|counting, period_ms}: 60000 / period, else 0
##   bond     dial_figures.dials.human.distance (me vs Hexy, 0..6, -1 absent)
##   hour     dial_figures.dials.hexy.distance  (Hexy vs the hour, 0..6, -1 absent)
##   lean     dial_figures.dials.world.distance (the hour vs me, 0..6, -1 absent)
##   levels   rhythm.levels (six lines 0..1) -> dragon_mood targets (eased TAU_S)
##   goal     goal.deg (the linked friend, from north) minus radar_facing.deg
##
## MAPS (absent dial = neutral):
##   restless(bond)  0..2 -> 0, 3 -> 0.5, 4..6 -> 1      (calm .. restless)
##   energy(hour)    1 - d / 6                           (d 0 lively .. 6 resting)
##   lean(d)         (3 - d) / 3                         (+1 lean in .. -1 lean back)
##
## WEIGHTING (one place, blend()): three equal multiplicative factors on speed,
## the mood the base of every other channel, the dials pushing it:
##   speed  = mood(sqrt(breath clock x gait)) x lerp(0.6,1.4,energy) x lerp(0.8,1.25,restless)
##            then the dip pulls it to DIP_SPEED (0.3); clamped 0.25..2.0
##   glow   = 0.2 + 0.8 x mood.glow; flicker = 0.35 x restless (calm = steady)
##   wander = max(mood.gaze, restless)  (0 = eyes on the user)
##   float  = lerp(-1,1,energy) x 0.03 + (mood.head - 0.5) x 0.03   (of the body height)
##   head   = dragon_mood pose head (rad, line 6)
##   tail   = dragon_mood pose tail (rad, line 5), whiskers open by (mood.tail - 0.5) x 0.5
##   lean   = lean(d) x 0.12 rad, the dip adds a 0.15 rad pull-back

const DragonMood = preload("res://scripts/logic/rhythm/dragon_mood.gd")
const Connect = preload("res://scripts/integration/model/connect.gd")
const MotionSeam = preload("res://scripts/logic/senses/motion_seam.gd")

const EASE_S: float = 0.6
const DIP_S: float = 2.0
const DIP_SPEED: float = 0.3
const STRETCH_S: float = 1.2
const LEAN_RAD: float = 0.12
const PULL_RAD: float = 0.15
const SWAY_RAD: float = 0.08
const CHASE_MAX: float = 1.2
const NUDGE_EVERY_S: float = 7.0
const LOG_S: float = 30.0
const TORUS_OMEGA: float = 0.85
const IMU_TILT_MAX: float = 0.38


# -- the pure maps ----------------------------------------------------------------

static func _dist(df: Variant, dial: String) -> int:
	if not (df is Dictionary) or not ((df as Dictionary).get("dials") is Dictionary):
		return -1
	var d: Variant = (df["dials"] as Dictionary).get(dial)
	if not (d is Dictionary):
		return -1
	var v: Variant = (d as Dictionary).get("distance")
	return clampi(int(v), 0, 6) if (v is int or v is float) else -1


static func restless(d: int) -> float:
	return 0.5 if d < 0 else clampf((float(d) - 2.0) / 2.0, 0.0, 1.0)


static func energy(d: int) -> float:
	return 0.5 if d < 0 else 1.0 - float(d) / 6.0


static func lean(d: int) -> float:
	return 0.0 if d < 0 else (3.0 - float(d)) / 3.0


## The shared act's beats a minute: a rhythm/song counting or running, its period.
static func act_bpm(together: Variant) -> float:
	if not (together is Dictionary):
		return 0.0
	var t: Dictionary = together
	if not (String(t.get("phase", "")) in ["counting", "running"]):
		return 0.0
	var pm: Variant = t.get("period_ms")
	return 60000.0 / float(pm) if (pm is int or pm is float) and float(pm) > 0.0 else DragonMood.SHARED_BPM


## The friend goal relative to where the phone faces (rad, 0 ahead), null none.
static func chase_bearing(goal: Variant, facing: Variant) -> Variant:
	if not (goal is Dictionary):
		return null
	var deg: Variant = (goal as Dictionary).get("deg")
	if not (deg is int or deg is float):
		return null
	var f: Variant = Connect.facing_of(facing).get("deg")
	var rel: float = float(deg) - (float(f) if (f is int or f is float) else 0.0)
	return wrapf(deg_to_rad(rel), -PI, PI)


## Everything a tick says to the wires.
static func read(tick: Dictionary) -> Dictionary:
	var dip_end: int = -1
	var levels: Variant = null
	var r: Variant = tick.get("rhythm")
	if r is Dictionary:
		levels = (r as Dictionary).get("levels")
		var n: Variant = (r as Dictionary).get("nudge")
		if n is Dictionary and bool((n as Dictionary).get("dip", false)):
			dip_end = int((n as Dictionary).get("end", 0))
	var df: Variant = tick.get("dial_figures")
	return {"dip_end": dip_end, "bpm": act_bpm(tick.get("together")), "bond": _dist(df, "human"),
		"hour": _dist(df, "hexy"), "lean": _dist(df, "world"), "levels": levels,
		"chase": chase_bearing(tick.get("goal"), tick.get("radar_facing"))}


## The targets of a mood (dragon_mood, 6 keys 0..1) and the three dial reads.
static func blend(mood_in: Dictionary, rest: float, en: float, ln: float) -> Dictionary:
	var mood: Dictionary = DragonMood.neutral()
	mood.merge(mood_in, true)
	var p: Dictionary = DragonMood.pose(mood)
	var m_speed: float = sqrt(float(p.clock) * float(p.gait))
	return {
		"speed": clampf(m_speed * lerpf(0.6, 1.4, en) * lerpf(0.8, 1.25, rest), 0.25, 2.0),
		"glow": 0.2 + 0.8 * float(mood.get("glow", 0.5)),
		"flicker": 0.35 * rest,
		"wander": maxf(float(mood.get("gaze", 0.5)), rest),
		"float": lerpf(-1.0, 1.0, en) * 0.03 + (float(mood.get("head", 0.5)) - 0.5) * 0.03,
		"head": float(p.head),
		"tail": float(p.tail),
		"whisker": (float(mood.get("tail", 0.5)) - 0.5) * 0.5,
		"lean": ln * LEAN_RAD,
	}


## 3D Yin-Yang Torus Figure-8 orbit travelling continuously around the Sun (+X) and Moon (-X) poles:
## theta = s + flow sweeps smoothly around the Sun Pole (+r_maj), crosses between the poles at +r_z,
## loops around the Moon Pole (-r_maj), and returns through the back crossing at -r_z (zero overlap).
static func torus_point(s: float, r_maj: float = 0.96, h_pol: float = 0.50, r_z: float = 0.34, beta: float = 0.0, flow: float = 0.0) -> Vector3:
	var th: float = s + flow
	var a0: float = r_maj * sin(th)
	var b0: float = h_pol * sin(2.0 * th)
	var w0: float = r_z * cos(th)
	var cb: float = cos(beta)
	var sb: float = sin(beta)
	return Vector3(a0 * cb - b0 * sb, a0 * sb + b0 * cb, w0)


## Uniform Arc-Length Follow-the-Leader sampler on the 3D Sun-Moon Yin-Yang Figure-8 orbit:
## arc_u in [0, 1) maps linearly to arc length along the closed Figure-8, preventing center-crossing
## stretching and pole bunching (constant segment spacing ratio ~1.0x).
static func torus_point_arc(arc_u: float, r_maj: float = 0.96, h_pol: float = 0.50, r_z: float = 0.34, beta: float = 0.0) -> Vector3:
	const LUT_N: int = 128
	var cum: PackedFloat32Array = PackedFloat32Array()
	cum.resize(LUT_N + 1)
	cum[0] = 0.0
	var prev: Vector3 = torus_point(0.0, r_maj, h_pol, r_z, 0.0, 0.0)
	var total: float = 0.0
	for i in range(1, LUT_N + 1):
		var th: float = (float(i) / float(LUT_N)) * TAU
		var p: Vector3 = torus_point(th, r_maj, h_pol, r_z, 0.0, 0.0)
		total += p.distance_to(prev)
		cum[i] = total
		prev = p
	var target: float = fposmod(arc_u, 1.0) * total
	var lo: int = 0
	var hi: int = LUT_N
	while lo < hi - 1:
		var mid: int = (lo + hi) >> 1
		if cum[mid] < target:
			lo = mid
		else:
			hi = mid
	var span: float = maxf(cum[hi] - cum[lo], 1e-6)
	var frac: float = (target - cum[lo]) / span
	var th_exact: float = ((float(lo) + frac) / float(LUT_N)) * TAU
	return torus_point(th_exact, r_maj, h_pol, r_z, beta, 0.0)


# -- the eased instance -----------------------------------------------------------

var mood: Dictionary = DragonMood.neutral()
var _mood_target: Dictionary = DragonMood.neutral()
var bond: int = -1
var hour: int = -1
var lean_d: int = -1
var bpm: float = 0.0
var chase: Variant = null
var _dip_end: int = -1
var _dip_left: float = 0.0
var _stretch_left: float = 0.0
var _t: float = 0.0
var _nudge_t: float = 0.0
## The eased outputs, read by the stage each frame.
var speed: float = 1.0
var glow: float = 0.6
var flicker: float = 0.0
var wander: float = 0.5
var float_y: float = 0.0
var head: float = 0.0
var tail: float = 0.0
var whisker: float = 0.0
var lean_x: float = 0.0
var sway: float = 0.0
var act: float = 0.0
var chase_yaw: float = 0.0
var stretch: float = 0.0
var dip: float = 0.0
var nudge: float = 0.0
var torus_phase: float = 0.0
var surge: float = 0.0
var imu_pitch: float = 0.0
var imu_roll: float = 0.0
var imu_yaw_rate: float = 0.0
var imu_pitch_rate: float = 0.0
var imu_surge: float = 0.0
var _imu_override: bool = false
var _imu_g_in: Vector3 = Vector3.ZERO
var _imu_w_in: Vector3 = Vector3.ZERO
var _logged: String = ""
var _log_t: float = -1000.0
var _dip_count: int = 0
var _stretch_count: int = 0


func tick(i: Dictionary) -> void:
	var e: int = int(i.get("dip_end", -1))
	if e >= 0 and e != _dip_end:
		_dip_left = DIP_S
		_dip_count += 1
	_dip_end = e if e >= 0 else _dip_end
	bpm = float(i.get("bpm", 0.0))
	bond = int(i.get("bond", -1))
	hour = int(i.get("hour", -1))
	lean_d = int(i.get("lean", -1))
	chase = i.get("chase")
	_mood_target = DragonMood.targets(i.get("levels"))


func phase_up() -> void:
	_stretch_left = STRETCH_S
	_stretch_count += 1


func dipping() -> bool:
	return _dip_left > 0.0


func stretching() -> bool:
	return _stretch_left > 0.0


## Direct 60 Hz IMU injection (for sensor tests or external seams); pass null to resume MotionSeam polling.
func set_imu(grav: Variant, gyro: Variant = null) -> void:
	if grav is Vector3:
		_imu_override = true
		_imu_g_in = grav as Vector3
		_imu_w_in = gyro as Vector3 if gyro is Vector3 else Vector3.ZERO
	else:
		_imu_override = false


## Phase-delayed IMU whip offset (x = roll whip, y = pitch whip) for spine node k (0=head .. 8=tail2).
func imu_whip(k: int) -> Vector2:
	var lag: float = float(k) * 0.42
	var wave: float = sin(torus_phase * 2.0 - lag) * (0.16 + imu_surge * 0.14)
	var gain: float = 0.45 + 0.12 * float(k)
	var wx: float = imu_roll * gain - imu_yaw_rate * float(k) * 0.025 + wave
	var wy: float = imu_pitch * gain - imu_pitch_rate * float(k) * 0.025 + cos(torus_phase * 2.0 - lag) * (0.10 + imu_surge * 0.10)
	return Vector2(wx, wy)


## Vestibulo-Ocular Reflex (VOR) counter-rotation to keep head/eyes stabilized on the user during phone tilt.
func vor_offset() -> Vector2:
	return Vector2(-imu_roll * 0.65, -imu_pitch * 0.65)


func step(dt_in: float) -> void:
	var dt: float = clampf(dt_in, 0.0, 0.05)
	_t += dt
	mood = DragonMood.step(mood, _mood_target, dt)
	var rest: float = restless(bond)
	var b: Dictionary = blend(mood, rest, energy(hour), lean(lean_d))
	var a: float = 1.0 - exp(-dt * 3.0 / EASE_S)
	_dip_left = maxf(_dip_left - dt, 0.0)
	_stretch_left = maxf(_stretch_left - dt, 0.0)
	dip += ((1.0 if _dip_left > 0.0 else 0.0) - dip) * a
	# the stretch: a smooth bump over STRETCH_S (sin of the elapsed half-turn)
	stretch = sin(PI * (1.0 - _stretch_left / STRETCH_S)) if _stretch_left > 0.0 else 0.0
	speed += (lerpf(float(b.speed), DIP_SPEED, dip) - speed) * a
	glow += (float(b.glow) - glow) * a
	flicker += (float(b.flicker) - flicker) * a
	wander += (float(b.wander) - wander) * a
	float_y += (float(b.float) - float_y) * a
	head += (float(b.head) - head) * a
	tail += (float(b.tail) - tail) * a
	whisker += (float(b.whisker) - whisker) * a
	lean_x += (float(b.lean) - PULL_RAD * dip - lean_x) * a
	act += ((1.0 if bpm > 0.0 else 0.0) - act) * a
	sway = sin(TAU * maxf(bpm, 1.0) / 60.0 * _t) * SWAY_RAD * act
	chase_yaw += ((clampf(float(chase), -CHASE_MAX, CHASE_MAX) if chase != null else 0.0) - chase_yaw) * a
	# restless: now and then a small nudge toward the user (a decaying bump)
	_nudge_t += dt
	if rest >= 0.6 and _nudge_t >= NUDGE_EVERY_S:
		_nudge_t = 0.0
		nudge = 1.0
	nudge = maxf(nudge - dt * 1.5, 0.0)
	# 60 Hz IMU sensor coupling into the 3D Yin-Yang Torus inclination and flow velocity
	var g_raw: Variant = _imu_g_in if _imu_override else MotionSeam.gravity()
	if not (g_raw is Vector3) or (g_raw as Vector3).length_squared() < 0.05:
		g_raw = MotionSeam.accelerometer()
	var target_pitch: float = 0.0
	var target_roll: float = 0.0
	if g_raw is Vector3 and (g_raw as Vector3).length_squared() >= 0.05:
		var gn: Vector3 = (g_raw as Vector3).normalized()
		target_roll = clampf(gn.x * 0.45, -IMU_TILT_MAX, IMU_TILT_MAX)
		target_pitch = clampf((gn.z + 0.55) * 0.45, -IMU_TILT_MAX, IMU_TILT_MAX)
	var w_raw: Variant = _imu_w_in if _imu_override else MotionSeam.gyroscope()
	var w_vec: Vector3 = w_raw as Vector3 if w_raw is Vector3 else Vector3.ZERO
	var target_surge: float = clampf(w_vec.length() * 0.18, 0.0, 1.2)
	var imu_a: float = 1.0 - exp(-dt * 10.0)
	imu_pitch += (target_pitch - imu_pitch) * imu_a
	imu_roll += (target_roll - imu_roll) * imu_a
	imu_yaw_rate += (clampf(w_vec.y, -4.0, 4.0) - imu_yaw_rate) * imu_a
	imu_pitch_rate += (clampf(w_vec.x, -4.0, 4.0) - imu_pitch_rate) * imu_a
	imu_surge += (target_surge - imu_surge) * imu_a
	surge = 0.32 * sin(torus_phase * 2.0)
	var eff_speed: float = speed * (1.0 + 0.40 * surge) + imu_surge
	torus_phase = wrapf(torus_phase + dt * (TORUS_OMEGA * eff_speed), 0.0, TAU)


## Glow with its flicker at time t (calm = steady).
func glow_now() -> float:
	return glow * (1.0 + flicker * sin(_t * 9.0) * sin(_t * 2.3 + 1.0))


## The gaze wander offset (x, y) at time t: 0 eyes on the user.
func gaze_now() -> Vector2:
	return Vector2(sin(_t * 0.7) * 0.8, sin(_t * 0.43 + 2.0) * 0.4) * wander


func proof() -> String:
	return "lung_wire dip=%d stretch=%d act_tempo=%.0f bond=%d energy=%.2f lean=%.2f glow=%.2f chase=%s" % [
		_dip_count, _stretch_count, bpm, bond, energy(hour), lean(lean_d), glow,
		"%.2f" % float(chase) if chase != null else "none"]


## The proof line when it changed or every LOG_S, else "".
func proof_due() -> String:
	var p: String = proof()
	if p != _logged or _t - _log_t >= LOG_S:
		_logged = p
		_log_t = _t
		return p
	return ""
