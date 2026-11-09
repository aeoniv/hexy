extends Node
## Where the owner's body is. One seam, two sources.
##
## On Android the IxLoc singleton (FusedLocationProvider, coarse, duty-cycled)
## pushes fixes in; everywhere else HEXY_LAT / HEXY_LON stand in, which is how
## the desktop rig walks a fake person across a park without leaving the desk.
## Callers never learn which one answered — the same as MeshPeer over IxMesh
## and LanMesh.
##
## Having no position is normal, not an error: location off, permission denied,
## indoors with no fix, a desktop with no env. `current()` answers with an
## empty dictionary and every caller is written to carry on without it. States,
## not crashes.
##
## PRIVACY LAW (docs/ROADMAP.md): coordinates are a gift between present peers.
## They cross an active mesh session at ttl=1 and no further — this node never
## writes them to disk, and MeshFabric strips `geo` from anything it relays.

signal changed(fix: Dictionary)
## Which way the body is facing, degrees clockwise from north in [0, 360).
##
## TRUE north when a declination is known, MAGNETIC north when it is not, and
## `heading_is_true()` is the only honest way to tell the two apart — the number
## alone never says. A declination only exists once a fix has landed
## (android.hardware.GeomagneticField needs lat/lon/altitude/time), so a phone
## that has not seen a satellite yet is on the magnetic fallback and every
## caption says so.
##
## On anything without a rotation-vector sensor (every desktop, and a phone with
## no magnetometer) this never fires and `heading()` stays 0.0, which is exactly
## north-up: the behaviour that predates it.
signal heading_changed(deg: float)
## How much the compass can be believed, as one of the ACC_* levels below —
## Android's own SENSOR_STATUS_ACCURACY_*, passed straight through.
##
## THIS IS THE "STATES, NOT CRASHES" LAW APPLIED TO A SENSOR. A magnetometer
## next to a laptop, a speaker magnet or a car dashboard is not broken; it is
## *uncalibrated*, it says so, and the only wrong answer is to keep drawing a
## confident heads-up dial from it. The radar reads this and falls back to
## north-up with the arrow suppressed until the level comes back.
signal heading_accuracy_changed(level: int)
## The magnetic declination now folded into `heading()`, degrees east-positive,
## recomputed only when the fix moves materially or enough time passes. Fires
## once when it is first known and again on every material change, so the log
## can carry the number that was actually applied rather than an assumption.
signal declination_changed(deg: float)
## How the phone is being held, and therefore what `heading()` MEANS. Fires only
## on a change. See POSE_* below; the radar shows it, and it is in logcat.
signal pose_changed(pose: String, tilt_deg: float)
## The compass stopped talking, or started again. See HEADING_STALE_MS.
##
## This is the "states, not crashes" law pointed at our own plumbing rather than
## at the hardware. Every other honesty signal in this file reports something the
## platform told us; this one reports something nobody tells us at all — that a
## stream which was working has quietly stopped — because that is the exact
## failure this file shipped with twice.
signal heading_stale_changed(stale: bool)

## THE HANDSHAKE IS NO LONGER SPELLED HERE. `scripts/seam.gd` is still what
## runs it; the adapter below is what calls it, with the NEEDS on the next line.
## THE AAR THIS SCRIPT WAS WRITTEN AGAINST. Compared with the plugin's own
## `plugin_version()` at attach; see `scripts/seam.gd` for why a mismatch is
## worth a loud line and a degrade rather than a shrug.
const NEEDS := "ixloc/1"
const SINGLETON := "IxLoc"
## THE ONE DOOR TO IxLoc. Refactor R5: has_singleton, get_singleton and the
## version handshake live in `scripts/adapters/loc_adapter.gd`.
const LocAdapterScript = preload("res://scripts/logic/senses/adapters/loc_adapter.gd")

# ── hold pose ────────────────────────────────────────────────────────────────
# The azimuth is a rotation about the device's own z axis, which points at the
# sky only while the phone is lying flat. Held upright to be looked at — the
# pose the radar is actually used in, and the pose a necklace or a mirror will
# be worn in — that axis is horizontal and the azimuth degenerates. IxLoc.kt
# reads the two poses through two different remaps and says which it used.
#
# Mirrored here so the classification can be tested without a phone, and so the
# thresholds live in exactly one readable place per language. Keep the numbers
# identical to UPRIGHT_ENTER_DEG / UPRIGHT_EXIT_DEG in IxLoc.kt.

