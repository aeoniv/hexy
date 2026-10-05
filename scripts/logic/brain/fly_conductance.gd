class_name FlyConductance
extends RefCounted
## A coordinate conversion only. The hand-authored coupling was removed (D26).
const CHANNELS: int = 6

static func to_q6_bias(needs: PackedFloat64Array) -> PackedFloat64Array:
	assert(needs.size() == CHANNELS)
	var bias := PackedFloat64Array()
	bias.resize(CHANNELS)
	for i in range(CHANNELS):
		bias[i] = clampf((needs[i] - 0.5) * 2.0, -1.0, 1.0)
	return bias
