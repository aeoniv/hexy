extends RefCounted
## THE JOURNAL FACADE the ring calls: remember. Every tick is returned as a
## plain `tick` row (never written) and MINTS NOTHING -- whatever the sample
## carries, `acts` included. What counts as "an act an add-on sensed"
## (contracts economy.mint, acceptance AC-ECO1: a typed act mints nothing) is
## the owner's rule, decided in the economy work; remember() still mints
## nothing (a tick is not an act).
##
## (s7) Journal.sign(act) -- contracts.json Journal.sign(event) -> receipt;
## sequences.mmd Receipt: "add-on senses a real act on line k -> mint
## receipt = event DAG node". THE ONE DURABLE LOCAL COMPLETION ROUTE (design
## review C05): the shell qualifies a sensed act, sign() commits it (a stable
## completion_id, the restoration it carries, its DAG parents) BEFORE anything
## is fed; the shell applies the restoration once and mark_applied() records
## that. Refused, with the reason, unless the act was SENSED: kind "sensed",
## a named add-on, a line 1..6, a frame (the gauge) and a completion_id. A
## typed act, a tap, a prompt or a timer is never kind "sensed" (AC-ECO1).
## A completion_id already in the journal is not minted again: sign() hands
## back the committed row with duplicate = true, and the caller feeds nothing
## (replay-safe, deduped). A row that did not reach the disk is not a
## receipt (ok false, "receipt_write_failed") and nothing may be fed for it.
## PARENTS: the newest receipt's event_id (a chain -- every receipt has at
## most one parent, the one before it; [] for the first).

const SafeWrite = preload("res://scripts/logic/journal/safe_write.gd")

var receipts: Object = null


func _init(p_receipts: Object = null) -> void:
	receipts = p_receipts


func sign(act: Dictionary) -> Dictionary:
	if receipts == null:
		return {"ok": false, "reason": "no journal store"}
	if String(act.get("kind", "")) != "sensed":
		return {"ok": false, "reason": "a receipt mints only on an act an add-on sensed (kind '%s')" % String(act.get("kind", ""))}
	var cid: String = String(act.get("completion_id", ""))
	if cid == "":
		return {"ok": false, "reason": "no completion_id: a receipt needs a stable identity"}
	if String(act.get("addon", "")).strip_edges() == "":
		return {"ok": false, "reason": "no add-on named: nothing sensed the act"}
	var line: int = int(act.get("line", 0))
	if line < 1 or line > 6:
		return {"ok": false, "reason": "no such line: %d" % line}
	if not (act.get("frame") is Dictionary):
		return {"ok": false, "reason": "no frame: every value carries its place, time and body"}
	var had: Dictionary = find(cid)
	if not had.is_empty():
		var dup: Dictionary = had.duplicate(true)
		dup["ok"] = true
		dup["duplicate"] = true
		return dup
	var parents: Array = []
	if not receipts.records.is_empty():
		parents.append(String((receipts.records[receipts.records.size() - 1] as Dictionary).get("event_id", "")))
	var row: Dictionary = act.duplicate(true)
	row["parents"] = parents
	row["applied"] = false
	var saved: Dictionary = receipts.append(row)
	if not bool(saved.get("durable", false)):
		return {"ok": false, "reason": "receipt_write_failed"}
	saved["ok"] = true
	saved["duplicate"] = false
	return saved


## The committed row with this completion_id, or {}.
func find(completion_id: String) -> Dictionary:
	if receipts == null:
		return {}
	for r in receipts.records:
		if String((r as Dictionary).get("completion_id", "")) == completion_id:
			return r as Dictionary
	return {}


## The restoration of `completion_id` was applied: written on the row, once.
func mark_applied(completion_id: String, at_ms: int) -> bool:
	var r: Dictionary = find(completion_id)
	if r.is_empty() or bool(r.get("applied", false)):
		return false
	r["applied"] = true
	r["applied_at_ms"] = at_ms
	if SafeWrite.write_json(receipts.path, receipts.records):
		return true
	r["applied"] = false  # not on disk: not applied as far as anyone can read
	r.erase("applied_at_ms")
	return false


## Committed rows whose restoration was never applied (a crash between the
## commit and the feed), oldest first.
func pending() -> Array:
	var out: Array = []
	if receipts == null:
		return out
	for r in receipts.records:
		if (r as Dictionary).has("restore") and not bool((r as Dictionary).get("applied", false)):
			out.append(r)
	return out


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