## Lying down, either face. The azimuth is the classic compass heading.
const POSE_FLAT := "flat"
## Standing up. The azimuth is the direction the TOP of the phone points, which
## held up to a face is the direction that face is looking.
const POSE_UPRIGHT := "upright"
## Screen tilt off horizontal at which the upright convention takes over…
const POSE_UPRIGHT_ENTER_DEG := 30.0
## …and the tilt it must fall back under to hand it back. The gap between the
## two is not slack, it is the whole point: a phone resting at the switch point
## must not flip convention twice a second and shiver the dial.
const POSE_UPRIGHT_EXIT_DEG := 20.0


## Which pose a tilt means, given the pose we were already in. A tilt inside the
## dead band is not an answer, so it keeps `previous` — which is why this takes
## one and why a phone held at 25° is stable rather than undecided.
static func classify_pose(tilt_deg: float, previous: String) -> String:
	if tilt_deg >= POSE_UPRIGHT_ENTER_DEG:
		return POSE_UPRIGHT
	if tilt_deg <= POSE_UPRIGHT_EXIT_DEG:
		return POSE_FLAT
	return previous


## The tilt IxLoc measures, from the world-up component of the screen normal —
## element 8 of Android's rotation matrix. ±1 is flat, 0 is on edge. The abs()
## is deliberate: face-down is still flat.
static func screen_tilt_deg(up_component: float) -> float:
	return rad_to_deg(acos(clampf(absf(up_component), 0.0, 1.0)))

# ── compass reliability ──────────────────────────────────────────────────────
# Android's SensorManager.SENSOR_STATUS_ACCURACY_* values, mirrored so GDScript
# and every test can name them without an Android import. The numbers are
# Android's; do not renumber them.
const ACC_UNRELIABLE := 0
const ACC_LOW := 1
const ACC_MEDIUM := 2
const ACC_HIGH := 3
## Before the platform has said anything. Not a level Android ever sends.
##
## Treated as TRUSTED, deliberately. onAccuracyChanged is not guaranteed to fire
## at all on some vendor stacks, and a dial that refused to work until a
## callback that may never come would be a dial that never works — the exact
## opposite of the honesty this is for. Silence keeps the behaviour that predates
## this file; only an explicit LOW or UNRELIABLE takes the heads-up away.
const ACC_UNKNOWN := -1


## True when the compass is worth drawing a direction from. MEDIUM is the lowest
## level Android considers usable, and UNKNOWN means nobody has told us
## otherwise.
static func accuracy_trusted(level: int) -> bool:
	return level == ACC_UNKNOWN or level >= ACC_MEDIUM


## The level, said out loud, for a log and for the hint on screen.
static func accuracy_name(level: int) -> String:
	match level:
		ACC_HIGH: return "high"
		ACC_MEDIUM: return "medium"
		ACC_LOW: return "low"
		ACC_UNRELIABLE: return "unreliable"
		_: return "unknown"
## Mean Earth radius (IUGG). Haversine on a sphere is good to ~0.5% — three
## orders of magnitude finer than a coarse fix, so the ellipsoid can wait.
const EARTH_RADIUS_M := 6371008.8

var _fix := {}
## Always the raw magnetic azimuth, exactly as the sensor reported it. The true
## heading is derived, never stored, so there is one place a declination can be
## applied and one place it can be wrong.
var _magnetic := 0.0
var _declination := 0.0
var _has_declination := false
var _heading_accuracy := ACC_UNKNOWN
## When the last heading sample landed, on Time.get_ticks_msec()'s clock, and
## whether one ever has. See tick_heading().
var _heading_at_ms := 0
var _heading_seen := false
var _heading_stale := false
## The pose the last heading was measured in. Flat until a phone says otherwise,
## which is also the honest answer on a desktop with no sensor at all.
var _pose := POSE_FLAT
var _pose_tilt := 0.0
var _android: Object = null
var _door := LocAdapterScript.new(NEEDS, "geo", "ixloc", "none")
## Mirrors what was last asked of the plugin, so a repeated request is free and
## a desktop can be asserted against without a radio.
var _high_accuracy := false


func _ready() -> void:
	start()


