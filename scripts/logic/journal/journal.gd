extends RefCounted
## THE JOURNAL FACADE the ring calls: remember. Every tick is returned as a
## plain `tick` row (never written) and MINTS NOTHING -- whatever the sample
## carries, `acts` included. What counts as "an act an add-on sensed"
## (contracts economy.mint, acceptance AC-ECO1: a typed act mints nothing) is
## the owner's rule, decided in the economy work; until it exists no receipt
## is minted here. The handed-in ActionReceipts (receipts.gd) is held for
## that step and is never appended to from here.

var receipts: Object = null


func _init(p_receipts: Object = null) -> void:
	receipts = p_receipts


func remember(sample: Dictionary, judgement: Dictionary, voice: Dictionary, mesh: Dictionary) -> Dictionary:
	return {
		"kind": "tick",
		"source": sample.get("clock", {}).get("source"),
		"time_ms": sample.get("time_ms"),
		"H": judgement.get("H"),
		"X": judgement.get("X"),
		"d": judgement.get("d"),
		"line": voice.get("line"),
		"voice_available": voice.get("available"),
		"mesh_available": mesh.get("available"),
		"minted": false,
	}
