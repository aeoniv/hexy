class_name FlyConnectomeRef
extends RefCounted

## N7 -- THE REFERENCE STEP. A leaky rate network over CSR weights, in pure
## GDScript, and the twin of the native C++ `ffbrain_step`.
##
## This file exists so the editor, the headless test runner and every desktop
## build get the SAME ANSWER the phone's native op gives, to the bit. It is not
## a sketch of the native op and it is not "close enough": it is the same five
## lines in the same order, and `tests/test_connectome_fixture.gd` holds it to a
## checked-in golden vector on exact equality.
##
## THE CONTRACT, and nothing here may be reordered:
##
##     pass 1: for j: r[j] = max(0, v[j])
##     pass 2: for j: i = bias[j] + input[j]                (0 when j >= |input|)
##                    for k in indptr[j] .. indptr[j+1]-1:
##                        i += data[k] * r[indices[k]]      (k ASCENDING)
##                    v[j] = v[j] + (dt_ms / tau_ms[j]) * (-v[j] + i)
##                    v[j] = clamp(v[j], -8, 8)
##             rates() = max(0, v) after the update
##
## The native twin is compiled with `-ffp-contract=off`, single threaded, with
## no reassociation: every intermediate there is a 32-bit float. GDScript's own
## floats are 64-bit, so a literal transcription would carry extra precision
## through the accumulation and drift away from the phone by the hundredth
## frame.
##
## SO EVERY INTERMEDIATE IS PARKED IN A PackedFloat32Array AND READ BACK. That
## is the whole trick, and it is why `_s` exists: writing a double into a
## PackedFloat32Array slot rounds it to float32, and reading the slot back gives
## that rounded value. One slot per intermediate, one round-trip per arithmetic
## operation the C++ performs -- the product, the accumulation, the leak
## coefficient, the difference, the scaled difference and the new potential.
## Slower than the naive loop, and the point is not speed: it is that the two
## implementations agree.
##
## v, r, data, tau_ms and bias are PackedFloat32Array for the same reason: the
## stored state must be float32 between frames, not merely at load.

const MAGIC := "FFB1"
const V_CLAMP := 8.0
const DEFAULT_TAU_MS := 20.0

var n: int = 0
var nnz: int = 0
var dt_ms_default: float = 16.0

var indptr: PackedInt32Array = PackedInt32Array()
var indices: PackedInt32Array = PackedInt32Array()
var data: PackedFloat32Array = PackedFloat32Array()
var tau_ms: PackedFloat32Array = PackedFloat32Array()
var bias: PackedFloat32Array = PackedFloat32Array()
var mod_class: PackedByteArray = PackedByteArray()

## THE STATE. Float32 between frames, not only at load.
var v: PackedFloat32Array = PackedFloat32Array()
var r: PackedFloat32Array = PackedFloat32Array()

## THE ROUNDING SCRATCH. Six slots, one per intermediate the C++ holds in a
## float register. Never read outside step().
var _s: PackedFloat32Array = PackedFloat32Array()

var loaded: bool = false
var load_error: String = ""


func _init() -> void:
	_s.resize(4)
	_s.fill(0.0)


## Build from the fixture schema: n, dt_ms, indptr, indices, data, tau_ms,
## bias, mod_class. Anything missing gets the documented default. Returns true
## when the net is steppable.
func load_from_dict(d: Dictionary) -> bool:
	loaded = false
	load_error = ""
	n = int(d.get("n", 0))
	if n <= 0:
		load_error = "n<=0"
		return false
	dt_ms_default = float(d.get("dt_ms", 16.0))
	indptr = _ints(d.get("indptr", []))
	indices = _ints(d.get("indices", []))
	data = _f32(d.get("data", []))
	tau_ms = _f32(d.get("tau_ms", []))
	bias = _f32(d.get("bias", []))
	mod_class = _bytes(d.get("mod_class", []), n)
	return _finish()


## Build from a pack directory: `weights.csr` (the FFB1 binary) plus, when it is
## there, `config.json` for dt_ms. Returns true when the net is steppable;
## `load_error` says why not when it is false.
func load_from_pack(dir_path: String) -> bool:
	loaded = false
	load_error = ""
	var csr_path: String = dir_path.path_join("weights.csr")
	var f := FileAccess.open(csr_path, FileAccess.READ)
	if f == null:
		load_error = "no weights.csr at %s" % csr_path
		return false
	var buf: PackedByteArray = f.get_buffer(f.get_length())
	f.close()
	if not _parse_csr(buf):
		return false
	dt_ms_default = 16.0
	var cfg_path: String = dir_path.path_join("config.json")
	if FileAccess.file_exists(cfg_path):
		var cf := FileAccess.open(cfg_path, FileAccess.READ)
		if cf != null:
			var parsed: Variant = JSON.parse_string(cf.get_as_text())
			cf.close()
			if typeof(parsed) == TYPE_DICTIONARY:
				dt_ms_default = float((parsed as Dictionary).get("dt_ms", 16.0))
	return _finish()