## Begins listening. Idempotent; safe to call before or after _ready().
func start() -> void:
	if _android != null:
		return
	if _door.present():
		# THE VERSION HANDSHAKE happens inside the adapter. A stale ixloc under a
		# fresh script is the silent failure `scripts/seam.gd` exists for; on a
		# mismatch this seam keeps the desktop road — a fix from wherever else it
		# can get one — and the adapter's seam said why.
		_android = _door.attach()
		if _android == null:
			return
		_android.connect("location_changed", _on_android_fix)
		# Additive: a phone on an older ixloc aar has no such signal, and a
		# missing compass is the desktop case, which is already drawn right.
		if _android.has_signal("heading_changed"):
			_android.connect("heading_changed", _on_android_heading)
		else:
			print("geo: ixloc has no heading_changed — dial stays north-up")
		# Both additive, both guarded with has_signal (which, unlike has_method,
		# tells the truth about a JNISingleton). A phone on an older ixloc aar
		# simply never learns a declination and never learns an accuracy level:
		# the heading stays magnetic and labelled magnetic, and the dial trusts
		# it exactly as much as it did before this build.
		if _android.has_signal("declination_changed"):
			_android.connect("declination_changed", _on_android_declination)
		else:
			print("geo: ixloc has no declination_changed — heading stays magnetic")
		if _android.has_signal("heading_accuracy_changed"):
			_android.connect("heading_accuracy_changed", _on_android_heading_accuracy)
		else:
			print("geo: ixloc has no heading_accuracy_changed — compass unaudited")
		# Additive too. An older aar has no pose signal, which means it also has
		# no pose *handling* — its heading is the flat-only one, and saying "flat"
		# forever is the truthful description of that build, not a fallback.
		if _android.has_signal("pose_changed"):
			_android.connect("pose_changed", _on_android_pose)
		else:
			print("geo: ixloc has no pose_changed — heading is flat-pose only")
		_android.call("start")
		print("geo: source=ixloc")
		return
	var env := _env_fix()
	if env.is_empty():
		print("geo: source=none (no IxLoc, no HEXY_LAT/HEXY_LON)")
		return
	print("geo: source=env lat=", env["lat"], " lon=", env["lon"])
	_set_fix(env)


func stop() -> void:
	if _android != null:
		_android.call("stop")


## True when a position source exists at all — not a claim that a fix has
## landed. `current().is_empty()` is the honest question for "do we know where
## we are right now".
func available() -> bool:
	return _android != null or not _env_fix().is_empty()


func source_name() -> String:
	if _android != null:
		return "ixloc"
	return "env" if not _env_fix().is_empty() else "none"


## {lat, lon, acc} or {} when nothing is known.
func current() -> Dictionary:
	return _fix.duplicate()


## Injection point for the tests and the desktop rig: hand it a fix and every
## listener reacts exactly as it would to a real one.
func set_fix(lat: float, lon: float, acc: float) -> void:
	_set_fix({"lat": lat, "lon": lon, "acc": acc})


## Which way the body is facing, degrees clockwise from north — TRUE north once
## a declination is known, magnetic until then. 0.0 means "we do not know",
## which is drawn identically to "facing north": the desktop rig and every
## pre-heading build both live there.
func heading() -> float:
	if _has_declination:
		return apply_declination(_magnetic, _declination)
	return _magnetic


## The raw azimuth off the sensor, before any correction. Kept so a log can show
## the true-versus-magnetic difference rather than assert it.
func heading_magnetic() -> float:
	return _magnetic


## True when `heading()` is referenced to TRUE north. False is not a failure —
## it is the honest state of a phone that has no fix yet — but nothing on screen
## may say "true" while this says false.
func heading_is_true() -> bool:
	return _has_declination


## Degrees east-positive, added to the magnetic azimuth. 0.0 when unknown, and
## `heading_is_true()` is what separates that from a genuine 0.0 declination.
func declination() -> float:
	return _declination


## One of the ACC_* levels. ACC_UNKNOWN until the platform speaks.
func heading_accuracy() -> int:
	return _heading_accuracy


## True when the compass is worth drawing a direction from.
func heading_trusted() -> bool:
	return accuracy_trusted(_heading_accuracy)


## True when a heading sensor is actually feeding us, as opposed to the 0.0 that
## means north-up by default. The radar draws a moving north tick only for this.
func has_heading() -> bool:
	return _android != null and _android.has_signal("heading_changed")


## Ask the position source for GNSS-grade accuracy, or let it go back to sleep.
##
## THE BATTERY LAW LIVES HERE. High accuracy is a ~2 s GNSS duty cycle and it is
## held only while something on screen is actually using a bearing — the radar
## dial being open, guidance running. Everything else runs balanced at ~10 s,
## which is what a half-day of battery costs. Idempotent, so a caller may shout
## it every frame.
func set_mode(high: bool) -> void:
	if _high_accuracy == high:
		return
	_high_accuracy = high
	# NOT guarded by has_method(). A Godot Android plugin arrives as a
	# JNISingleton, which dispatches through its own method map rather than
	# through MethodBind — so Object.has_method() answers *false* for every
	# @UsedByGodot method it has. On device that guard silently swallowed every
	# mode change: GDScript printed `geo: mode=high`, the plugin never heard, and
	# `IxLoc: fix acc=100.0m mode=balanced` kept arriving with the dial wide open.
	# has_signal() does not have this problem (signals are really added to the
	# object), which is why the heading connection above may still be guarded.
	if _android != null:
		_android.call("set_mode", high)
	print("geo: mode=", "high" if high else "balanced")


