class_name ActionReceipts
extends RefCounted

const SafeWrite := preload("res://scripts/logic/journal/safe_write.gd")

const DEFAULT_PATH := "user://receipts.json"
const CAPACITY := 500
var path: String
var records: Array[Dictionary] = []

func _init(storage_path: String = DEFAULT_PATH) -> void:
	path = storage_path

func load_records() -> bool:
	records.clear()
	if not FileAccess.file_exists(path) and not FileAccess.file_exists("%s.bak" % path):
		return true
	var loaded := SafeWrite.read_json(path)
	if not bool(loaded.get("ok", false)):
		return false
	var value: Variant = loaded["value"]
	if not value is Array:
		return false
	for item in value:
		if item is Dictionary:
			records.append(item)
	while records.size() > CAPACITY:
		records.pop_front()
	return true

## AC-ECO1: A RECEIPT REQUIRES A SENSED ACT. A row must name the act it
## answers -- the tapped card (`card_id`) or a sensed event (`event_id`).
## One that names neither is refused: not stored, not written, returned with
## durable=false and reason "no_sensed_act". Every frozen caller (glass/app.gd)
## appends only rows carrying a card_id, so for them nothing changes; a clock
## tick (scripts/logic/journal/journal.gd `remember`) names neither and so
## can never mint here.
static func names_sensed_act(receipt: Dictionary) -> bool:
	return String(receipt.get("card_id", "")) != "" or String(receipt.get("event_id", "")) != ""


func append(receipt: Dictionary) -> Dictionary:
	var row := receipt.duplicate(true)
	if not names_sensed_act(row):
		row["durable"] = false
		row["reason"] = "no_sensed_act"
		return row
	var crypto := Crypto.new()
	if String(row.get("request_id", "")) == "":
		row["request_id"] = crypto.generate_random_bytes(16).hex_encode()
	row["owner_event_id"] = String(row.get("event_id", ""))
	row["event_id"] = crypto.generate_random_bytes(16).hex_encode()
	row["at"] = int(Time.get_unix_time_from_system() * 1000.0)
	row["card_id"] = String(row.get("card_id", ""))
	row["skill_id"] = String(row.get("skill_id", ""))
	row["peer_id"] = String(row.get("peer_id", ""))
	records.append(row)
	while records.size() > CAPACITY:
		records.pop_front()
	if not SafeWrite.write_json(path, records):
		records.pop_back()
		row["durable"] = false
		row["reason"] = "receipt_write_failed"
		return row
	row["durable"] = true
	return row
