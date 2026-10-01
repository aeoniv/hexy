extends SceneTree
## AC-ECO1, A RECEIPT REQUIRES A SENSED ACT (this repo's own test).
##
## ActionReceipts.append refuses a row that names no act -- neither the tapped
## card (card_id) nor a sensed event (event_id): nothing is stored and nothing
## is written. The ring's clock receipt (Journal.remember) is such a row, so a
## tick can never mint, here or in the ring.

const R := preload("res://scripts/logic/journal/receipts.gd")
const Journal := preload("res://scripts/logic/journal/journal.gd")
const Senses := preload("res://scripts/logic/senses/senses.gd")

var failed: bool = false


func _initialize() -> void:
	var path: String = "user://test_receipt_needs_act_%d.json" % Time.get_ticks_usec()
	var receipts := R.new(path)

	var bare: Dictionary = receipts.append({"type": "line", "state": "requested"})
	check(not bool(bare.get("durable", true)) and String(bare.get("reason", "")) == "no_sensed_act",
		"a row naming no act is refused (durable=false, reason no_sensed_act)")
	check(receipts.records.is_empty() and not FileAccess.file_exists(path),
		"and nothing is stored or written for it")
	check(not bare.has("event_id") and not bare.has("at"), "and it is not stamped as a minted receipt")

	var now_ms: int = Time.get_ticks_msec()
	var sample: Dictionary = Senses.new().sample(now_ms)
	var tick: Dictionary = Journal.new().remember(sample, {}, {}, {})
	check(tick.get("minted") == false, "the ring's clock receipt mints nothing")
	var tick_row: Dictionary = receipts.append(tick)
	check(not bool(tick_row.get("durable", true)) and receipts.records.is_empty(),
		"and handed to ActionReceipts it is refused too")

	var tapped: Dictionary = receipts.append({"type": "line", "card_id": "card-1", "state": "requested"})
	check(bool(tapped.get("durable", false)) and receipts.records.size() == 1,
		"a tapped card's row mints and is durable")
	var sensed: Dictionary = receipts.append({"type": "peer", "event_id": "wmn-pair-1", "state": "observed"})
	check(bool(sensed.get("durable", false)) and receipts.records.size() == 2
		and String(sensed.get("owner_event_id", "")) == "wmn-pair-1",
		"a sensed event's row mints and keeps its owner event id")

	var reload := R.new(path)
	check(reload.load_records() and reload.records.size() == 2, "only the two act rows are on disk")

	for p: String in [path, path + ".bak", path + ".tmp"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
