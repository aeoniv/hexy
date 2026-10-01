class_name VisionSource
extends "res://scripts/logic/senses/learning/sources/sensor_source.gd"

## N10 STEP 3 — THE EYE AS A STUDIO CHIP, so a hand gesture can be taught by
## SIGHT as well as by motion.
##
## TWENTY-THREE ROWS, in this order and no other:
##
##   0   vision.face_on      0 or 1        a face is in frame
##   1   vision.upright      0..1          the posture reading
##   2   vision.hand_present 0 or 1        a hand was seen within the gap
##   3..18 vision.lm_x0, vision.lm_y0 ... vision.lm_x7, vision.lm_y7
##                           0..1          eight landmarks, x then y, in
##                                         normalised frame coordinates
##   19  vision.wrist_lx     0..1          left wrist, x, frame fraction
##   20  vision.wrist_ly     0..1          left wrist, y, frame fraction
##   21  vision.wrist_rx     0..1          right wrist, x, frame fraction
##   22  vision.wrist_ry     0..1          right wrist, y, frame fraction
##
## THE WRISTS COME FROM THE POSE GRAPH, NOT THE HAND. The adapter's `wrists()`
## is [lx, ly, rx, ry] in image-space frame fractions, or empty when the pose
## graph did not see both wrists at MIN_VISIBILITY. Missing wrists never void
## the window: the same NEUTRAL_LANDMARK (0.5) used for a hand-absent frame
## carries all four rows, because a flat neutral is an honest absence and a
## voided window is not.
##
## THE HAND NO LONGER GATES THE SAMPLE. The first build demanded exactly
## sixteen landmark floats before a frame counted, so a person facing their own
## phone with both hands on it produced `no_sample_yet` for every window they
## ever recorded — which is exactly what a Fold run showed: the camera bound,
## `ImageAnalysis` went ACTIVE, and every TEACH record still ended
## `ok=false reason=no_sample_yet`. A FACE IS EVIDENCE. So the hand became a
## ROW rather than a gate: `hand_present` says whether there was one, and when
## there was not the sixteen landmark rows carry 0.5 — the WRIST ITSELF, since
## the adapter stores every landmark as `0.5 + delta` from the wrist. A
## face-only window is therefore a flat, honest hand at the origin and not an
## invented gesture in the frame's top-left corner.
##
## THE PROVIDER IS THE ADAPTER. `scripts/adapters/ixbody_adapter.gd` is the
## only thing that opens a lens; this source holds no camera, no image and no
## handle. `set_adapter()` makes the adapter both the gate oracle and the
## provider, so a sample has exactly one path in.
##
## THE GATE ORDER IS THE MIC'S (N9): plugin_unavailable -> consent_missing ->
## permission_denied -> plugin_busy, first shut gate named, and the adapter is
## the one entitled to say which, because it is the thing that knows.
##
## EIGHT LANDMARKS OR NONE, STILL — but now the rule is about the HAND BLOCK,
## not about the frame. A hand of any length other than sixteen floats is
## refused whole (the adapter has already dropped it; this is the second fence)
## and the frame is still sampled, as a frame with no hand in it.
##
## WHAT A SAMPLE NEEDS. Evidence that the lens is looking at something: a face,
## a fresh hand, or a thumbnail. Nothing at all is still `no_sample_yet` — a
## closed shutter must not become a row of zeros the fly can learn.
##
## CONTINUOUS, §1 rules literally: linear interpolation onto the fixed grid,
## extrapolation forbidden, a gap over `max_gap_s` voids the window, no
## substituted default and no zero fill anywhere.

const CONSENT_VISION := "vision"

const WINDOW_VERSION := "hexy/skill-window/1"
const CHANNEL_MANIFEST_VERSION := "hexy/channel-manifest/1"
const LAYOUT := "CT"
const DTYPE := "float32"
const FAMILY := "continuous"
const SENSOR_INPUT_ID := "camera"

## Eight (x, y) pairs behind the three scalars: 3 + 16 = 19.
const LANDMARK_PAIRS := 8
const LANDMARK_N := LANDMARK_PAIRS * 2
## Two wrists (lx, ly, rx, ry) appended after the hand block: 19 + 4 = 23.
const WRIST_N := 4
const CHANNELS_C := 3 + LANDMARK_N + WRIST_N
## Where the hand block starts.
const ROW_LANDMARKS := 3
## Where the wrist block starts.
const ROW_WRISTS := ROW_LANDMARKS + LANDMARK_N
## THE WRIST. The adapter maps the plugin's wrist-relative deltas by `0.5 + d`,
## so half is the wrist and a whole hand of halves is a hand at its own origin
## — the one neutral that is not a place in the frame.
const NEUTRAL_LANDMARK := 0.5