func high_accuracy() -> bool:
	return _high_accuracy


## Injection point for the tests and the desktop rig, mirroring set_fix. The
## value is a MAGNETIC azimuth, the same thing the sensor hands over.
## Sentinel for `at_ms` below: "stamp it with the clock". It is not -1, because
## a caller ageing a sample writes `Time.get_ticks_msec() - 5000`, and in the
## first five seconds of a run that arithmetic is legitimately negative — a
## sentinel any real argument can collide with silently stamps the sample as
## *now*, which is the exact opposite of what was asked. Cost an afternoon.
const AT_MS_NOW := -0x7FFFFFFF


## `at_ms` lets a test place the sample on the watchdog's clock; left alone it is
## now, which is what every real caller means.
func set_heading(deg: float, at_ms: int = AT_MS_NOW) -> void:
	_set_heading(deg, at_ms)


## Injection point for the tests and the desktop rig: pretend a GeomagneticField
## was consulted and it said this.
func set_declination(deg: float) -> void:
	_set_declination(deg)


## Injection point for the tests: pretend the platform reported this level.
func set_heading_accuracy(level: int) -> void:
	_set_heading_accuracy(level)


## Injection point for the tests and the desktop rig: pretend the phone is being
## held this way. Same path the plugin's signal takes.
func set_pose(pose_name: String, tilt_deg: float) -> void:
	_set_pose(pose_name, tilt_deg)


## How the phone is being held — POSE_FLAT or POSE_UPRIGHT — and therefore what
## `heading()` means. POSE_FLAT on anything with no sensor, which is honest:
## that is the convention a heading of 0.0 was never measured in.
func pose() -> String:
	return _pose


## The screen tilt off horizontal that decided `pose()`, in degrees.
func pose_tilt() -> float:
	return _pose_tilt


func _on_android_fix(lat: float, lon: float, acc: float) -> void:
	_set_fix({"lat": lat, "lon": lon, "acc": acc})


func _on_android_heading(deg: float) -> void:
	_set_heading(deg)


func _on_android_declination(deg: float) -> void:
	_set_declination(deg)


func _on_android_heading_accuracy(level: int) -> void:
	_set_heading_accuracy(level)


func _on_android_pose(pose_name: String, tilt_deg: float) -> void:
	_set_pose(pose_name, tilt_deg)


func _set_pose(pose_name: String, tilt_deg: float) -> void:
	_pose_tilt = tilt_deg
	if pose_name == _pose:
		return
	_pose = pose_name
	print("geo: pose=%s tilt=%.1f°" % [_pose, _pose_tilt])
	pose_changed.emit(_pose, _pose_tilt)


# ── the staleness watchdog ───────────────────────────────────────────────────
# A HEADING THAT STOPPED ARRIVING LOOKS EXACTLY LIKE A PHONE HELD PERFECTLY
# STILL, and that is the whole problem. Nothing in a stream of numbers says "this
# was the last one". So the only way to tell a working compass from a dead one is
# the clock: IxLoc.kt sends a keepalive every second however still the phone is
# (HEADING_KEEPALIVE_MS there), so silence past a few seconds is not stillness,
# it is a fault — a listener that connected after the one and only emit, a
# listener unregistered by a pause that never came back, a sensor the platform
# quietly stopped feeding.
#
# The response is to stop claiming, not to guess. The radar drops out of heads-up
# and becomes the north-up map it was before the compass existed, which is a
# drawing that is *true* rather than one that is merely still moving. Rotating
# the world by a number from an unknown number of seconds ago is the one option
# that is actually dishonest, and it is what the dial did for two releases.

## How long a silence has to last before the heading is disowned. Four times the
## plugin's one-second keepalive, so an ordinary hiccup — a dropped sample, a
## busy frame, a garbage collection — can never trip it, and a genuinely dead
## stream is caught inside a blink.
const HEADING_STALE_MS := 4000


## Whether a heading that last arrived at `last_ms` is too old to use at
## `now_ms`. A stream that has never delivered anything is NOT stale: it is a
## desktop, or a phone with no magnetometer, and those have always drawn north-up
## without anybody calling it a fault.
static func heading_is_stale(seen: bool, last_ms: int, now_ms: int) -> bool:
	if not seen:
		return false
	return now_ms - last_ms >= HEADING_STALE_MS


