extends RefCounted
## (lg1) THE CONDUCTANCE MATRIX, restored from the retired character
## (D:/GitHub/hexy scripts/brain/fly_conductance.gd, read by character.gd 234
## and 358). Six neuromodulatory clusters coupled by signed synaptic weights,
## W[target][source], excitatory > 0, inhibitory < 0. Pure arithmetic, no clock.
##
## In the port the six lines are the line cells' levels (B4: lines read cells),
## seat i of Lines.TABLE: reward (DA), seeking (NPF), arousal (OA), calm
## (5-HT/GABA), heading (ACh), company (fru). The retired seats body, food,
## breath, rest, focus, connection are the same six clusters in the same order.
## An absent level (null) stays absent: the coupling never invents a cell.

const CHANNELS: int = 6

const SYNAPSE_WEIGHTS: Array = [
	[-0.05, -0.15,  0.25, -0.30,  0.10,  0.08],
	[-0.20, -0.02, -0.25,  0.15, -0.05,  0.05],
	[ 0.15, -0.10, -0.05, -0.45,  0.20,  0.05],
	[ 0.10,  0.10, -0.50, -0.02, -0.15, -0.05],
	[ 0.10, -0.20,  0.20, -0.25, -0.05,  0.15],
	[-0.10, -0.15,  0.05,  0.10,  0.15, -0.02],
]


## One Euler step of the coupling, as the original: dt capped at 60 s, scaled
## by 0.02, activation centred on the 0.5 set point, result in [0, 1]. A null
## level is absent: its row is null and it drives no other row.
static func step_coupling(levels: Array, dt_sec: float) -> Array:
	var out: Array = []
	var safe_dt: float = minf(maxf(dt_sec, 0.0), 60.0) * 0.02
	for target in range(CHANNELS):
		var here: Variant = levels[target] if target < levels.size() else null
		if not (here is float or here is int):
			out.append(null)
			continue
		var net: float = 0.0
		var row: Array = SYNAPSE_WEIGHTS[target]
		for source in range(CHANNELS):
			var v: Variant = levels[source] if source < levels.size() else null
			if v is float or v is int:
				net += float(row[source]) * (float(v) - 0.5)
		out.append(clampf(float(here) + net * safe_dt, 0.0, 1.0))
	return out


## Line bias in [-1, 1]: yang above the 0.5 set point, yin below. NAN where a
## level is absent (the caller's existing convention for a missing line).
static func to_q6_bias(levels: Array) -> PackedFloat64Array:
	var bias: PackedFloat64Array = PackedFloat64Array()
	for i in range(CHANNELS):
		var v: Variant = levels[i] if i < levels.size() else null
		bias.append(clampf((float(v) - 0.5) * 2.0, -1.0, 1.0) if (v is float or v is int) else NAN)
	return bias