## The adapter publishes at 2/s; two consecutive frames more than this far
## apart are not one gesture, they are two glimpses.
const DEFAULT_MAX_GAP_S := 1.5
## What the plugin is asked for, so the manifest states a rate that is true.
const NATIVE_RATE_HZ := 2.0

const REASON_NO_SAMPLE := "no_sample_yet"
const REASON_STALE := "stale_sample"
const STATUS_OK := "ok"

var _adapter: Object = null
var _samples: Array = []


# ------------------------------------------------------------------ identity
func id() -> String:
	return "vision"


func label() -> String:
	return "Vision"


func glyph() -> String:
	return "◉"


func channel_count() -> int:
	return CHANNELS_C


func family() -> String:
	return FAMILY


func consent_key() -> String:
	return CONSENT_VISION


# ------------------------------------------------------------------- adapter
## The one door. Setting it also makes it this source's provider, so
## `read()` is the only path a sample can take.
func set_adapter(adapter: Object) -> void:
	_adapter = adapter
	if adapter != null and adapter.has_method("read"):
		set_provider(Callable(adapter, "read"))


func adapter() -> Object:
	return _adapter


## Asks Android for CAMERA, once, when the person turns vision consent on in
## the studio. The chip stays `permission_denied` until they answer.
func request_permission() -> bool:
	if _adapter != null and _adapter.has_method("request_permission"):
		return bool(_adapter.call("request_permission"))
	return false


func _on_arm() -> void:
	if _adapter != null and _adapter.has_method("arm"):
		_adapter.call("arm")


func _on_disarm() -> void:
	if _adapter != null and _adapter.has_method("disarm"):
		_adapter.call("disarm")


# -------------------------------------------------------------- availability
func _available() -> Dictionary:
	if not has_provider():
		return _unavailable(REASON_NO_PROVIDER)
	if _adapter != null and _adapter.has_method("why_unavailable"):
		# The adapter knows the plugin, the consent, the permission and the
		# door, in that order; it is the only thing entitled to say the
		# camera is ready.
		var why := String(_adapter.call("why_unavailable"))
		if why != "":
			return _unavailable(why)
		return {"ok": true, "reason": REASON_OK}
	if not consent_granted():
		return _unavailable(REASON_CONSENT_MISSING)
	return {"ok": true, "reason": REASON_OK}


# ------------------------------------------------------------------ lifecycle
func _on_start(_elapsed_s: float) -> void:
	_samples.clear()


func _on_stop() -> void:
	_samples.clear()


func diagnostic() -> Dictionary:
	var out := super.diagnostic()
	if _adapter != null and _adapter.has_method("is_armed"):
		out["armed"] = bool(_adapter.call("is_armed"))
	out["frames"] = _samples.size()
	return out


func _on_poll(elapsed_s: float) -> void:
	if not has_provider():
		return
	if not _accept_stamp(elapsed_s):
		return
	var reading: Variant = _provider.call()
	if typeof(reading) != TYPE_DICTIONARY:
		return
	var seen: Dictionary = reading
	if not bool(seen.get("ok", false)):
		return
	var marks: Array = Array(seen.get("landmarks", PackedFloat32Array()))
	# EIGHT OR NONE, for the HAND BLOCK. A hand of any other length is not a
	# hand this source understands, so the frame carries no hand at all — it is
	# never trimmed or padded into eight plausible pairs.
	var has_hand := marks.size() == LANDMARK_N
	if not has_hand and not marks.is_empty():
		marks = []
	var face := bool(seen.get("face_on", false))
	var thumb: Array = Array(seen.get("thumbnail", PackedFloat32Array()))
	# EVIDENCE, OR NO SAMPLE. See the header: a lens that is looking at nothing
	# must not become a row of defaults.
	if not face and not has_hand and thumb.is_empty():
		return
	var row := PackedFloat32Array()
	row.resize(CHANNELS_C)
	row[0] = 1.0 if face else 0.0
	row[1] = clampf(float(seen.get("upright", 0.0)), 0.0, 1.0)
	row[2] = 1.0 if has_hand else 0.0
	for i in range(LANDMARK_N):
		if not has_hand:
			row[ROW_LANDMARKS + i] = NEUTRAL_LANDMARK
			continue
		var v := float(marks[i])
		if not is_finite(v):
			return
		row[ROW_LANDMARKS + i] = v
	var wrists: Array = Array(seen.get("wrists", PackedFloat32Array()))
	var has_wrists := wrists.size() == WRIST_N
	for i in range(WRIST_N):
		if not has_wrists:
			row[ROW_WRISTS + i] = NEUTRAL_LANDMARK
			continue
		var wv := float(wrists[i])
		if not is_finite(wv):
			return
		row[ROW_WRISTS + i] = wv
	_samples.append({"t": elapsed_s, "f": row})
	_ring.append({"t": elapsed_s})
	_level = row[1]