## Drive the watchdog. Public and clock-injected so a test can age a heading by
## four seconds without waiting four seconds; `_process` passes the real clock.
func tick_heading(now_ms: int) -> void:
	var stale := heading_is_stale(_heading_seen, _heading_at_ms, now_ms)
	if stale == _heading_stale:
		return
	_heading_stale = stale
	if stale:
		# Named, numbered, and pointed at the cause. "The dial stopped rotating"
		# is a mystery; this is a bug report the log writes by itself.
		print("geo: heading stale — no sensor sample for %.1fs; " % \
			((now_ms - _heading_at_ms) / 1000.0),
			"dial drops out of heads-up rather than rotate by a stale number")
	else:
		print("geo: heading live again — samples are arriving")
	heading_stale_changed.emit(stale)


func _process(_delta: float) -> void:
	tick_heading(Time.get_ticks_msec())


## True when the heading is old enough that nothing should be rotated by it.
func heading_stale() -> bool:
	return _heading_stale


## True when a heading may actually be used to turn the world: a sensor is
## feeding us AND it has not gone quiet. This is what the radar reads; the older
## `has_heading()` answers the narrower question of whether a source exists at
## all, which is still the right question for a caption.
func has_live_heading() -> bool:
	return _heading_seen and not _heading_stale


func _set_heading(deg: float, at_ms: int = AT_MS_NOW) -> void:
	_magnetic = fposmod(deg, 360.0)
	_heading_at_ms = Time.get_ticks_msec() if at_ms == AT_MS_NOW else at_ms
	_heading_seen = true
	if _heading_stale:
		_heading_stale = false
		print("geo: heading live again — samples are arriving")
		heading_stale_changed.emit(false)
	heading_changed.emit(heading())


func _set_declination(deg: float) -> void:
	var was_true := _has_declination
	_declination = deg
	_has_declination = true
	declination_changed.emit(_declination)
	# The dial is now pointing somewhere else, and nothing else is going to say
	# so until the next sensor sample.
	#
	# ONLY IF THERE IS A HEADING TO CORRECT. Without this guard the declination
	# lands on the initial `_magnetic` of 0.0 and announces a heading of
	# `0 + declination` as though a sensor had said it — which on device was the
	# constant 339° the dial was stuck on, a number assembled entirely out of a
	# default and a correction with no measurement anywhere in it. A declination
	# is a correction, and correcting nothing yields nothing.
	if _heading_seen and (not was_true or not is_zero_approx(deg)):
		heading_changed.emit(heading())


func _set_heading_accuracy(level: int) -> void:
	if _heading_accuracy == level:
		return
	_heading_accuracy = level
	heading_accuracy_changed.emit(level)


func _set_fix(fix: Dictionary) -> void:
	_fix = fix
	changed.emit(_fix.duplicate())


func _env_fix() -> Dictionary:
	if not (OS.has_environment("HEXY_LAT") and OS.has_environment("HEXY_LON")):
		return {}
	var lat := float(OS.get_environment("HEXY_LAT"))
	var lon := float(OS.get_environment("HEXY_LON"))
	var acc := 25.0
	if OS.has_environment("HEXY_ACC"):
		acc = float(OS.get_environment("HEXY_ACC"))
	return {"lat": lat, "lon": lon, "acc": acc}


# ── heading math ─────────────────────────────────────────────────────────────
# Statics, mirroring what IxLoc.kt does on device, so the awkward parts — the
# seam at north, the shortest way round — can be checked without a magnetometer.


## Signed shortest turn from `a` to `b`, in (-180, 180]. Positive is clockwise.
## Every heading comparison in this file goes through it, because subtracting
## two compass bearings directly is wrong exactly once per revolution.
static func heading_delta(a: float, b: float) -> float:
	return fposmod(b - a + 180.0, 360.0) - 180.0


## One low-pass step toward `raw`, taken on the circle rather than on the
## number. Averaging 359° and 1° arithmetically gives 180° — a needle crossing
## north would swing all the way through south. Interpolating the *turn* has no
## seam, so the same alpha behaves identically at every bearing.
static func heading_smooth(prev: float, raw: float, alpha: float) -> float:
	return fposmod(prev + heading_delta(prev, raw) * clampf(alpha, 0.0, 1.0), 360.0)


# ── true north ───────────────────────────────────────────────────────────────
# A magnetometer measures the field, and the field does not point at the pole.
# The difference is the magnetic declination: about +4° in Berlin, -14° in
# Seattle, and past 20° in plenty of inhabited places — bigger than the
# ON_TARGET_DEG window the radar calls "straight ahead", so it is not noise.
#
# The number itself comes from android.hardware.GeomagneticField (the WMM), which
# needs a position and a date; it therefore exists only once a fix has landed.
# The arithmetic is here, where it can be checked at the 0/360 seam without a
# magnetometer or a satellite.


## Magnetic azimuth plus declination, folded back onto the circle.
## Declination is east-positive, which is the sign convention Android uses:
## true = magnetic + declination.
static func apply_declination(magnetic: float, declination: float) -> float:
	return fposmod(magnetic + declination, 360.0)


