extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")

## One-hop, stop-and-wait exchange of a wallet web. Both linked Hexys run one.
## A page follows the wallet walk, so parents precede their children. An ack
## advances each batch; retry() or the next linked() repeats the pending one.
## A start the run counter could not save is kept and tried again on the mesh's
## own beat (Mesh.pumped): every RETRY_MS, RETRY_MAX times, one run at a time.
const LedgerScript := preload("res://scripts/logic/mesh/ledger.gd")
const IDS_PER_PAGE := 400
const ENTRIES_PER_BATCH := 30
const MAX_BATCH_BYTES := 26000
## The mesh re-sends a pending offer every 5 s and gives up after 60 s
## (Mesh.RESEND_MS, Mesh.GIVE_UP_MS): a kept start follows the same pace and
## the same window, then waits for a new entry or a new link to ask again.
const RETRY_MS := 5000
const RETRY_MAX := 12

signal settled(peer: String)
signal refused(peer: String, reasons: Array)

var mesh: Object
var web: Object
var _out: Dictionary = {}
var _in: Dictionary = {}
var _highest_run: Dictionary = {}
var _linked: Dictionary = {}
var _again: Dictionary = {}
var _start_pending: Dictionary = {}
var _taking_from: String = ""
var sent: int = 0


func _init(p_mesh: Object, p_web: Object) -> void:
	mesh = p_mesh
	web = p_web
	_highest_run = web.exchange_seen
	mesh.linked.connect(_linked_begin)
	mesh.wallet_heard.connect(hear)
	web.entry_added.connect(_entry_added)
	if mesh.has_signal("pumped"):
		mesh.pumped.connect(tick)


func begin(peer: String) -> void:
	_linked[peer] = true
	if _out.has(peer):
		_again[peer] = true
		return
	if not _start(peer):
		_start_pending[peer] = {"due": -1, "left": RETRY_MAX}


## Take the next run number (saved) and open the run. False, nothing opened,
## when the counter could not be saved.
func _start(peer: String) -> bool:
	var run: int = web.next_exchange_run()
	if run < 0:
		return false
	_start_pending.erase(peer)
	_out[peer] = {"ids": web.order(), "page": 0, "entries": [], "at": 0, "pending": {}, "run": run}
	_summary(peer)
	return true


## The mesh's beat (Mesh.pump, on the ring's clock): a kept start is tried
## again once RETRY_MS has passed since the beat that first saw it, at most
## RETRY_MAX times; one that cannot start by then is let go (a new entry or a
## new link asks afresh). A peer with a run going needs no start.
func tick(now_ms: int) -> void:
	for peer: String in _start_pending.keys():
		var kept: Dictionary = _start_pending[peer]
		if _out.has(peer):
			_start_pending.erase(peer)
		elif int(kept.due) < 0:
			kept.due = now_ms + RETRY_MS
		elif now_ms >= int(kept.due):
			kept.due = now_ms + RETRY_MS
			kept.left = int(kept.left) - 1
			if (_is_linked(peer) and _start(peer)) or int(kept.left) <= 0:
				_start_pending.erase(peer)


func _linked_begin(peer: String) -> void:
	_out.erase(peer)
	_again.erase(peer)
	begin(peer)


func retry(peer: String) -> void:
	if _start_pending.has(peer) and not _out.has(peer) and _is_linked(peer):
		_start(peer)
		return
	if _out.has(peer):
		var pending: Dictionary = (_out[peer] as Dictionary).get("pending", {})
		if not pending.is_empty():
			_send(peer, pending)


