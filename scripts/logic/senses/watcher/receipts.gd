class_name WatcherReceipts
extends RefCounted

## Receipt records and legal status changes (watcher-contracts.md v2,
## "Receipt"). Pure: no Time.*, no engine access.


static func requested(id: String, event_id: String, action_id: String, door: String,
		provenance: String, session_id: String, now_mono: float) -> Dictionary:
	return {
		"version": WatcherContracts.V_RECEIPT,
		"id": id,
		"event_id": event_id,
		"action_id": action_id,
		"door": door,
		"provenance": provenance,
		"session_id": session_id,
		"requested_ts_mono": now_mono,
		"executed_ts_mono": null,
		"status": "requested",
		"reason": "",
	}


static func executed(r: Dictionary, now_mono: float) -> Dictionary:
	var out: Dictionary = (r as Dictionary).duplicate(true)
	out["status"] = "executed"
	out["executed_ts_mono"] = now_mono
	out["reason"] = ""
	return out


static func failed(r: Dictionary, reason: String) -> Dictionary:
	var out: Dictionary = (r as Dictionary).duplicate(true)
	out["status"] = "failed"
	out["executed_ts_mono"] = null
	out["reason"] = reason
	return out


static func cancelled(r: Dictionary, reason: String) -> Dictionary:
	var out: Dictionary = (r as Dictionary).duplicate(true)
	out["status"] = "cancelled"
	out["executed_ts_mono"] = null
	out["reason"] = reason
	return out
