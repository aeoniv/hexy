extends SceneTree

## P10: `mic_band_adapter.gd` linear interpolation onto the `rate_hz` grid,
## the `max_gap_s` void rule, the forbidden extrapolation, and the refusal to
## accept anything shaped like raw PCM.

const MicBandAdapter := preload("res://scripts/logic/senses/learning/adapters/mic_band_adapter.gd")

var _failures := 0


func _initialize() -> void:
	_test_manifest()
	_test_linear_interpolation()
	_test_gap_voids()
	_test_no_extrapolation()
	_test_raw_pcm_refused()
	_test_wrong_schema_refused()
	quit(0 if _failures == 0 else 1)


func _test_manifest() -> void:
	var channels := MicBandAdapter.channels()
	_check(channels.size() == 4, "four band channels")
	_check(String(channels[0]["channel_id"]) == "mic.band0"
		and String(channels[3]["channel_id"]) == "mic.band3", "channels are mic.band0..3")
	_check(String(channels[0]["unit"]) == "normalized_log_energy", "unit is normalized_log_energy")
	_check(String(channels[0]["family"]) == "continuous", "family is continuous")
	var edges: Array = [channels[0]["band_hz"], channels[1]["band_hz"],
		channels[2]["band_hz"], channels[3]["band_hz"]]
	_check(edges[0] == [0.0, 500.0] and edges[1] == [500.0, 1500.0]
		and edges[2] == [1500.0, 4000.0] and edges[3] == [4000.0, 8000.0],
		"band edges are 0-500, 500-1500, 1500-4000, 4000-8000 Hz")
	_check(channels[0]["android_sensor_type"] == null, "the mic has no Android sensor type")


func _test_linear_interpolation() -> void:
	var a := MicBandAdapter.new()
	_check(bool(a.open(true, true)["ok"]), "opens under VOICE + RECORD_AUDIO")
	# Native band features at 0.0 and 1.0 s; the grid asks for 0.0, 0.5, 1.0.
	a.ingest_bands(0.0, [0.0, 1.0, 2.0, 3.0])
	a.ingest_bands(1.0, [1.0, 3.0, 6.0, 9.0])
	var w := a.window(3, 2.0, 1.0, true, true)
	_check(String(w["status"]) == "ok", "resampled window is ok")
	_check(String(w["version"]) == "hexy/skill-window/1", "version is skill-window/1")
	var t: PackedFloat32Array = w["tensor"]
	_check(t.size() == 12, "tensor is C=4 x T=3")
	# CT layout: channel c occupies [c*T, c*T + T).
	_check(_near(t[0], 0.0) and _near(t[1], 0.5) and _near(t[2], 1.0),
		"band0 interpolates linearly onto the grid")
	_check(_near(t[3], 1.0) and _near(t[4], 2.0) and _near(t[5], 3.0), "band1 interpolates")
	_check(_near(t[6], 2.0) and _near(t[7], 4.0) and _near(t[8], 6.0), "band2 interpolates")
	_check(_near(t[9], 3.0) and _near(t[10], 6.0) and _near(t[11], 9.0), "band3 interpolates")
	_check(absf(float(w["span_s"]) - 1.5) < 1e-6, "span_s equals T / rate_hz")


func _test_gap_voids() -> void:
	var a := MicBandAdapter.new()
	a.open(true, true)
	a.ingest_bands(0.0, [1.0, 1.0, 1.0, 1.0])
	a.ingest_bands(5.0, [2.0, 2.0, 2.0, 2.0])
	var w := a.window(4, 1.0, 5.0, true, true, 2.0)
	_check(String(w["status"]) == "void", "a gap larger than max_gap_s voids the window")
	_check(String(w["status_reason"]) == "stale_sample", "void reason is stale_sample")
	_check((w["tensor"] as PackedFloat32Array).is_empty(),
		"a voided window is never filled across the gap")


func _test_no_extrapolation() -> void:
	var a := MicBandAdapter.new()
	a.open(true, true)
	a.ingest_bands(1.0, [1.0, 1.0, 1.0, 1.0])
	a.ingest_bands(2.0, [2.0, 2.0, 2.0, 2.0])
	# Grid ends at 3.0, past the last observation.
	var w := a.window(3, 1.0, 3.0, true, true)
	_check(String(w["status"]) == "void", "a grid past the observed span voids")
	_check(String(w["status_reason"]) == "no_sample_yet", "extrapolation is refused, not invented")


func _test_raw_pcm_refused() -> void:
	var a := MicBandAdapter.new()
	a.open(true, true)
	var r := a.ingest_observation({
		"feature_schema": "watcher/features/band_energy/1",
		"features": [1.0, 1.0, 1.0, 1.0], "ts_mono": 0.0, "missing": false,
		"pcm": [0.1, 0.2, 0.3],
	})
	_check(not bool(r["ok"]), "an observation carrying PCM is refused")
	_check(String(r["reason"]) == "raw_pcm_refused", "refusal reason names raw PCM")
	_check(a.sample_count() == 0, "no PCM-bearing record reached the buffer")
	_check(a.rejected_raw_pcm() == 1, "the refusal is counted, not silently dropped")


func _test_wrong_schema_refused() -> void:
	var a := MicBandAdapter.new()
	a.open(true, true)
	var r := a.ingest_observation({"feature_schema": "watcher/features/light/1",
		"features": [1.0, 1.0, 1.0, 1.0], "ts_mono": 0.0, "missing": false})
	_check(not bool(r["ok"]), "a non-band-energy schema is refused")
	var r2 := a.ingest_bands(0.0, [1.0, 1.0])
	_check(not bool(r2["ok"]), "a feature vector of the wrong dim is refused")
	var r3 := a.ingest_observation({"feature_schema": "watcher/features/band_energy/1",
		"features": [0.0, 0.0, 0.0, 0.0], "ts_mono": 0.0, "missing": true,
		"status_reason": "os_silenced"})
	_check(not bool(r3["ok"]) and String(r3["reason"]) == "os_silenced",
		"a missing observation keeps its own reason and is never zero-filled")


func _near(a: float, b: float) -> bool:
	return absf(a - b) < 1e-4


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
