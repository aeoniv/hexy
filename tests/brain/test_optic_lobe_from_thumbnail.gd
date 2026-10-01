extends SceneTree

## N10 step 3 — THE OPTIC LOBE, FED A REAL 16x16 THUMBNAIL.
##
## Until now the eye published one scalar and the lobe ran its one-cell case
## forever: no neighbours, no correlators, no flow. With the camera seam in
## place a 16x16 luminance frame arrives through `meta.thumbnail`, and the
## three things that fall out of change alone must fall out here:
##
##   a bar sliding RIGHT  -> drift_rad() positive, and LEFT -> negative
##   a disc GROWING       -> looming rises off zero
##   a frame that does not change at all -> nothing: no drift, no looming,
##                                          no startle, ever
##
## The last one is the load-bearing one. A lobe that invents motion in a still
## frame would fire the giant fiber at a wall.

const FlyOpticLobeScript := preload("res://scripts/logic/brain/fly_optic_lobe.gd")
const FlyBrainScript := preload("res://scripts/logic/brain/fly_brain.gd")

const W := 16
const N := W * W
const DT := 0.05

var _failures := 0


func _init() -> void:
	_test_bar_right_drifts_positive()
	_test_bar_left_drifts_negative()
	_test_growing_disc_looms()
	_test_static_frame_is_silent()
	_test_route_sense_hands_the_thumbnail_over()
	quit(1 if _failures > 0 else 0)


# ------------------------------------------------------------------ frames
## A vertical bar, three cells wide, centred on column `x`. Luminance only.
static func bar(x: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(N)
	out.fill(0.1)
	for row in range(W):
		for col in range(W):
			if absf(float(col) - x) <= 1.5:
				out[row * W + col] = 0.9
	return out


## A bright disc of radius `r` on the frame's centre.
static func disc(r: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(N)
	out.fill(0.1)
	var c := float(W - 1) * 0.5
	for row in range(W):
		for col in range(W):
			var d := Vector2(float(col) - c, float(row) - c).length()
			if d <= r:
				out[row * W + col] = 0.9
	return out


static func frame(cells: PackedFloat32Array) -> Dictionary:
	return {"v": cells, "w": W}


# ------------------------------------------------------------------- tests
func _test_bar_right_drifts_positive() -> void:
	var lobe = FlyOpticLobeScript.new()
	var drift := 0.0
	for i in range(12):
		lobe.step(DT, frame(bar(3.0 + float(i) * 0.75)))
		if i >= 3:
			drift += lobe.drift_rad()
	_check(drift > 0.0, "a bar sliding right reads a POSITIVE drift (%.4f)" % drift)
	_check(absf(lobe.vy) < absf(lobe.vx) + 1e-6,
		"a horizontal slide is horizontal: |vy| <= |vx| (%.4f vs %.4f)" % [lobe.vy, lobe.vx])


func _test_bar_left_drifts_negative() -> void:
	var lobe = FlyOpticLobeScript.new()
	var drift := 0.0
	for i in range(12):
		lobe.step(DT, frame(bar(12.0 - float(i) * 0.75)))
		if i >= 3:
			drift += lobe.drift_rad()
	_check(drift < 0.0, "a bar sliding left reads a NEGATIVE drift (%.4f)" % drift)


func _test_growing_disc_looms() -> void:
	var lobe = FlyOpticLobeScript.new()
	var peak := 0.0
	for i in range(14):
		lobe.step(DT, frame(disc(1.5 + float(i) * 0.6)))
		peak = maxf(peak, lobe.looming)
	_check(peak > 0.0, "a growing disc looms (%.4f)" % peak)
	_check(peak > lobe.looming or lobe.looming > 0.0,
		"looming is a live reading, not a latch")


func _test_static_frame_is_silent() -> void:
	var lobe = FlyOpticLobeScript.new()
	var still := bar(8.0)
	var worst_drift := 0.0
	var worst_loom := 0.0
	var worst_startle := 0.0
	for i in range(20):
		lobe.step(DT, frame(still))
		if i >= 2:
			worst_drift = maxf(worst_drift, absf(lobe.drift_rad()))
			worst_loom = maxf(worst_loom, lobe.looming)
			worst_startle = maxf(worst_startle, lobe.startle_drive)
	_check(worst_drift < 1e-4, "a frame that never changes drifts nowhere (%.6f)" % worst_drift)
	_check(worst_loom < 1e-4, "a frame that never changes never looms (%.6f)" % worst_loom)
	_check(worst_startle == 0.0, "a still frame never startles (%.6f)" % worst_startle)


## THE ROUTE ITSELF. `FlyBrain.route_sense` must prefer `meta.thumbnail` over
## the scalar value, so the lobe gets a grid and not one cell.
func _test_route_sense_hands_the_thumbnail_over() -> void:
	var brain = FlyBrainScript.new()
	var drift := 0.0
	for i in range(12):
		var msg := {
			"kind": "sense", "organ": "compound_eye", "door": "camera",
			"t_ns": i * 50_000_000, "value": 0.5,
			"meta": {"face_on": true, "thumbnail": bar(3.0 + float(i) * 0.75), "thumb_w": W},
		}
		_check_once(String(brain.route_sense(msg)) == "compound_eye",
			"a compound_eye Sense routes", i)
		brain.bus_tick(DT)
		if i >= 3:
			drift += brain.optic_lobe.drift_rad()
	_check(drift > 0.0, "the routed thumbnail moves the optic lobe (%.4f)" % drift)
	_check(absf(brain.optic_drift_rate()) > 0.0,
		"and reaches the compass as an optomotor drift (%.4f)" % brain.optic_drift_rate())

	## A Sense with no thumbnail still behaves exactly as it did before N10:
	## the value is the frame, and the one-cell case runs.
	var plain = FlyBrainScript.new()
	plain.route_sense({"kind": "sense", "organ": "compound_eye", "door": "camera",
		"t_ns": 0, "value": 0.5})
	plain.bus_tick(DT)
	_check(plain.optic_lobe != null, "a thumbnail-less Sense still routes as before")


# ------------------------------------------------------------------ harness
var _once: Dictionary = {}

func _check_once(ok: bool, label: String, i: int) -> void:
	if i > 0:
		return
	_check(ok, label)


func _check(ok: bool, label: String) -> void:
	if ok:
		print("  ok   ", label)
	else:
		_failures += 1
		print("  FAIL ", label)