## THE FFB1 LAYOUT, little-endian throughout:
##   char[4] "FFB1" | int32 n | int32 nnz
##   int32 indptr[n+1] | int32 indices[nnz] | float32 data[nnz]
##   float32 tau_ms[n] | float32 bias[n] | uint8 mod_class[n]
func _parse_csr(buf: PackedByteArray) -> bool:
	if buf.size() < 12:
		load_error = "weights.csr is too short (%d bytes)" % buf.size()
		return false
	if buf.slice(0, 4).get_string_from_ascii() != MAGIC:
		load_error = "bad magic (expected %s)" % MAGIC
		return false
	n = buf.decode_s32(4)
	nnz = buf.decode_s32(8)
	if n <= 0 or nnz < 0:
		load_error = "bad header n=%d nnz=%d" % [n, nnz]
		return false
	var need: int = 12 + 4 * (n + 1) + 4 * nnz + 4 * nnz + 4 * n + 4 * n + n
	if buf.size() < need:
		load_error = "weights.csr is %d bytes, needs %d" % [buf.size(), need]
		return false
	var o: int = 12
	indptr = buf.slice(o, o + 4 * (n + 1)).to_int32_array()
	o += 4 * (n + 1)
	indices = buf.slice(o, o + 4 * nnz).to_int32_array()
	o += 4 * nnz
	data = buf.slice(o, o + 4 * nnz).to_float32_array()
	o += 4 * nnz
	tau_ms = buf.slice(o, o + 4 * n).to_float32_array()
	o += 4 * n
	bias = buf.slice(o, o + 4 * n).to_float32_array()
	o += 4 * n
	mod_class = buf.slice(o, o + n)
	return true


func _finish() -> bool:
	nnz = data.size()
	if indptr.size() != n + 1:
		load_error = "indptr is %d long, needs %d" % [indptr.size(), n + 1]
		return false
	if indices.size() != nnz:
		load_error = "indices/data length mismatch (%d vs %d)" % [indices.size(), nnz]
		return false
	if tau_ms.size() != n:
		tau_ms.resize(n)
		tau_ms.fill(DEFAULT_TAU_MS)
	for j in range(n):
		if tau_ms[j] <= 0.0:
			tau_ms[j] = DEFAULT_TAU_MS
	if bias.size() != n:
		bias.resize(n)
		bias.fill(0.0)
	if mod_class.size() != n:
		mod_class.resize(n)
		mod_class.fill(0)
	v.resize(n)
	v.fill(0.0)
	r.resize(n)
	r.fill(0.0)
	loaded = true
	return true


## ONE STEP. `input` is an additive current per neuron; shorter than n is fine
## and the tail is simply zero. Returns the rates AFTER the update, which is the
## same array `rates()` would give.
func step(input: PackedFloat32Array, dt_ms: float) -> PackedFloat32Array:
	if not loaded:
		return PackedFloat32Array()
	var count: int = n
	var in_n: int = mini(input.size(), count)

	# pass 1 -- the rates every row will read, frozen before any row updates.
	for j in range(count):
		r[j] = maxf(0.0, v[j])

	# The timestep itself is a float in the native op, so round it once here
	# rather than carrying a double into every division below.
	_s[3] = dt_ms
	var dt: float = _s[3]

	# pass 2 -- one row at a time, k ascending, every intermediate float32.
	for j in range(count):
		# i = bias[j] + input[j]
		_s[0] = bias[j] + (input[j] if j < in_n else 0.0)
		var k_end: int = indptr[j + 1]
		for k in range(indptr[j], k_end):
			# i += data[k] * r[indices[k]]  -- product first, then the sum,
			# each rounded, which is what -ffp-contract=off guarantees.
			_s[1] = data[k] * r[indices[k]]
			_s[0] = _s[0] + _s[1]
		# v[j] += (dt_ms / tau_ms[j]) * (-v[j] + i)
		_s[2] = dt / tau_ms[j]
		_s[0] = -v[j] + _s[0]
		_s[0] = _s[2] * _s[0]
		_s[0] = v[j] + _s[0]
		v[j] = clampf(_s[0], -V_CLAMP, V_CLAMP)

	return rates()


## max(0, v), as a fresh array so a caller cannot write the state back.
func rates() -> PackedFloat32Array:
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	for j in range(n):
		out[j] = maxf(0.0, v[j])
	return out


func reset() -> void:
	v.fill(0.0)
	r.fill(0.0)


# -- loaders' small change ----------------------------------------------------

static func _ints(src: Variant) -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()
	if typeof(src) == TYPE_PACKED_INT32_ARRAY:
		return (src as PackedInt32Array).duplicate()
	if typeof(src) in [TYPE_ARRAY, TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_FLOAT64_ARRAY]:
		out.resize(src.size())
		for i in range(src.size()):
			out[i] = int(src[i])
	return out


static func _f32(src: Variant) -> PackedFloat32Array:
	var out: PackedFloat32Array = PackedFloat32Array()
	if typeof(src) == TYPE_PACKED_FLOAT32_ARRAY:
		return (src as PackedFloat32Array).duplicate()
	if typeof(src) in [TYPE_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_INT32_ARRAY]:
		out.resize(src.size())
		for i in range(src.size()):
			out[i] = float(src[i])
	return out


static func _bytes(src: Variant, want: int) -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	out.resize(want)
	out.fill(0)
	if typeof(src) in [TYPE_ARRAY, TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY]:
		for i in range(mini(want, src.size())):
			out[i] = int(src[i]) & 0xFF
	return out