func trim(before_s: float) -> void:
	super.trim(before_s)
	var kept: Array = []
	for entry in _samples:
		if float((entry as Dictionary)["t"]) >= before_s:
			kept.append(entry)
	_samples = kept


# ---------------------------------------------------------------------- part
func part(rate_hz: float, samples: int) -> Dictionary:
	if samples <= 0 or rate_hz <= 0.0:
		return rejected("invalid_window_config", rate_hz, samples, channels())
	if not consent_granted():
		# The CLOSE half of the consent check: a consent withdrawn between
		# START and now drops what was collected rather than salvaging it.
		_samples.clear()
		return rejected(REASON_CONSENT_MISSING, rate_hz, samples, channels())
	if _samples.size() < 2:
		return rejected(REASON_NO_SAMPLE, rate_hz, samples, channels())

	var step := 1.0 / rate_hz
	var last_t := float((_samples[_samples.size() - 1] as Dictionary)["t"])
	var first_t := float((_samples[0] as Dictionary)["t"])
	var start := last_t - float(samples - 1) * step
	# Extrapolation is forbidden: the grid must sit inside the observed span.
	if start < first_t:
		return rejected(REASON_NO_SAMPLE, rate_hz, samples, channels())

	var max_gap := 0.0
	for i in range(1, _samples.size()):
		max_gap = maxf(max_gap, float((_samples[i] as Dictionary)["t"])
			- float((_samples[i - 1] as Dictionary)["t"]))
	if max_gap > DEFAULT_MAX_GAP_S:
		return rejected(REASON_STALE, rate_hz, samples, channels())

	var tensor := PackedFloat32Array()
	tensor.resize(CHANNELS_C * samples)
	var cursor := 0
	for i in range(samples):
		var grid_t := start + float(i) * step
		while cursor + 1 < _samples.size() - 1 \
				and float((_samples[cursor + 1] as Dictionary)["t"]) <= grid_t:
			cursor += 1
		var a: Dictionary = _samples[cursor]
		var b: Dictionary = _samples[cursor + 1]
		var ta := float(a["t"])
		var tb := float(b["t"])
		var u := 0.0 if tb <= ta else clampf((grid_t - ta) / (tb - ta), 0.0, 1.0)
		var fa: PackedFloat32Array = a["f"]
		var fb: PackedFloat32Array = b["f"]
		for c in range(CHANNELS_C):
			tensor[c * samples + i] = fa[c] + (fb[c] - fa[c]) * u

	return {
		"version": WINDOW_VERSION,
		"channels": channels(),
		"samples": samples,
		"rate_hz": rate_hz,
		"span_s": float(samples) / rate_hz,
		"layout": LAYOUT,
		"dtype": DTYPE,
		"tensor": tensor,
		"status": STATUS_OK,
		"status_reason": "",
		"family": FAMILY,
		"clock_domain": "elapsed_realtime",
		"sample_count": _samples.size(),
		"max_gap_seen_s": max_gap,
	}


## THE MANIFEST. Twenty-three entries, in the row order at the top of this file.
## Every row is `robust_zscore` with a floor in its own unit (fly_skill_memory
## SD_FLOOR_BY_UNIT): a still face is a quiet window like a still phone, a hand
## entering or a head turn is an event. A level ("face present") is never a
## skill; the window mean is removed before the fly sees it.
static func channels() -> Array:
	var out: Array = []
	out.append(_channel("vision.face_on", "", "indicator", "robust_zscore"))
	out.append(_channel("vision.upright", "", "normalized", "robust_zscore"))
	out.append(_channel("vision.hand_present", "", "indicator", "robust_zscore"))
	for i in range(LANDMARK_PAIRS):
		out.append(_channel("vision.lm_x%d" % i, "x", "frame_fraction", "robust_zscore"))
		out.append(_channel("vision.lm_y%d" % i, "y", "frame_fraction", "robust_zscore"))
	out.append(_channel("vision.wrist_lx", "x", "frame_fraction", "robust_zscore"))
	out.append(_channel("vision.wrist_ly", "y", "frame_fraction", "robust_zscore"))
	out.append(_channel("vision.wrist_rx", "x", "frame_fraction", "robust_zscore"))
	out.append(_channel("vision.wrist_ry", "y", "frame_fraction", "robust_zscore"))
	return out


static func _channel(channel_id: String, axis: String, unit: String,
		norm_hint: String) -> Dictionary:
	return {
		"version": CHANNEL_MANIFEST_VERSION,
		"channel_id": channel_id,
		"sensor_input_id": SENSOR_INPUT_ID,
		"android_sensor_type": null,
		"family": FAMILY,
		"axis": axis,
		"unit": unit,
		"native_rate_hz": NATIVE_RATE_HZ,
		"norm_hint": norm_hint,
		"invariance": ["time_warp"],
		"age_channel": false,
	}
