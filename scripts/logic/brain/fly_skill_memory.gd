class_name FlySkillMemory
extends RefCounted

## N8 -- THE MUSHROOM BODY AS A SKILL ENGINE (`engine = "ffbrain-mb/1"`).
##
## A fly learns an odour by three factors meeting at one synapse: a sparse
## Kenyon-cell code for WHAT is happening, a dopamine pulse for WHETHER it
## mattered, and the KC->MBON weight that moves only when both are present.
## This file does exactly that over a `skill_window` [C,T]:
##
##     window [C,T] --(pool, z-score)--> feature F
##     F --(seeded sparse claws)--> drive over the pack's KC input cells
##     drive --(FRAMES steps of the real connectome)--> top-k `readout_kc` = CODE
##     teach "yes"  : w_plus[skill][CODE]  += eta * (1 - s_plus)   (PAM)
##     teach "no"   : w_minus[skill][CODE] += eta * (1 - s_minus)  (PPL1)
##     score        : raw = s_plus - s_minus in [-1, 1]; s = clamp(raw, 0, 1)
##
## KNOB 6: two columns per skill, an approach column fed by YES and an avoid
## column fed by NO (Le Moel & Wystrach 2020; Modi, Shuai & Turner 2020). The
## public `s` is the raw opponent difference CLAMPED to [0, 1] rather than
## remapped by (raw + 1) / 2: clamping keeps an untaught or fully-rejected
## window at 0 and a fully-learnt one at 1, so the 0.5 "recognized" and 0.1
## "background" lines mean exactly what they meant before and every fusion,
## policy and lesson caller is untouched. The remap would have parked an
## untaught skill at 0.5, i.e. on the recognition line. `s_plus`, `s_minus`
## and `raw` ride along in score() for callers that want the avoid axis.
##
## The connectome's own CSR weights never move. The only plastic thing is the
## per-skill KC column, which is why a skill exports as ~500 floats and imports
## on any creature running the SAME pack (hash-gated): that is how one Hexy
## TEACHES another. A stored prototype window per skill is what Hexy shows a
## human when asked to teach back.
##
## Ownership: this object holds its OWN FlyConnectomeRef over the same pack,
## reset before every encode. The living creature's brain (native or ref) is
## never touched, so encoding is deterministic and side-effect free.
##
## Contract (hexy-universal-skill-contract §6): this is an ENGINE competing on
## the same sealed test. It has no write path into exemplars, thresholds or
## verdict fusion; a caller reads `score()` and decides.

const FlyConnectomeRefScript := preload("res://scripts/logic/brain/fly_connectome_ref.gd")
## The two pure maps of a channel manifest live in q6 (brain loads q6).

const ENGINE := "ffbrain-mb/1"
## skill-contract §1a, revised 2026-09-23: ONE continuous channel is a window.
## A fly smells with one glomerulus lit and still forms a KC code; a single
## sensor (light, pressure, proximity) is teachable alone, its code is just
## small. Below IDEAL the engine mounts and scores; `thin` says so, nothing
## refuses. Zero channels is the only refusal.
const MIN_CONTINUOUS_CHANNELS := 1
const IDEAL_CONTINUOUS_CHANNELS := 6
## Exported skill-record format. 1 = single column (pre knob 6); 2 adds the
## avoid column. Both import; a format-1 record lands with w_minus = zeros.
const SKILL_RECORD_VERSION := "hexy/mb-skill/3"
const SKILL_RECORD_VERSIONS := ["hexy/mb-skill/1", "hexy/mb-skill/2", "hexy/mb-skill/3"]
## N8 step 4/10, record size: a format-2 record spelled its prototype window as
## `channels * samples` JSON floats -- ~22 KB at the real [11,64] contract, five
## times the lesson's 4 KB wire ceiling. Format 3 quantises it to ONE BYTE per
## sample with a per-channel scale/offset, carried as base64 (a JSON array of
## byte numbers would cost four chars a byte and undo the saving). A format-1 or
## format-2 record still imports, reading its plain `proto` as before.
const PROTO_LEVELS := 255.0
const MANIFEST_FILE := "manifest.json"
const CONFIG_FILE := "config.json"

const ROLE_KC_IN := ["sensory_kc_a", "sensory_kc_b"]
const ROLE_KC_OUT := "readout_kc"

## KC sparsity: a fly keeps ~5% of its Kenyon cells active per odour, and a
## code that sparse is what keeps two skills apart. Capped at the living tier's
## 16 (fly_connectome.gd) and floored at 4 for tiny packs like the toy.
const KC_SPARSITY_MAX := 16
const KC_SPARSITY_MIN := 4
const KC_SPARSITY_FRAC := 0.05
## KNOB 1 (N8 step 7): the twin is stepped in 4 ms slices, not the pack's
## 16 ms default. Same wall time per window, four times the resolution, so the
## membrane and synaptic taus actually integrate a gesture instead of jumping
## it. Every frame count below is in ENCODE_DT_MS units.
const ENCODE_DT_MS := 4.0
## Frames of connectome time one window is allowed to settle into a code
## (128 ms, as 8 x 16 ms was).
const FRAMES := 32
## Time bins a window is pooled into before projection.
## A KC below this rate is not in the code, however it ranks. The top-k alone
## would fill a code from a still phone's jitter (readout peaks ~0.7 for still,
## ~4.0 for a wave on the real pack, Fold gate 2026-09-22). Used by the top-k
## fallback, and as the APL's own silence floor.
const KC_RATE_MIN := 1.5
## KNOB 7 (N8 step 7): APL, the single giant inhibitory neuron that every
## Kenyon cell drives and that inhibits every Kenyon cell back (Lin et al.
## 2014). One scalar current, not a rank: theta = APL_GAIN * sum of the drive
## the surviving KCs deliver, and a KC is in the code when its rate clears
## theta. Because theta rises with total drive, the code's SIZE is held roughly
## constant across amplitude without any k, and a quiet window (every rate
## under KC_RATE_MIN) still yields nothing at all.
const USE_APL := true
const APL_GAIN := 0.4
## Bisection steps for the APL fixed point (theta = g * sum max(0, r - theta)).
const APL_STEPS := 24
const POOL_BINS := 8
## Pooling 64 samples into 8 bins averages noise down, so the pooled path floors at a fraction.
const POOL_SD_FLOOR_SCALE := 0.5
## Claws per KC input cell: how many features each one samples.
const CLAWS := 4
## Injection into the KC input cells, per unit of normalised drive.
const INJECT_GAIN := 4.0
## Drive is peak-normalised so a gesture fills the KC input. Rows with an sd
## floor also set a window gain = max over those rows of raw_sd / floor,
## clamped to 1: a still phone drives a fraction of the KC input and its jitter
## code never fills the bag. Rows without a floor leave the gain at 1.
## Streaming: connectome frames per window sample, 8 x 4 ms = the same 32 ms
## one sample used to get as 2 x 16 ms (knob 1).
const FRAMES_PER_SAMPLE := 8
## Streaming: a cell must be in the top-k on at least this fraction of the
## window's samples to count in the bag.
const BAG_MIN_FRAC := 0.15
## Streaming feature: velocity gain and the slow trace's step.
const DZ_GAIN := 4.0
const EMA_ALPHA := 0.2