## How far the body has to move before the declination is worth recomputing.
## The WMM varies by well under a tenth of a degree per kilometre anywhere on
## Earth, so a kilometre is already far finer than the compass beneath it.
const DECLINATION_REFRESH_M := 1000.0
## …and how long before it is recomputed anyway. Declination drifts by a fraction
## of a degree per *year*; five minutes is not about the field moving, it is about
## a phone that has been carried a long way by a source too coarse to notice.
const DECLINATION_REFRESH_MS := 300000


## True when the declination cached for `last` no longer describes `now`.
##
## Never per sample: GeomagneticField is a spherical-harmonic evaluation and the
## fix arrives every two seconds with the dial open. Recompute when the body has
## actually gone somewhere, or when enough time has passed that it might have.
## An empty `last` means nothing has ever been computed, which is always due.
static func declination_needs_refresh(last: Dictionary, now_fix: Dictionary,
		last_ms: int, now_ms: int) -> bool:
	if not is_fix(now_fix):
		return false
	if not is_fix(last):
		return true
	if now_ms - last_ms >= DECLINATION_REFRESH_MS:
		return true
	return distance_m(last, now_fix) >= DECLINATION_REFRESH_M


# ── pure math ────────────────────────────────────────────────────────────────
# Statics, so the tests can check the numbers without a scene tree, a radio, or
# a permission dialog anywhere in sight.


## True when a dictionary carries a usable position. Everything that reads geo
## off the wire goes through this: a peer on an older build sends no `geo` at
## all, and a peer on a newer one might send a shape we do not expect.
static func is_fix(d: Variant) -> bool:
	if not (d is Dictionary):
		return false
	if not (d.has("lat") and d.has("lon")):
		return false
	var lat: Variant = d["lat"]
	var lon: Variant = d["lon"]
	if not ((lat is float or lat is int) and (lon is float or lon is int)):
		return false
	return absf(float(lat)) <= 90.0 and absf(float(lon)) <= 180.0


## True when a dictionary carries a usable *heading* — the `head` half of a
## presence heartbeat. Same bargain as is_fix: a peer built before headings
## crossed the wire sends none, a relay strips it, and anything malformed is
## treated exactly as absent. Nobody downstream is allowed to invent a
## direction, so this is the only gate.
##
## Degrees are NOT range-checked before folding: 400° is a well-formed bearing
## written badly, and fposmod says what it means. Non-finite is not.
static func is_heading(d: Variant) -> bool:
	if not (d is Dictionary) or not d.has("deg"):
		return false
	var deg: Variant = d["deg"]
	if not (deg is float or deg is int):
		return false
	return is_finite(float(deg))


## The bearing inside a heading dict, folded onto the circle. -1.0 when there
## is none — the same "we do not know" the radar's plots already carry, and a
## value no real bearing can take.
static func heading_of(d: Variant) -> float:
	return fposmod(float((d as Dictionary)["deg"]), 360.0) if is_heading(d) else -1.0


## Coarsest fix that can still say *where in the room* somebody is. A fused
## provider indoors on balanced power hands back a cached network fix with
## `acc` around 2000 m — a real position, honestly labelled, and useless here:
## two phones lying side by side on the same table get cell-tower centroids
## kilometres apart, and the bearing/distance drawn from them is noise.
##
## Anything coarser than this is treated exactly like having no fix at all, so
## the screen-relative placement that predates Phase 3 takes over and a visitor
## still appears. A radius wider than half the room cannot place anyone inside
## it, so the threshold is LEAVE_M / 2.
const PLACEABLE_ACC_M := LEAVE_M / 2.0


## True when a fix is good enough to *place* someone by, not merely well-formed.
##
## `acc` absent or <= 0 means the source did not say — an env fix, a test, a
## peer on a build that never sent one — and an unstated accuracy is taken at
## face value, the same as it always was. A stated one has to be small enough
## to mean something.
static func is_placeable(d: Variant) -> bool:
	if not is_fix(d):
		return false
	var acc := float((d as Dictionary).get("acc", 0.0))
	return acc <= 0.0 or acc <= PLACEABLE_ACC_M


## Great-circle metres between two fixes. Haversine: stable for the short
## distances this game cares about, where the spherical law of cosines loses
## its precision.
static func distance_m(a: Dictionary, b: Dictionary) -> float:
	if not (is_fix(a) and is_fix(b)):
		return -1.0
	var lat1 := deg_to_rad(float(a["lat"]))
	var lat2 := deg_to_rad(float(b["lat"]))
	var dlat := lat2 - lat1
	var dlon := deg_to_rad(float(b["lon"]) - float(a["lon"]))
	var h := sin(dlat / 2.0) * sin(dlat / 2.0) \
		+ cos(lat1) * cos(lat2) * sin(dlon / 2.0) * sin(dlon / 2.0)
	return 2.0 * EARTH_RADIUS_M * asin(sqrt(clampf(h, 0.0, 1.0)))


