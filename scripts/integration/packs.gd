extends RefCounted
## (W-b) THE MODEL DOWNLOADS (D40; reports b12a-pure.md, pv2-publishfit.md).
## One ModelFetch (scripts/logic/voice/model_fetch.gd) for the app, built at
## the first tap and kept; it fetches one pack at a time and only because a
## person asked: the act download {pack} reaches download_requested() and
## nothing else calls the fetch (the OFFLINE RULE, hand_ins.gd; held by
## tests/voice/test_offline.gd). Two packs:
##   voice   the size the memory gate picks (ModelStore.pick_for_ram on the
##           phone's measured memory): 0.6B, 0.8B or 1.7B; memory not known ->
##           nothing is picked and nothing is fetched (D41: Hexy stays in
##           hexagrams)
##   finder  the body plugin's detector (ModelStore.TIER_FINDER, pv2)
## The brain pack ships inside the app: nothing to download.
##
## TICK KEY `download` (view()):
##   {pack, tier, state, got, total, reason, need, free}
## pack: "voice" | "finder" | null before any tap; tier: the fetch's pack key;
## state: idle (nothing asked), downloading (bytes coming in), verifying (the
## SHA-256 of a file, a slice a frame), done (every file on the phone and
## checked), failed; got / total: bytes; reason: the fetch's word when failed
## (no_space, wrong_hash, cut, stalled, transport, http_<code>, ...), else
## null; need / free: bytes, only with no_space. The free space is checked
## inside the tap itself, before any request (ModelFetch.ensure), so no tick
## ever shows it under way: a pack that does not fit reads failed, no_space.

## (fx1) loaded where it is first used, not with this script: it is off the first frame's path
const ModelFetchScript_PATH: String = "res://scripts/logic/voice/model_fetch.gd"
const ModelStoreScript = preload("res://scripts/logic/voice/model_store.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")

const PACKS: PackedStringArray = ["voice", "finder"]

## TEST SEAMS (the product never sets them). ram_reader() -> the phone's
## memory in bytes (-1: not known) in place of ModelStore.measured_ram_bytes;
## setup(fetch) is called with the ModelFetch before each ensure, so a test
## points it at its own pack and folder (packs_override, dir_override,
## free_reader): no test ever reaches the network.
static var ram_reader: Callable = Callable()
static var setup: Callable = Callable()

## The one fetch (null until the first download tap).
var fetch: Node = null
## The pack the fetch holds ("" none yet).
var _pack: String = ""


## THE TAP (act download {pack}). The only place the fetch is started.
func download_requested(pack: String) -> Dictionary:
	var tier: String = ""
	match pack:
		"voice":
			var ram: int = int(ram_reader.call()) if ram_reader.is_valid() else ModelStoreScript.measured_ram_bytes()
			var pick: Dictionary = ModelStoreScript.pick_for_ram(ram)
			if pick.is_empty():
				return {"ok": false, "reason": "the phone's memory is not known: no voice size is picked, nothing is fetched",
					"download": view()}
			tier = String(pick["tier"])
		"finder":
			tier = ModelStoreScript.TIER_FINDER
		"brain":
			return {"ok": false, "reason": "the brain pack ships inside the app: nothing to download", "download": view()}
		_:
			return {"ok": false, "reason": "no such pack '%s' (voice, finder)" % pack, "download": view()}
	if is_instance_valid(fetch) and bool(fetch.is_busy()):
		return {"ok": false, "reason": "one download at a time: the %s pack is downloading" % _pack, "download": view()}
	if not is_instance_valid(fetch):
		fetch = load(ModelFetchScript_PATH).new()
		fetch.name = "HexyModelFetch"
		ActionsScript._adopt(fetch)  # in the tree: its _process steps the transfer
	if setup.is_valid():
		setup.call(fetch)
	_pack = pack
	fetch.ensure(tier)
	var v: Dictionary = view()
	if v["state"] == "failed":
		return {"ok": false, "reason": "the %s pack: %s" % [pack, String(v["reason"])], "download": v}
	return {"ok": true, "reason": "the %s pack: %s" % [pack, String(v["state"])], "download": v}


## The tick's `download` (see the header).
func view() -> Dictionary:
	if not is_instance_valid(fetch) or _pack == "":
		return {"pack": null, "tier": null, "state": "idle", "got": null, "total": null, "reason": null,
			"need": null, "free": null}
	var st: Dictionary = fetch.status()
	var state: String = state_of(st)
	var short: bool = state == "failed" and String(st.get("reason", "")) == "no_space"
	return {"pack": _pack, "tier": String(st.get("tier", "")), "state": state,
		"got": int(st.get("had", 0)), "total": int(st.get("total", 0)),
		"reason": String(st.get("reason", "")) if state == "failed" else null,
		"need": int(st.get("need", -1)) if short else null,
		"free": int(st.get("free", -1)) if short else null}


## The fetch's status as one of the tick's states.
static func state_of(st: Dictionary) -> String:
	var s: String = String(st.get("state", ""))
	if s == load(ModelFetchScript_PATH).STATE_FULL:
		return "done"
	if s == load(ModelFetchScript_PATH).STATE_FAILED:
		return "failed"
	if s == load(ModelFetchScript_PATH).STATE_FILLING:
		return "verifying" if String(st.get("stage", "")) == load(ModelFetchScript_PATH).STAGE_CHECK else "downloading"
	return "idle"


## Stop and free the fetch (what is on disk stays: a .part resumes at the
## next tap). Idempotent.
func close() -> void:
	if is_instance_valid(fetch):
		fetch.cancel()
		if fetch.get_parent() != null:
			fetch.queue_free()
		else:
			fetch.free()
	fetch = null