## Fewer Kenyon cells than this and a stream of top-k codes covers most of
## the population (the 32-KC toy: a wave visits 15), so small packs fall back
## to the pooled single code. load_pack() sets `streaming` from this.
const STREAM_MIN_KC := 128

## When true, teach/score use encode_stream (the brain sees time); when false,
## the pooled single-code encode. Set by load_pack(), may be overridden.
var streaming: bool = true

## Dopamine step per teaching event, scaled by the prediction error (knob 5).
var eta: float = 0.7
## KNOB 6: PPL1 writes the avoid column at a fraction of PAM's step. A NO lands
## on the whole active code, and part of that code also belongs to the skill
## itself, so a full-size punishment takes the skill down with the
## counterexample. Half a step still drives a repeated counterexample under the
## background line in two NO while leaving the taught windows recognized.
var punish_scale: float = 0.5
## KNOB 4: the step size for `step_plastic()`'s per-skill delta dict, kept an
## order of magnitude under `eta` since it never scores anything by itself --
## it is exported and re-absorbed by whoever reads "plastic", not read by
## `_score_bag` here.
const PLASTIC_ETA: float = 0.05
## Put the (quantised) prototype window on the wire at all. False ships the
## column alone: the pupil scores and is taught exactly as before, it just
## cannot `teach_back()` what it never received.
var export_proto: bool = true
## s at or above this -> "recognized"; at or below `reject_at` -> "background".
var recognize_at: float = 0.5
var reject_at: float = 0.1

var pack_dir: String = ""
var pack_hash: String = ""
var seed: int = 8
var channels: int = 0
var samples: int = 0

var loaded: bool = false
var load_error: String = ""
## Set by configure(): "" or "window_too_thin" (C < MIN_CONTINUOUS_CHANNELS, i.e. no channel at all).
## `thin` is the honest fact for C < IDEAL_CONTINUOUS_CHANNELS: mounted, scoring, small code.
## The engine still encodes and scores a thin window (toy tests); the lesson refuses to mount it.
var configure_error: String = ""
var thin: bool = false
## channel index -> scale to radians, for channels declared `circular_sincos`
## (skill-contract §1a: context.tilt_heading rad, context.clock_phase day_fraction).
## Those rows are fed as sin/cos, never z-scored: 23:59 sits next to 00:01.
var _circular: Dictionary = {}
## channel index -> sd floor in the row's own unit, for rows declared
## `robust_zscore`. Per-window z-scoring blows a still sensor's noise up to
## unit variance and a still window then looks like a full gesture (Fold gate,
## 2026-09-22). Below the floor the row drives almost nothing into the KCs:
## for motion, amplitude IS identity.
var _sd_floor: Dictionary = {}
var _window_gain: float = 1.0

var _ref: RefCounted = null

## THE NATIVE ENCODER, HANDED IN AS A PLUGIN POINTER (B6c, rule R10).
## PORT CUT (s1 brain): the frozen file preloaded scripts/brain/mnn_runtime.gd
## (the voice tech's MnnRuntime) and built one here; the first port handed a
## factory for it. Voice loads brain, so a brain handed voice's code closes a
## cycle. What is handed in now is the IxMnn plugin object itself, as Q6Core
## gets it: the shell (scripts/integration/hand_ins.gd) runs the version
## handshake (the voice seam's ixmnn()) and injects the pointer, once, before
## any memory encodes. Null -- the default, and every desktop run -- is the ref
## path, exactly what MnnRuntime.ffbrain_encode does with no IxMnn singleton:
## `ref.reset()` then `frames` steps of `ref.step(input, dt_ms)`. Only on a
## phone with the native op does the encode differ (one native post, bit-exact
## by the frozen test_ffbrain_encode_ref_parity gate).
static var _native_source: Object = null
## True until the plugin has disappointed this memory once (an aar older than
## `ffbrain_encode`): then every window encodes on the ref path, no more asks.
var _ffbrain_encode_ok: bool = true

var _roles: Dictionary = {}
var _kc_in: PackedInt32Array = PackedInt32Array()
var _kc_out: PackedInt32Array = PackedInt32Array()
var _kc_pos: Dictionary = {}  # neuron id -> position in _kc_out

## Projection: per KC input cell, CLAWS (feature index, sign).
var _claw_idx: PackedInt32Array = PackedInt32Array()
var _claw_sign: PackedFloat32Array = PackedFloat32Array()

## skill_id -> {w_plus, w_minus: PackedFloat32Array, yes: int, no: int, proto: PackedFloat32Array}
var _skills: Dictionary = {}

var _input: PackedFloat32Array = PackedFloat32Array()
var _feature: PackedFloat32Array = PackedFloat32Array()
var _drive: PackedFloat32Array = PackedFloat32Array()
var _ema: PackedFloat32Array = PackedFloat32Array()

## What the LAST score saw, per skill: the one thing `mb_line()` reports that is
## not already in the column. Written by `_score_bag` (which never moves a
## weight either), read by `mb_line`, and nothing else looks at it.
var _last_view: Dictionary = {}


## Hand in the handshaken IxMnn singleton, or null to detach it. A plugin that
## failed the handshake must never reach this call.
static func attach_native(plugin: Object) -> void:
	_native_source = plugin


# -- loading ------------------------------------------------------------------

func load_pack(dir_path: String) -> bool:
	loaded = false
	load_error = ""
	_ref = FlyConnectomeRefScript.new()
	if not _ref.load_from_pack(dir_path):
		load_error = "weights:" + String(_ref.load_error)
		return false
	pack_dir = dir_path
	_read_manifest()
	_read_hash()
	_kc_in = PackedInt32Array()
	for role in ROLE_KC_IN:
		_kc_in.append_array(_roles.get(role, PackedInt32Array()) as PackedInt32Array)
	_kc_out = _roles.get(ROLE_KC_OUT, PackedInt32Array()) as PackedInt32Array
	if _kc_in.is_empty() or _kc_out.is_empty():
		load_error = "pack has no mushroom body roles (%s / %s)" % [ROLE_KC_IN, ROLE_KC_OUT]
		return false
	_kc_pos = {}
	for i in range(_kc_out.size()):
		_kc_pos[int(_kc_out[i])] = i
	_input.resize(int(_ref.n))
	streaming = _kc_out.size() >= STREAM_MIN_KC
	loaded = true
	return true


