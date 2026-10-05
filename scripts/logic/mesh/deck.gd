class_name Deck
extends RefCounted

## Port of D:/GitHub/ix64-hexy/scripts/voice/rave_deck.gd lines 26 to 36 and 79 to 85
## and scripts/net/chirp_sync.gd lines 126, 136, 491 to 494 and 591.

const RAVE_LEAD_MS := 3000
const RAVE_SLACK_MS := 2000
const PAUSE_LEAD_MS := 500

const RATE_MAX_PPM := 200.0

static func placement(now_ms: int, instant_ms: int, length_ms: int, drift_ppm: float) -> Dictionary:
	var rate := 1.0
	if not is_nan(drift_ppm) and absf(drift_ppm) <= RATE_MAX_PPM:
		rate = 1.0 + drift_ppm * 1e-6

	var diff_ms := now_ms - instant_ms
	if diff_ms < 0:
		return {"action": "wait", "wait_ms": -diff_ms, "seek_ms": 0, "rate": rate}
	elif diff_ms < length_ms:
		return {"action": "seek", "wait_ms": 0, "seek_ms": diff_ms, "rate": rate}
	else:
		return {"action": "stop", "wait_ms": 0, "seek_ms": 0, "rate": rate}

static func pause_flip_ms(now_ms: int) -> int:
	return now_ms + PAUSE_LEAD_MS
