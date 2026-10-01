class_name WatcherFeatures
extends RefCounted

## Normalization, distance and score (watcher-contracts.md v2, "Feature and
## detector specification"). Pure: no Time.*, no engine access.

const STD_CLAMP_EPS := 1e-6


## examples: Array of {"features": PackedFloat32Array} or plain
## PackedFloat32Array entries. Returns {"mean": PackedFloat32Array, "std": PackedFloat32Array}.
static func fit_norm(examples: Array) -> Dictionary:
	if examples.is_empty():
		return {"mean": PackedFloat32Array(), "std": PackedFloat32Array()}
	var rows: Array = []
	for e in examples:
		rows.append(e["features"] if typeof(e) == TYPE_DICTIONARY else e)
	var dim: int = (rows[0] as PackedFloat32Array).size()
	var mean := PackedFloat32Array()
	mean.resize(dim)
	for row in rows:
		for i in dim:
			mean[i] += (row as PackedFloat32Array)[i]
	for i in dim:
		mean[i] /= float(rows.size())
	var std := PackedFloat32Array()
	std.resize(dim)
	for row in rows:
		for i in dim:
			var d: float = (row as PackedFloat32Array)[i] - mean[i]
			std[i] += d * d
	for i in dim:
		var variance: float = std[i] / float(rows.size())
		var s: float = sqrt(variance)
		std[i] = 1.0 if s < STD_CLAMP_EPS else s
	return {"mean": mean, "std": std}


static func normalize(x: PackedFloat32Array, mean: PackedFloat32Array, std: PackedFloat32Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(x.size())
	for i in x.size():
		var s: float = std[i] if i < std.size() else 1.0
		var m: float = mean[i] if i < mean.size() else 0.0
		out[i] = (x[i] - m) / (1.0 if absf(s) < STD_CLAMP_EPS else s)
	return out


static func distance(a: PackedFloat32Array, b: PackedFloat32Array) -> float:
	# Mismatched sizes mean corrupt/misaligned data; fail safe with INF
	# instead of silently comparing a truncated prefix (matches
	# WatcherDetectorV3's _distance size guard).
	if a.size() != b.size():
		return INF
	var acc: float = 0.0
	for i in a.size():
		var d: float = a[i] - b[i]
		acc += d * d
	return sqrt(acc)


static func score(d: float) -> float:
	return 1.0 / (1.0 + maxf(0.0, d))