func _read_manifest() -> void:
	_roles = {}
	var f := FileAccess.open(pack_dir.path_join(MANIFEST_FILE), FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_ARRAY:
		return
	for entry in (parsed as Array):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var id: int = int((entry as Dictionary).get("id", -1))
		if id < 0 or id >= int(_ref.n):
			continue
		for tag in ((entry as Dictionary).get("role", []) as Array):
			var key: String = String(tag)
			var arr: PackedInt32Array = _roles.get(key, PackedInt32Array())
			arr.append(id)
			_roles[key] = arr


func _read_hash() -> void:
	pack_hash = ""
	var f := FileAccess.open(pack_dir.path_join(CONFIG_FILE), FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) == TYPE_DICTIONARY:
		pack_hash = String((parsed as Dictionary).get("hash", ""))


## Fix the window contract and build the seeded projection. Changing any of
## the three invalidates every skill, so this clears them.
func configure(new_channels: int, new_samples: int, new_seed: int = 8) -> void:
	channels = maxi(1, new_channels)
	configure_error = "" if new_channels >= MIN_CONTINUOUS_CHANNELS else "window_too_thin"
	thin = channels < IDEAL_CONTINUOUS_CHANNELS
	_circular = {}
	_sd_floor = {}
	samples = maxi(1, new_samples)
	seed = new_seed
	_skills = {}
	var f_len: int = channels * POOL_BINS
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	_claw_idx.resize(_kc_in.size() * CLAWS)
	_claw_sign.resize(_kc_in.size() * CLAWS)
	for c in range(_claw_idx.size()):
		_claw_idx[c] = rng.randi_range(0, f_len - 1)
		_claw_sign[c] = 1.0 if rng.randf() < 0.75 else -1.0
	_feature.resize(f_len)
	_drive.resize(_kc_in.size())


## Declare circular rows after configure(): {channel_index: scale_to_radians}.
func set_circular_channels(map: Dictionary) -> void:
	_circular = {}
	for k in map:
		var c: int = int(k)
		if c >= 0 and c < channels:
			_circular[c] = float(map[k])


## Declare sd floors after configure(): {channel_index: floor_in_row_unit}.
func set_sd_floors(map: Dictionary) -> void:
	_sd_floor = {}
	for k in map:
		var c: int = int(k)
		if c >= 0 and c < channels and float(map[k]) > 0.0:
			_sd_floor[c] = float(map[k])


## Physical noise floors per unit for `robust_zscore` rows: the one table is
## held by the skill memory that normalizes the measured channels.
const SD_FLOOR_BY_UNIT: Dictionary = {"m_s2": 0.6, "rad_s": 0.2, "uT": 0.5, "hPa": 0.05,
	"indicator": 0.05, "normalized": 0.05, "frame_fraction": 0.02}


## From a skill_window channel manifest: the floor of each `robust_zscore`
## row's unit. Unknown units keep per-window scaling.
static func sd_floor_from_manifest(manifest: Array) -> Dictionary:
	var out: Dictionary = {}
	for c in range(manifest.size()):
		var entry: Variant = manifest[c]
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		if String((entry as Dictionary).get("norm_hint", "")) != "robust_zscore":
			continue
		var unit := String((entry as Dictionary).get("unit", ""))
		if SD_FLOOR_BY_UNIT.has(unit):
			out[c] = float(SD_FLOOR_BY_UNIT[unit])
	return out


## From a skill_window channel manifest: the scale of each `circular_sincos`
## row. Radians keep their unit; phases scale by TAU.
static func circular_map_from_manifest(manifest: Array) -> Dictionary:
	var out: Dictionary = {}
	for c in range(manifest.size()):
		var entry: Variant = manifest[c]
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var inv: Variant = (entry as Dictionary).get("invariance", [])
		if typeof(inv) == TYPE_ARRAY and (inv as Array).has("circular_sincos"):
			out[c] = 1.0 if String((entry as Dictionary).get("unit", "")) == "rad" else TAU
	return out


func ready() -> bool:
	return loaded and channels > 0 and samples > 0


## N10 step 8 -- the episodic store explain() reads `last_seen` out of, or
## null. See attach_episodes().
var episodes: Object = null


func kc_count() -> int:
	return _kc_out.size()


func sparsity() -> int:
	return clampi(int(round(float(kc_count()) * KC_SPARSITY_FRAC)), KC_SPARSITY_MIN, KC_SPARSITY_MAX)


# -- encoding -----------------------------------------------------------------

## window -> feature: per channel, mean-pool `samples` into POOL_BINS, then
## z-score across the bins (offset and amplitude are the skill's shape, not
## its identity). Layout CT: values[c * samples + t].
func _featurize(values: PackedFloat32Array) -> void:
	var bins: int = POOL_BINS
	if not _sd_floor.is_empty():
		var mean_raw: PackedFloat32Array = PackedFloat32Array()
		var sd_raw: PackedFloat32Array = PackedFloat32Array()
		_channel_stats(values, mean_raw, sd_raw)  # sets _window_gain
	for c in range(channels):
		var base_v: int = c * samples
		var base_f: int = c * bins
		if _circular.has(c):
			_featurize_circular(values, c, base_v, base_f)
			continue
		var mean: float = 0.0
		for b in range(bins):
			var t0: int = (b * samples) / bins
			var t1: int = maxi(t0 + 1, ((b + 1) * samples) / bins)
			var acc: float = 0.0
			for t in range(t0, t1):
				acc += float(values[base_v + t]) if base_v + t < values.size() else 0.0
			var v: float = acc / float(t1 - t0)
			_feature[base_f + b] = v
			mean += v
		mean /= float(bins)
		var var_acc: float = 0.0
		for b in range(bins):
			var d: float = _feature[base_f + b] - mean
			var_acc += d * d
		var sd: float = sqrt(var_acc / float(bins)) + 1e-6
		if _sd_floor.has(c):
			sd = maxf(sd, float(_sd_floor[c]) * POOL_SD_FLOOR_SCALE)
		for b in range(bins):
			_feature[base_f + b] = (_feature[base_f + b] - mean) / sd


## Circular row: POOL_BINS/2 bins of mean sin, then the same bins of mean cos.
func _featurize_circular(values: PackedFloat32Array, c: int, base_v: int, base_f: int) -> void:
	var half: int = POOL_BINS / 2
	var scale: float = float(_circular[c])
	for b in range(half):
		var t0: int = (b * samples) / half
		var t1: int = maxi(t0 + 1, ((b + 1) * samples) / half)
		var sn: float = 0.0
		var cs: float = 0.0
		for t in range(t0, t1):
			var a: float = (float(values[base_v + t]) if base_v + t < values.size() else 0.0) * scale
			sn += sin(a)
			cs += cos(a)
		_feature[base_f + b] = sn / float(t1 - t0)
		_feature[base_f + half + b] = cs / float(t1 - t0)


## feature -> drive over the KC input cells, rectified and peak-normalised.
func _project() -> void:
	var peak: float = 0.0
	for i in range(_kc_in.size()):
		var acc: float = 0.0
		for c in range(CLAWS):
			var k: int = i * CLAWS + c
			acc += _feature[_claw_idx[k]] * _claw_sign[k]
		var d: float = maxf(0.0, acc)
		_drive[i] = d
		peak = maxf(peak, d)
	if peak > 0.0:
		for i in range(_kc_in.size()):
			_drive[i] = _drive[i] / peak * _window_gain


## `frames` steps of the same `input` from a reset potential: one post to the
## handed-in plugin when it holds this very network, else the ref path -- the
## two halves MnnRuntime.ffbrain_encode had (scripts/brain/mnn_runtime.gd,
## cb18a61), now both here.
func _encode_rates(input: PackedFloat32Array, frames: int, dt_ms: float) -> PackedFloat32Array:
	var native: PackedFloat32Array = _encode_on_plugin(input, frames, dt_ms)
	if not native.is_empty():
		return native
	_ref.reset()
	var rates := PackedFloat32Array()
	for _f in range(frames):
		rates = _ref.step(input, dt_ms)
	return rates


## The native half of [_encode_rates], or an EMPTY array meaning "use the ref
## path". Never raises: every way this can go wrong is a fallback, because a
## skill window that encodes differently on a phone is worse than a slow one.
##
## THE GATE IS NOT `has_method` (a JNISingleton answers it FALSE for every
## method it owns): the plugin is probed the only way that works -- call it and
## look at what comes back. A missing method answers null and latches
## `_ffbrain_encode_ok` off for the life of this memory.
##
## SHAPE IS THE SECOND GATE. The native lease holds ONE network -- the
## creature's, loaded by fly_connectome.gd from `ffbrain-flywire-v1`. A memory on
## some other pack must not be answered by it, so the neuron count has to match
## `_ref.n` before a single native float is trusted.
func _encode_on_plugin(input: PackedFloat32Array, frames: int, dt_ms: float) -> PackedFloat32Array:
	var empty := PackedFloat32Array()
	if not _ffbrain_encode_ok or frames <= 0 or _ref == null:
		return empty
	var plugin: Object = _native_source
	if plugin == null or not plugin.call("runtime_ready"):
		return empty
	var want: int = int(_ref.n)
	if want <= 0:
		return empty
	# The lease must be holding the SAME network this ref was loaded from.
	if int(plugin.call("ffbrain_count")) != want:
		return empty
	var raw: Variant = plugin.call("ffbrain_encode", input, frames, dt_ms)
	if not (raw is PackedFloat32Array):
		# null: an aar older than this seam. Stop asking.
		_ffbrain_encode_ok = false
		push_warning("FlySkillMemory: ixmnn has no ffbrain_encode — skill windows encode on the ref path")
		return empty
	var out: PackedFloat32Array = raw
	if out.size() != want:
		return empty
	return out


## THE CODE. The top-k `readout_kc` cells after FRAMES steps of the connectome
## under this window's drive, from a reset brain. Sorted ascending, as
## positions into the KC read-out group (0..kc_count-1).
func encode(values: PackedFloat32Array) -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()
	if not ready():
		return out
	_featurize(values)
	_project()
	_ref.reset()
	_input.fill(0.0)
	for i in range(_kc_in.size()):
		_input[_kc_in[i]] = INJECT_GAIN * _drive[i]
	# N10 step 4 -- THE ONE ENCODE CALL SITE. `_encode_rates` is the same FRAMES
	# steps of the same five lines: one post to the native `ixmnn-ffbrain` lease
	# on a phone that owns the op and whose loaded network is this pack, and
	# otherwise this very loop over `_ref`. Bit-exact either way --
	# `tests/test_ffbrain_encode_ref_parity.gd` is the gate.
	var rates: PackedFloat32Array = _encode_rates(_input, FRAMES, ENCODE_DT_MS)
	out = _sparse_code_of(rates)
	out.sort()
	return out


## One sample of the window as a feature the claws can read. A single z value
## per channel cannot tell a slow ramp from a wave once order is lost in the
## bag, so each channel's POOL_BINS slots carry three things a fly's antenna
## also carries: the level (z), its velocity (dz) and a slow trace (ema).
##   slots 0..2 : z        slots 3..5 : dz * DZ_GAIN        slots 6..7 : ema
## The projection built by configure() applies unchanged.
func _featurize_sample(values: PackedFloat32Array, t: int, mean: PackedFloat32Array, sd: PackedFloat32Array) -> void:
	for c in range(channels):
		var i: int = c * samples + t
		var x: float = float(values[i]) if i < values.size() else 0.0
		if _circular.has(c):
			_featurize_sample_circular(values, c, i, t, x)
			continue
		var z: float = (x - mean[c]) / sd[c]
		var prev: float = z
		if t > 0:
			prev = (float(values[i - 1]) - mean[c]) / sd[c]
		var dz: float = (z - prev) * DZ_GAIN
		_ema[c] = _ema[c] + (z - _ema[c]) * EMA_ALPHA
		var base_f: int = c * POOL_BINS
		for b in range(POOL_BINS):
			var v: float = z
			if b >= 6:
				v = _ema[c]
			elif b >= 3:
				v = dz
			_feature[base_f + b] = v


## Circular sample: slots 0..2 sin, 3..5 cos, 6..7 wrapped angular velocity.
func _featurize_sample_circular(values: PackedFloat32Array, c: int, i: int, t: int, x: float) -> void:
	var scale: float = float(_circular[c])
	var a: float = x * scale
	var da: float = 0.0
	if t > 0:
		da = wrapf(a - float(values[i - 1]) * scale, -PI, PI) * DZ_GAIN
	var base_f: int = c * POOL_BINS
	for b in range(POOL_BINS):
		var v: float = sin(a)
		if b >= 6:
			v = da
		elif b >= 3:
			v = cos(a)
		_feature[base_f + b] = v


func _channel_stats(values: PackedFloat32Array, mean: PackedFloat32Array, sd: PackedFloat32Array) -> void:
	mean.resize(channels)
	sd.resize(channels)
	var gain: float = 0.0
	for c in range(channels):
		var base_v: int = c * samples
		var m: float = 0.0
		for t in range(samples):
			m += float(values[base_v + t]) if base_v + t < values.size() else 0.0
		m /= float(samples)
		var v: float = 0.0
		for t in range(samples):
			var d: float = (float(values[base_v + t]) if base_v + t < values.size() else 0.0) - m
			v += d * d
		mean[c] = m
		sd[c] = sqrt(v / float(samples)) + 1e-6
		if _sd_floor.has(c):
			gain = maxf(gain, sd[c] / float(_sd_floor[c]))
			sd[c] = maxf(sd[c], float(_sd_floor[c]))
	_window_gain = 1.0 if _sd_floor.is_empty() else clampf(gain, 0.0, 1.0)


## The sparse code of one frame: APL when USE_APL, the fixed top-k otherwise.
func _sparse_code_of(rates: PackedFloat32Array) -> PackedInt32Array:
	return _apl_of(rates) if USE_APL else _top_k_of(rates)


## APL. theta solves theta = APL_GAIN * sum over KCs of max(0, r - theta):
## the left side rises with theta, the right side falls, so the fixed point is
## unique and 24 bisection steps land on it. Rates under KC_RATE_MIN never
## count, which is what keeps a still window empty instead of merely sparse.
func _apl_of(rates: PackedFloat32Array) -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()
	var peak: float = 0.0
	for p in range(_kc_out.size()):
		peak = maxf(peak, rates[_kc_out[p]])
	if peak < KC_RATE_MIN:
		return out
	var lo: float = 0.0
	var hi: float = peak
	for _i in range(APL_STEPS):
		var mid: float = 0.5 * (lo + hi)
		var drive: float = 0.0
		for p in range(_kc_out.size()):
			drive += maxf(0.0, rates[_kc_out[p]] - mid)
		if APL_GAIN * drive > mid:
			lo = mid
		else:
			hi = mid
	var theta: float = maxf(0.5 * (lo + hi), KC_RATE_MIN)
	for p in range(_kc_out.size()):
		if rates[_kc_out[p]] > theta:
			out.append(p)
	return out


func _top_k_of(rates: PackedFloat32Array) -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()
	var k_top: int = sparsity()
	var best_v: PackedFloat32Array = PackedFloat32Array()
	var best_i: PackedInt32Array = PackedInt32Array()
	best_v.resize(k_top)
	best_v.fill(-INF)
	best_i.resize(k_top)
	best_i.fill(-1)
	for p in range(_kc_out.size()):
		var r: float = rates[_kc_out[p]]
		if r < KC_RATE_MIN or r <= best_v[k_top - 1]:
			continue
		var pos: int = k_top - 1
		while pos > 0 and best_v[pos - 1] < r:
			best_v[pos] = best_v[pos - 1]
			best_i[pos] = best_i[pos - 1]
			pos -= 1
		best_v[pos] = r
		best_i[pos] = p
	for i in range(k_top):
		if best_i[i] >= 0:
			out.append(best_i[i])
	out.sort()
	return out


## THE STREAM. The window is played into the brain one sample at a time, no
## reset between samples, and the top-k code is read after each. The result is
## a BAG: {kc position -> fraction of samples it was active}, kept where that
## fraction reaches BAG_MIN_FRAC. Speed invariance comes from the taus: a
## faster gesture visits the same cells for fewer frames, a slower one for
## more, and the bag keeps the cells, not the frames.
func encode_stream(values: PackedFloat32Array) -> Dictionary:
	var bag: Dictionary = {}
	if not ready():
		return bag
	var mean: PackedFloat32Array = PackedFloat32Array()
	var sd: PackedFloat32Array = PackedFloat32Array()
	_channel_stats(values, mean, sd)
	_ref.reset()
	_ema.resize(channels)
	_ema.fill(0.0)
	var counts: Dictionary = {}
	for t in range(samples):
		_featurize_sample(values, t, mean, sd)
		_project()
		_input.fill(0.0)
		for i in range(_kc_in.size()):
			_input[_kc_in[i]] = INJECT_GAIN * _drive[i]
		var rates: PackedFloat32Array = PackedFloat32Array()
		for _f in range(FRAMES_PER_SAMPLE):
			rates = _ref.step(_input, ENCODE_DT_MS)
		for p in _sparse_code_of(rates):
			counts[p] = int(counts.get(p, 0)) + 1
	for p in counts:
		var frac: float = float(counts[p]) / float(samples)
		if frac >= BAG_MIN_FRAC:
			bag[p] = frac
	return bag


## The bag as a sorted code (keys only), for callers that want the old shape.
static func bag_code(bag: Dictionary) -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()
	for p in bag:
		out.append(int(p))
	out.sort()
	return out


## Either encoder, as a bag: the pooled code is a bag of weight 1.0.
func _encode_bag(values: PackedFloat32Array) -> Dictionary:
	if streaming:
		return encode_stream(values)
	var bag: Dictionary = {}
	for p in encode(values):
		bag[p] = 1.0
	return bag


# -- the three-factor rule ----------------------------------------------------

func _skill(skill_id: String) -> Dictionary:
	if not _skills.has(skill_id):
		var proto: PackedFloat32Array = PackedFloat32Array()
		proto.resize(channels * samples)
		proto.fill(0.0)
		_skills[skill_id] = {"w_plus": _zero_column(), "w_minus": _zero_column(),
			"yes": 0, "no": 0, "proto": proto}
	return _skills[skill_id]


func _zero_column() -> PackedFloat32Array:
	var w: PackedFloat32Array = PackedFloat32Array()
	w.resize(kc_count())
	w.fill(0.0)
	return w


func skill_ids() -> Array:
	return _skills.keys()


## {yes, no} teach counts for a skill (0/0 when unknown); for panels and logs.
func counts(skill_id: String) -> Dictionary:
	if not _skills.has(skill_id):
		return {"yes": 0, "no": 0}
	var sk: Dictionary = _skills[skill_id]
	return {"yes": int(sk["yes"]), "no": int(sk["no"])}


func has_skill(skill_id: String) -> bool:
	return _skills.has(skill_id)


## N8 step 10 -- the ONE line a 0.6B model is allowed to read about a skill:
## the last verdict, how wide the code was, the window gain and the teach
## counts, in at most 60 characters. A PURE READ: it moves no weight, encodes
## nothing, and calling it a hundred times between two identical `score()`
## calls leaves both the column and the score bit-for-bit the same.
func mb_line(skill_id: String) -> String:
	var view: Dictionary = _last_view.get(skill_id, {}) as Dictionary
	var sk: Dictionary = _skills.get(skill_id, {}) as Dictionary
	var s_txt: String = "-" if view.is_empty() else _short(float(view.get("s", 0.0)))
	var verdict: String = "none" if view.is_empty() else String(view.get("verdict", "none"))
	var bag: int = int(view.get("bag", 0))
	var gain: String = _short(float(view.get("gain", _window_gain)))
	var line: String = "[mb %s s %s %s | bag %d gain %s | yes %d no %d]" % [
		short_name(skill_id), s_txt, verdict, bag, gain,
		int(sk.get("yes", 0)), int(sk.get("no", 0))]
	return line if line.length() <= MB_LINE_MAX else line.substr(0, MB_LINE_MAX)


const MB_LINE_MAX := 60


## The short end of a skill id ("skill-shadow-wave" -> "wave"), so the line
## fits. Ids are never invented here: this is the id's own last segment.
static func short_name(skill_id: String) -> String:
	var parts: PackedStringArray = skill_id.split("-", false)
	var name: String = skill_id if parts.is_empty() else String(parts[parts.size() - 1])
	return name.substr(0, 12)


## ".38", "0", "1" -- no leading zero, no trailing zeros, like Qwen's own.
static func _short(v: float) -> String:
	var txt: String = "%.2f" % v
	while txt.ends_with("0"):
		txt = txt.substr(0, txt.length() - 1)
	if txt.ends_with("."):
		txt = txt.substr(0, txt.length() - 1)
	if txt.begins_with("0."):
		txt = txt.substr(1)
	if txt == "":
		txt = "0"
	return txt


## s = weighted mean of w over the active bag; D = 1 - s; a verdict by the
## two thresholds. `matched` is how many active KCs carry a positive weight.
## Learning is by PRESENCE (an odour is an odour however long it lasted) and
## scoring by SHARE (a cell that carried most of the window carries most of
## the verdict), which is what keeps a speed-warped gesture on the same cells.
func score(skill_id: String, values: PackedFloat32Array) -> Dictionary:
	return _score_bag(skill_id, _encode_bag(values))


## (gd3) One window scored for several skills of this contract: the window is
## encoded ONCE (the slow part) and its bag scored for each id, as score() would.
## [score dicts with "skill_id"], in the order of `skill_ids`.
func score_each(skill_ids: Array, values: PackedFloat32Array) -> Array:
	var bag: Dictionary = _encode_bag(values)
	var out: Array = []
	for id in skill_ids:
		var sc: Dictionary = _score_bag(String(id), bag)
		sc["skill_id"] = String(id)
		out.append(sc)
	return out


func _score_bag(skill_id: String, bag: Dictionary) -> Dictionary:
	var code: PackedInt32Array = bag_code(bag)
	if bag.is_empty():
		_last_view[skill_id] = {"s": 0.0, "verdict": "background", "bag": 0, "gain": _window_gain}
		# no KC reached KC_RATE_MIN: a quiet window (still phone). Nothing happened,
		# so it is background for every known skill, never "unsure".
		return {"engine": ENGINE, "s": 0.0, "D": 1.0, "verdict": "background",
			"s_plus": 0.0, "s_minus": 0.0, "raw": 0.0,
			"matched": 0, "code": code, "known": _skills.has(skill_id), "quiet": true}
	if not _skills.has(skill_id):
		_last_view[skill_id] = {"s": 0.0, "verdict": "unsure", "bag": bag.size(), "gain": _window_gain}
		return {"engine": ENGINE, "s": 0.0, "D": 1.0, "verdict": "unsure",
			"s_plus": 0.0, "s_minus": 0.0, "raw": 0.0,
			"matched": 0, "code": code, "known": false}
	var w_plus: PackedFloat32Array = _skills[skill_id]["w_plus"]
	var w_minus: PackedFloat32Array = _skills[skill_id]["w_minus"]
	var acc_plus: float = 0.0
	var acc_minus: float = 0.0
	var tot: float = 0.0
	var matched: int = 0
	for p in bag:
		var f: float = float(bag[p])
		var i: int = int(p)
		acc_plus += w_plus[i] * f
		acc_minus += w_minus[i] * f
		tot += f
		if w_plus[i] > w_minus[i]:
			matched += 1
	var inv_tot: float = 1.0 / maxf(tot, 1e-6)
	var s_plus: float = clampf(acc_plus * inv_tot, 0.0, 1.0)
	var s_minus: float = clampf(acc_minus * inv_tot, 0.0, 1.0)
	var raw: float = clampf(s_plus - s_minus, -1.0, 1.0)
	var s: float = clampf(raw, 0.0, 1.0)
	var verdict: String = "unsure"
	if s >= recognize_at:
		verdict = "recognized"
	elif s <= reject_at:
		verdict = "background"
	var sk: Dictionary = _skills[skill_id]
	if int(sk["yes"]) + int(sk["no"]) == 0:
		# untaught column: every weight is zero, so s = 0 says nothing yet.
		verdict = "unsure"
	_last_view[skill_id] = {"s": s, "verdict": verdict, "bag": bag.size(), "gain": _window_gain}
	return {"engine": ENGINE, "s": s, "D": 1.0 - s, "verdict": verdict,
		"s_plus": s_plus, "s_minus": s_minus, "raw": raw,
		"matched": matched, "code": code, "known": true}


## SCORE FIRST, THEN ABSORB (the contract's ordering rule). `label` is "yes"
## (this window IS the skill: PAM) or "no" (it is not: PPL1). Each active cell
## moves by dan * its share of the window. Returns the score taken BEFORE the
## weights moved, plus what moved.
func teach(skill_id: String, values: PackedFloat32Array, label: String, reward_gain: float = 1.0) -> Dictionary:
	if not ready():
		return {"ok": false, "error": "not_ready"}
	var sk: Dictionary = _skill(skill_id)
	var bag: Dictionary = _encode_bag(values)
	var before: Dictionary = _score_bag(skill_id, bag)
	if bag.is_empty():
		return {"ok": false, "error": "empty_code", "score": before}
	# KNOB 5 (N8 step 7): PREDICTION ERROR, not a fixed step. The DAN carries
	# reinforcement MINUS what its own MBON already predicts (Bennett,
	# Philippides & Nowotny 2021; Juergensen et al. 2024), so the step is
	# eta * (1 - s_column): the column that is being fed predicts its own
	# reinforcement. A column that already answers barely moves (self-limiting),
	# a fresh one moves a full eta. KNOB 6: YES feeds the approach column,
	# NO feeds the avoid column; neither ever pushes a weight negative.
	# KNOB 3: `reward_gain` scales THIS call's eta only (the living brain's
	# dan_drive(), mapped through FlyConnectome.reward_gain_for_dan) -- clamped
	# here too, so a caller that skips the mapping still cannot push the step
	# outside the contract's [0.25, 2.0].
	var key: String = "w_plus" if label == "yes" else "w_minus"
	var predicted: float = clampf(float(before.get("s_plus" if label == "yes" else "s_minus", 0.0)), 0.0, 1.0)
	var gain: float = clampf(reward_gain, 0.25, 2.0)
	var dan: float = eta * gain * (1.0 - predicted) * (1.0 if label == "yes" else punish_scale)
	var w: PackedFloat32Array = sk[key]
	for p in bag:
		var i: int = int(p)
		w[i] = clampf(w[i] + dan, 0.0, 1.0)
	sk[key] = w
	if label == "yes":
		sk["yes"] = int(sk["yes"]) + 1
		var n: float = float(sk["yes"])
		var proto: PackedFloat32Array = sk["proto"]
		for i in range(mini(proto.size(), values.size())):
			proto[i] = proto[i] + (values[i] - proto[i]) / n
		sk["proto"] = proto
	else:
		sk["no"] = int(sk["no"]) + 1
	_skills[skill_id] = sk
	return {"ok": true, "score": before, "dan": dan, "code": bag_code(bag),
		"yes": sk["yes"], "no": sk["no"]}


## KNOB 4 (N8 step 7): PLASTICITY BEYOND THE COLUMN. No FFB2 KC->MBON
## plasticity primitive exists on the connectome (checked: no `FFB2` and no
## `step_plastic` anywhere in `scripts/brain`) -- the column above (w_plus /
## w_minus) IS the only plastic thing today, and this hook does not touch it.
## Non-goal: the CSR pack itself is never written, on device or off. What
## this DOES do is keep a minimal per-skill delta dict, hash-gated on
## `pack_hash` so a delta never applies to cells another pack numbered
## differently, additive over calls, one float per KC index touched. `sign`
## is +1.0 (approach, PAM-like) or -1.0 (avoid, PPL1-like); `code` is the
## active KC set for this call, exactly what `bag_code(_encode_bag(...))`
## returns. Read back by `export_skill()` under key "plastic" only when
## non-empty, so a format-2 record with no `step_plastic` calls is unchanged.
func step_plastic(skill_id: String, code: PackedInt32Array, sign: float) -> void:
	if not ready() or code.is_empty():
		return
	var sk: Dictionary = _skill(skill_id)
	var plastic: Dictionary = sk.get("plastic", {})
	var step: float = PLASTIC_ETA * clampf(sign, -1.0, 1.0)
	for p in code:
		var i: int = int(p)
		plastic[i] = clampf(float(plastic.get(i, 0.0)) + step, -1.0, 1.0)
	sk["plastic"] = plastic
	sk["plastic_pack_hash"] = pack_hash
	_skills[skill_id] = sk


## Which KCs of a window's code carry weight for the skill, and which do not:
## the "why" behind a verdict, for a creature that explains an uncertain call.
func explain(skill_id: String, values: PackedFloat32Array) -> Dictionary:
	var code: PackedInt32Array = bag_code(_encode_bag(values))
	var hit: PackedInt32Array = PackedInt32Array()
	var miss: PackedInt32Array = PackedInt32Array()
	if _skills.has(skill_id):
		var w_plus: PackedFloat32Array = _skills[skill_id]["w_plus"]
		var w_minus: PackedFloat32Array = _skills[skill_id]["w_minus"]
		for p in code:
			if w_plus[p] > w_minus[p]:
				hit.append(p)
			else:
				miss.append(p)
	else:
		miss = code
	var out: Dictionary = {"code": code, "hit": hit, "miss": miss,
		"overlap": float(hit.size()) / float(maxi(1, code.size()))}
	# N10 step 8 -- WHEN did this last feel like this. Purely additive and
	# purely a read: the episodic store is somebody else's (the lesson's), the
	# column is not touched, and with no store attached the key is simply 0.
	out["last_seen"] = _last_seen(code)
	return out


## N10 step 8 -- an optional episodic store, keyed by KC code, that the lesson
## fills on every recognised window. Attaching one adds `last_seen` to
## explain(); attaching null takes it away again. It is never written here.
func attach_episodes(store: Object) -> void:
	episodes = store


## The unix ts of the nearest prior episode to this code, 0 when there is no
## store or nothing in it. Nearest by Hamming over the same KC space, so
## "feeling something similar" is what recalls the moment, not the words.
func _last_seen(code: PackedInt32Array) -> int:
	if episodes == null or not episodes.has_method("recall_code"):
		return 0
	var bits: PackedInt32Array = episodes.code_from_indices(code, kc_count())
	var rows: Array = episodes.recall_code(bits, 1)
	if rows.is_empty():
		return 0
	return int((rows[0] as Dictionary).get("t", 0))


# -- teaching others ----------------------------------------------------------

## The mean of every "yes" window: what Hexy demonstrates when asked to teach
## the skill back to a human. Empty when nothing was taught.
func teach_back(skill_id: String) -> PackedFloat32Array:
	if not _skills.has(skill_id) or int(_skills[skill_id]["yes"]) == 0:
		return PackedFloat32Array()
	return (_skills[skill_id]["proto"] as PackedFloat32Array).duplicate()


## The skill as a record another creature can absorb: only the non-zero KC
## weights, gated on the pack hash, the seed and the window contract.
func export_skill(skill_id: String) -> Dictionary:
	if not _skills.has(skill_id):
		return {}
	var sk: Dictionary = _skills[skill_id]
	var plus: Array = _sparse(sk["w_plus"])
	var minus: Array = _sparse(sk["w_minus"])
	var idx: PackedInt32Array = plus[0]
	var val: PackedFloat32Array = plus[1]
	var rec: Dictionary = {
		# FORMAT 2 (knob 6): kc_index/kc_weight are the APPROACH column, as in
		# format 1; kc_index_minus/kc_weight_minus are the avoid column. A
		# format-1 record has no avoid column and imports with w_minus = zeros.
		"version": SKILL_RECORD_VERSION,
		"format": 3,
		"engine": ENGINE,
		"skill_id": skill_id,
		"pack_hash": pack_hash,
		"seed": seed,
		"channels": channels,
		"samples": samples,
		"kc_count": kc_count(),
		"yes": int(sk["yes"]),
		"no": int(sk["no"]),
		"kc_index": idx,
		"kc_weight": val,
		"kc_index_minus": minus[0],
		"kc_weight_minus": minus[1],
	}
	if export_proto:
		rec.merge(quantize_proto(sk["proto"] as PackedFloat32Array, channels, samples))
	# KNOB 4: the step_plastic() delta dict, additive and only when non-empty
	# and still gated on THIS engine's current pack_hash -- a delta recorded
	# under a since-swapped pack never rides along.
	var plastic: Dictionary = sk.get("plastic", {})
	if not plastic.is_empty() and String(sk.get("plastic_pack_hash", "")) == pack_hash:
		rec["plastic"] = plastic
	return rec


## The prototype window as one byte per sample. Each CHANNEL gets its own
## offset (its minimum) and scale (its range / 255), because a window mixes
## m/s2 with rad/s and a single global scale would flatten the quiet rows.
## The bytes travel base64: a JSON array of 704 numbers costs ~2.8 KB, the
## same bytes in base64 cost 940 chars, and the ceiling is 4 KB for the whole
## record. A flat channel gets scale 0 and decodes back to its offset exactly.
static func quantize_proto(proto: PackedFloat32Array, c: int, t: int) -> Dictionary:
	var scale: PackedFloat32Array = PackedFloat32Array()
	var offset: PackedFloat32Array = PackedFloat32Array()
	var bytes: PackedByteArray = PackedByteArray()
	if c <= 0 or t <= 0 or proto.size() != c * t:
		return {"proto_q": "", "proto_scale": scale, "proto_offset": offset}
	bytes.resize(c * t)
	for ch in range(c):
		var lo: float = proto[ch * t]
		var hi: float = lo
		for i in range(t):
			var v: float = proto[ch * t + i]
			lo = minf(lo, v)
			hi = maxf(hi, v)
		var sc: float = (hi - lo) / PROTO_LEVELS
		offset.append(lo)
		scale.append(sc)
		for i in range(t):
			var q: int = 0
			if sc > 0.0:
				q = int(round((proto[ch * t + i] - lo) / sc))
			bytes[ch * t + i] = clampi(q, 0, 255)
	return {"proto_q": Marshalls.raw_to_base64(bytes),
		"proto_scale": scale, "proto_offset": offset}


## The inverse: value = offset[channel] + byte * scale[channel]. Empty when the
## record carries no quantised window or its shape is not this contract.
static func dequantize_proto(rec: Dictionary, c: int, t: int) -> PackedFloat32Array:
	var out: PackedFloat32Array = PackedFloat32Array()
	var b64: String = String(rec.get("proto_q", ""))
	if b64 == "" or c <= 0 or t <= 0:
		return out
	var bytes: PackedByteArray = Marshalls.base64_to_raw(b64)
	var scale: Variant = rec.get("proto_scale", [])
	var offset: Variant = rec.get("proto_offset", [])
	if bytes.size() != c * t or scale.size() != c or offset.size() != c:
		return out
	out.resize(c * t)
	for ch in range(c):
		var sc: float = float(scale[ch])
		var off: float = float(offset[ch])
		for i in range(t):
			out[ch * t + i] = off + float(bytes[ch * t + i]) * sc
	return out


## Absorb a record made by `export_skill` on a creature running the same pack.
## Refuses (with why) when the code space would not mean the same thing here.
func import_skill(rec: Dictionary) -> Dictionary:
	if not ready():
		return {"ok": false, "error": "not_ready"}
	if String(rec.get("engine", "")) != ENGINE:
		return {"ok": false, "error": "engine_mismatch"}
	if not SKILL_RECORD_VERSIONS.has(String(rec.get("version", ""))):
		return {"ok": false, "error": "version_unsupported"}
	if String(rec.get("pack_hash", "")) != pack_hash:
		return {"ok": false, "error": "pack_hash_mismatch"}
	if int(rec.get("seed", -1)) != seed or int(rec.get("channels", 0)) != channels \
			or int(rec.get("samples", 0)) != samples:
		return {"ok": false, "error": "contract_mismatch"}
	if int(rec.get("kc_count", 0)) != kc_count():
		return {"ok": false, "error": "kc_count_mismatch"}
	var skill_id: String = String(rec.get("skill_id", ""))
	if skill_id.is_empty():
		return {"ok": false, "error": "no_skill_id"}
	var sk: Dictionary = _skill(skill_id)
	var idx: Variant = rec.get("kc_index", PackedInt32Array())
	var val: Variant = rec.get("kc_weight", PackedFloat32Array())
	sk["w_plus"] = _column_from(idx, val)
	# A format-1 record (pre knob 6) carries no avoid column: it imports as zeros.
	sk["w_minus"] = _column_from(rec.get("kc_index_minus", PackedInt32Array()),
		rec.get("kc_weight_minus", PackedFloat32Array()))
	sk["yes"] = int(rec.get("yes", 0))
	sk["no"] = int(rec.get("no", 0))
	# FORMAT 3 carries the prototype quantised (`proto_q`); formats 1 and 2
	# carry it as plain floats. A record with neither (export_proto off) leaves
	# the pupil's own prototype alone -- it imports a column, not a lie.
	var decoded: PackedFloat32Array = dequantize_proto(rec, channels, samples)
	if decoded.size() == channels * samples:
		sk["proto"] = decoded
	else:
		var proto: Variant = rec.get("proto", PackedFloat32Array())
		if proto != null and proto.size() == channels * samples:
			var pp: PackedFloat32Array = PackedFloat32Array()
			pp.resize(proto.size())
			for i in range(proto.size()):
				pp[i] = float(proto[i])
			sk["proto"] = pp
	_skills[skill_id] = sk
	return {"ok": true, "skill_id": skill_id, "nonzero": idx.size(),
		"format": int(rec.get("format", 1))}


## The non-zero entries of a column, as [index, weight].
func _sparse(w: PackedFloat32Array) -> Array:
	var idx: PackedInt32Array = PackedInt32Array()
	var val: PackedFloat32Array = PackedFloat32Array()
	for p in range(w.size()):
		if w[p] != 0.0:
			idx.append(p)
			val.append(w[p])
	return [idx, val]


## A full KC column rebuilt from a sparse record pair.
func _column_from(idx: Variant, val: Variant) -> PackedFloat32Array:
	var w: PackedFloat32Array = _zero_column()
	if idx == null or val == null:
		return w
	for i in range(mini(idx.size(), val.size())):
		var p: int = int(idx[i])
		if p >= 0 and p < w.size():
			w[p] = clampf(float(val[i]), 0.0, 1.0)
	return w


func forget(skill_id: String) -> void:
	_skills.erase(skill_id)


func state() -> Dictionary:
	var out: Dictionary = {}
	for id in _skills:
		out[id] = {"yes": int(_skills[id]["yes"]), "no": int(_skills[id]["no"])}
	return {"engine": ENGINE, "pack_hash": pack_hash, "seed": seed, "streaming": streaming,
		"channels": channels, "samples": samples, "kc_count": kc_count(), "skills": out}