## Initial great-circle bearing from a to b, degrees clockwise from true north
## in [0, 360). "Which way do I turn to walk to you" — the number the visitor
## is placed by.
static func bearing_deg(a: Dictionary, b: Dictionary) -> float:
	if not (is_fix(a) and is_fix(b)):
		return -1.0
	var lat1 := deg_to_rad(float(a["lat"]))
	var lat2 := deg_to_rad(float(b["lat"]))
	var dlon := deg_to_rad(float(b["lon"]) - float(a["lon"]))
	var y := sin(dlon) * cos(lat2)
	var x := cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dlon)
	return fposmod(rad_to_deg(atan2(y, x)), 360.0)


# ── the close-range rule ─────────────────────────────────────────────────────
# TWO 6 m FIXES CANNOT RESOLVE A 6 m SEPARATION. This is not a tuning problem,
# it is geometry: each position is a disc, and when the discs overlap the vector
# between their centres is dominated by their own error rather than by where the
# two bodies are. On device, two phones on the same desk gave `acc≈6 m` each and
# 6 m apart — and the dial drew a confident arrow at whatever direction the last
# two centroids happened to fall in. That arrow was noise wearing a number.
#
# The gate is `distance < K * (acc_a + acc_b)`.
#
# WHY THE SUM, NOT THE ROOT-SUM-SQUARE. Adding the radii is the pessimistic,
# geometric reading — the worst case where both errors lie along the line joining
# the two people — and a bearing is exactly the quantity that worst case
# destroys. An RSS would be the right choice for an *expected* error; refusing to
# claim a direction is the place to take the worst one.
#
# WHY K = 1.25. K = 1.0 is the bare "the discs touch" case, and at the real
# device numbers (6 + 6 = 12 m) that would still have drawn a bearing at 13 m,
# where two overlapping-ish discs give perhaps ±25° of true direction — a wrong
# quadrant. K = 1.5 pushes the refusal out to 18 m, which is past the width of a
# room and starts refusing bearings that are genuinely useful. 1.25 puts the
# threshold at 15 m for a pair of 6 m fixes: the whole desk, the whole small
# room, refused; a peer across a courtyard still placed. It is the middle of the
# range the brief allows, chosen because both ends of that range are visibly
# wrong at the numbers this project actually measured.
const BEARING_ACC_K := 1.25


## The separation, in metres, below which a bearing between these two fixes is
## not worth claiming. 0.0 when neither side stated an accuracy — an unstated
## accuracy is taken at face value everywhere else in this file, and inventing a
## pessimistic one here would silently disable bearings for the desktop rig and
## for every peer on an older build.
static func bearing_floor_m(a: Dictionary, b: Dictionary) -> float:
	var acc_a := maxf(0.0, float(a.get("acc", 0.0)))
	var acc_b := maxf(0.0, float(b.get("acc", 0.0)))
	return BEARING_ACC_K * (acc_a + acc_b)


## True when two people are so close, relative to how well either is located,
## that the direction from one to the other is noise. Distance survives — it is
## a scalar and degrades gracefully — but the bearing does not.
static func close_range(a: Dictionary, b: Dictionary) -> bool:
	var d := distance_m(a, b)
	if d < 0.0:
		return false
	return d < bearing_floor_m(a, b)


# -- HONEST UNCERTAINTY, which replaced refusal (2026-08-18) --------------------
# close_range() above is arithmetically right and was a product mistake. Two
# phones 6 m apart with 3 m and 7 m fixes are inside the floor, so the dial
# refused the bearing and pinned the peer to a ring in the middle -- where it
# could not move when the phone turned. The whole point of the screen is FINDING
# somebody, and a marker that cannot move is a marker you cannot walk toward.
#
# The bearing was never unknown. It was uncertain, and those are different. So
# the direction is always shown, and the WIDTH of what is drawn carries how much
# it can be believed:
#
#     half-angle = atan((acc_a + acc_b) / distance)
#
# which is the angle subtended at one body by the other's combined error circle
# -- the geometry the refusal was hiding. It behaves the way the situation does:
#
#     100 m apart, 6+6 m fixes ->  atan(12/100)   =  7 deg   a narrow wedge
#      20 m apart, 6+6 m fixes ->  atan(12/20)    = 31 deg   "roughly that way"
#       6 m apart, 3+7 m fixes ->  atan(10/6)     = 59 deg   most of a quadrant
#       1 m apart, 3+7 m fixes ->  atan(10/1)     = 84 deg   nearly all of it
#
# Clamped at both ends. The floor exists because a zero-width wedge is invisible
# and because an unstated accuracy (the desktop rig, a peer on an older build) is
# taken at face value everywhere else in this file and would otherwise draw a
# hairline claiming perfection. The ceiling exists because past it the wedge has
# eaten so much of the circle that pointing at all is a lie -- and there the
# drawing degrades to a full ring meaning "somewhere around you", which is the
# only honest picture of two fixes that overlap each other.

