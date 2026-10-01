extends RefCounted
## THE JOURNAL FACADE the ring calls: remember. Every tick is recorded as a
## plain `tick` row (returned, never written) and MINTS NOTHING. A receipt
## (contracts economy.mint: "a receipt mints only on an act an add-on
## sensed") is signed only for each entry of `sample.acts` that carries a
## named `source` -- through the handed-in ActionReceipts (receipts.gd,
## Journal.sign = append). Senses.sample() carries no `acts` today (no add-on
## produces one yet), so on every build a tick alone mints nothing.

var receipts: Object = null


func _init(p_receipts: Object = null) -> void:
	receipts = p_receipts


func remember(sample: Dictionary, judgement: Dictionary, voice: Dictionary, mesh: Dictionary) -> Dictionary:
	var signed: Array = []
	for raw in sample.get("acts", []):
		if not (raw is Dictionary):
			continue
		var act: Dictionary = raw
		if String(act.get("source", "")).strip_edges() == "" or receipts == null:
			continue
		var row: Dictionary = act.duplicate(true)
		row["kind"] = "act"
		row["time_ms"] = sample.get("time_ms")
		row["X"] = judgement.get("X")
		row["H"] = judgement.get("H")
		signed.append(receipts.call("append", row))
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
		"minted": not signed.is_empty(),
		"receipts": signed,
	}