func hear(peer: String, msg: Dictionary) -> void:
	match String(msg.get("m", "")):
		Spine.RADIO.sum:
			var run: int = int(msg.get("run", -1))
			var page: int = int(msg.get("p", -1))
			var ids: Variant = msg.get("ids", null)
			if run < 1 or page < 0 or not ids is Array or (ids as Array).size() > IDS_PER_PAGE:
				return
			var state: Dictionary = _in.get(peer, {})
			var highest: int = int(_highest_run.get(peer, 0))
			if run < highest:
				return
			if (run > highest or state.is_empty()) and page != 0:
				return
			if run == highest and page < int(state.get("page", -1)):
				return
			if run > highest or state.is_empty() or page > int(state.get("page", -1)):
				if run > highest and not web.observe_exchange_run(peer, run):
					return
				_in[peer] = {"page": page, "batch": 0, "run": run}
			_send(peer, {"m": Spine.RADIO.want, "p": page, "run": run,
				"ids": LedgerScript.wallet_want(web, {"ids": ids})["ids"]})
		Spine.RADIO.want:
			if not _out.has(peer):
				return
			var state: Dictionary = _out[peer]
			if int(msg.get("p", -1)) != int(state.page) or int(msg.get("run", -1)) != int(state.run):
				return
			if String((state.pending as Dictionary).get("m", "")) == Spine.RADIO.give:
				retry(peer)
				return
			var ids: Variant = msg.get("ids", null)
			if not ids is Array or (ids as Array).size() > IDS_PER_PAGE:
				return
			state.entries = LedgerScript.wallet_give(web, {"ids": ids})["entries"]
			state.at = 0
			_give(peer)
		Spine.RADIO.give:
			var page: int = int(msg.get("p", -1))
			var batch: int = int(msg.get("b", -1))
			var state: Dictionary = _in.get(peer, {})
			if state.is_empty() or page != int(state.page) or int(msg.get("run", -1)) != int(state.run):
				return
			if batch == int(state.batch):
				var entries: Variant = msg.get("entries", null)
				if not entries is Array or (entries as Array).size() > ENTRIES_PER_BATCH:
					return
				_taking_from = peer
				var result: Dictionary = LedgerScript.wallet_take(web, {"entries": entries})
				_taking_from = ""
				if not bool(result.get("ok", false)) and String(result.get("reason", "")) != "":
					return
				if not (result.get("refused", []) as Array).is_empty():
					refused.emit(peer, result["refused"])
				state.batch = batch + (entries as Array).size()
			if batch < int(state.batch):
				_send(peer, {"m": Spine.RADIO.ack, "p": page, "b": batch, "run": int(state.run)})
		Spine.RADIO.ack:
			if not _out.has(peer):
				return
			var state: Dictionary = _out[peer]
			var pending: Dictionary = state.pending
			if String(pending.get("m", "")) != Spine.RADIO.give or int(msg.get("p", -1)) != int(state.page) or int(msg.get("b", -1)) != int(pending.get("b", -2)) or int(msg.get("run", -1)) != int(state.run):
				return
			state.at = int(state.at) + (pending["entries"] as Array).size()
			_give(peer)
		Spine.RADIO.end:
			var state: Dictionary = _in.get(peer, {})
			if state.is_empty() and int(msg.get("p", -2)) == -1:
				settled.emit(peer)
				return
			if state.is_empty() or int(msg.get("p", -1)) != int(state.page) or int(msg.get("run", -1)) != int(state.run):
				return
			_in.erase(peer)
			settled.emit(peer)


func _summary(peer: String) -> void:
	var state: Dictionary = _out[peer]
	var page: int = int(state.page)
	var ids: Array = state.ids
	if page * IDS_PER_PAGE >= ids.size():
		_send(peer, {"m": Spine.RADIO.end, "p": page - 1, "run": int(state.run)})
		_out.erase(peer)
		if _again.erase(peer) and _is_linked(peer):
			begin(peer)
		return
	var msg := {"m": Spine.RADIO.sum, "p": page, "run": int(state.run), "ids": ids.slice(page * IDS_PER_PAGE, (page + 1) * IDS_PER_PAGE)}
	state.pending = msg
	_send(peer, msg)


func _give(peer: String) -> void:
	var state: Dictionary = _out[peer]
	var entries: Array = state.entries
	var at: int = int(state.at)
	if at >= entries.size():
		state.page = int(state.page) + 1
		state.pending = {}
		_summary(peer)
		return
	var batch: Array = []
	while at + batch.size() < entries.size() and batch.size() < ENTRIES_PER_BATCH:
		var next: Variant = entries[at + batch.size()]
		if JSON.stringify(batch + [next]).to_utf8_buffer().size() > MAX_BATCH_BYTES:
			break
		batch.append(next)
	if batch.is_empty():
		state.at = at + 1
		_give(peer)
		return
	var msg := {"m": Spine.RADIO.give, "p": int(state.page), "b": at, "run": int(state.run), "entries": batch}
	state.pending = msg
	_send(peer, msg)


func _send(peer: String, msg: Dictionary) -> void:
	if bool(mesh.send_wallet(peer, msg)):
		sent += 1


func _entry_added(_id: String) -> void:
	for peer: String in _linked:
		if peer != _taking_from and _is_linked(peer):
			begin(peer)


func _is_linked(peer: String) -> bool:
	if mesh.has_method("is_linked"):
		return bool(mesh.is_linked(peer))
	return mesh.fabric.direct_ids().has(peer)