## Narrowest wedge ever drawn. Not a claim about precision -- a minimum ink.
const SPREAD_MIN_DEG := 3.0
## Widest wedge that is still a wedge. Past this the caller draws a ring.
const SPREAD_MAX_DEG := 88.0
## At or past this, there is no direction left to point in: the two error
## circles overlap enough that every bearing is about as likely as any other.
const SPREAD_RING_DEG := 85.0


## Half-angle of the uncertainty wedge between two fixes, in degrees. See the
## block above for the formula and why each clamp is where it is.
##
## A non-positive distance is the fully degenerate case -- the same point, or
## two fixes that round to it -- and gets the maximum rather than a division.
static func bearing_spread_deg(a: Dictionary, b: Dictionary) -> float:
	var d := distance_m(a, b)
	if d <= 0.0:
		return SPREAD_MAX_DEG
	var acc := maxf(0.0, float(a.get("acc", 0.0))) + maxf(0.0, float(b.get("acc", 0.0)))
	return clampf(rad_to_deg(atan(acc / d)), SPREAD_MIN_DEG, SPREAD_MAX_DEG)


## True when the wedge has grown so wide that a direction is no longer worth
## drawing as a direction. The caller draws a full ring instead: the peer is
## somewhere around you, at a distance that is still perfectly real.
static func bearing_is_ring(a: Dictionary, b: Dictionary) -> bool:
	return bearing_spread_deg(a, b) >= SPREAD_RING_DEG


## The other way round, because that is how every caller reads: may I draw an
## arrow between these two? Requires placeable fixes on both sides *and* enough
## separation to mean something.
##
## NOTE: this is now only about drawing a CONFIDENT arrow -- the guidance arrow,
## the one that says "walk exactly this way". Placement no longer asks it.
## Everything that merely puts a peer somewhere uses bearing_spread_deg instead,
## because a wide wedge is a better answer than no answer.
static func bearing_trustworthy(a: Dictionary, b: Dictionary) -> bool:
	if not (is_placeable(a) and is_placeable(b)):
		return false
	return not close_range(a, b)


# ── metres to pixels ─────────────────────────────────────────────────────────
# The whole point of the phase: walk toward someone and their Hexy grows and
# comes round to the side they are actually on.

## Arm's length. Inside this, a visitor is as big as it ever gets.
const NEAR_M := 10.0
## Past this they have left the room, and the existing fade path takes over.
const LEAVE_M := 100.0
## Scale a visitor reaches when they are standing right next to you — bigger
## than the base a screen-relative guest gets, because they really are here.
const NEAR_SCALE := 0.8
## Fraction of the base scale left at LEAVE_M: a dot at the edge of the world.
const FAR_GAIN := 0.18


## True when a peer is far enough away to count as gone.
static func has_left(distance: float) -> bool:
	return distance > LEAVE_M


## Body radius scale for a visitor `distance` metres away, given the base scale
## a screen-relative visitor would get. Strictly decreasing in distance: close
## is big, far is small, and nothing in between surprises anyone.
static func scale_for(distance: float, base: float) -> float:
	if distance < 0.0:
		return base
	if distance <= NEAR_M:
		# Arm's length up to the base scale: they are here, so they are big.
		return lerpf(NEAR_SCALE, base, distance / NEAR_M)
	return lerpf(base, base * FAR_GAIN,
		clampf((distance - NEAR_M) / (LEAVE_M - NEAR_M), 0.0, 1.0))


## Where to stand relative to the local Hexy: `bearing` degrees clockwise from
## north becomes a screen direction with north up, and distance becomes how far
## out along it. Clamped into the ring so a visitor at 3 m is not drawn inside
## our own body and one at 99 m is not drawn off the edge.
static func screen_offset(bearing: float, distance: float,
		ring_min: float, ring_max: float) -> Vector2:
	var r := ring_min
	if distance > 0.0:
		r = lerpf(ring_min, ring_max, clampf(distance / LEAVE_M, 0.0, 1.0))
	var rad := deg_to_rad(bearing)
	# Screen y grows downward, so north is -y.
	return Vector2(sin(rad), -cos(rad)) * r
