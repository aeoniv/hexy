extends RefCounted
## THE VOICE FACADE the ring calls: speak. The runtime (Mnn) is HANDED IN by
## the shell; the façade only asks it whether a model is on this device.
##   no runtime / Mnn.available() false -> the fixed line NO_VOICE, no card
##     (contracts absent.card), and `why` says which gate failed.
##   a model present -> available true, card null, line null: the per-tick
##     card entry Cards.word(type, tuple) is NEW in the contracts and not
##     built yet, so no card is raised and nothing is said in its place.

const NO_VOICE: String = "Hexy · no voice yet — download the pack"

var mnn: Object = null


func _init(p_mnn: Object = null) -> void:
	mnn = p_mnn


func speak(_judgement: Dictionary) -> Dictionary:
	if mnn == null or not is_instance_valid(mnn):
		return {"available": false, "card": null, "line": NO_VOICE, "why": "no runtime"}
	if not bool(mnn.call("available")):
		return {"available": false, "card": null, "line": NO_VOICE, "why": String(mnn.call("why_unavailable"))}
	return {"available": true, "card": null, "line": null, "why": "Cards.word not built"}
