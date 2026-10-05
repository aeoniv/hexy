extends RefCounted

## One-hop, stop-and-wait exchange of a wallet web. Both linked Hexys run one.
## A page follows the wallet walk, so parents precede their children. An ack
## advances each batch; retry() or the next linked() repeats the pending one.
const LedgerScript := preload("res://scripts/logic/mesh/ledger.gd")
const IDS_PER_PAGE := 400
const ENTRIES_PER_BATCH := 30
const MAX_BATCH_BYTES := 26000

signal settled(peer: String)
signal refused(peer: String, reasons: Array)

var mesh: Object
var web: Object
var _out: Dictionary = {}
var _in: Dictionary = {}
var _seen_runs: Dictionary = {}
var sent: int = 0


func _init(p_mesh: Object, p_web: Object) -> void:
	mesh = p_mesh
	web = p_web
	mesh.linked.connect(begin)
	mesh.wallet_heard.connect(hear)


func begin(peer: String) -> void:
	_out[peer] = {"ids": web.order(), "page": 0, "entries": [], "at": 0, "pending": {}, "run": Crypto.new().generate_random_bytes(16).hex_encode()}
	_in.erase(peer)
	_summary(peer)


func retry(peer: String) -> void:
	if _out.has(peer):
		var pending: Dictionary = (_out[peer] as Dictionary).get("pending", {})
		if not pending.is_empty():
			_send(peer, pending)


func hear(peer: String, msg: Dictionary) -> void:
	match String(msg.get("m", "")):
		"sum":
			var run: String = String(msg.get("run", ""))
			var page: int = int(msg.get("p", -1))
			var ids: Variant = msg.get("ids", null)
			if page < 0 or not ids is Array or (ids as Array).size() > IDS_PER_PAGE:
				return
			var state: Dictionary = _in.get(peer, {})
			var seen: Dictionary = _seen_runs.get(peer, {})
			if seen.has(run) and (state.is_empty() or String(state.get("run", "")) != run):
				return
			if not state.is_empty() and String(state.get("run", "")) != run and page != 0:
				return
			if not state.is_empty() and String(state.get("run", "")) == run and page < int(state.get("page", -1)):
				return
			if state.is_empty() or String(state.get("run", "")) != run or page > int(state.get("page", -1)):
				_in[peer] = {"page": page, "batch": 0, "run": run}
				seen[run] = true
				_seen_runs[peer] = seen
			_send(peer, {"m": "want", "p": page, "run": run,
				"ids": LedgerScript.wallet_want(web, {"ids": ids})["ids"]})
		"want":
			if not _out.has(peer):
				return
			var state: Dictionary = _out[peer]
			if int(msg.get("p", -1)) != int(state.page) or String(msg.get("run", "")) != String(state.run):
				return
			if String((state.pending as Dictionary).get("m", "")) == "give":
				retry(peer)
				return
			var ids: Variant = msg.get("ids", null)
			if not ids is Array or (ids as Array).size() > IDS_PER_PAGE:
				return
			state.entries = LedgerScript.wallet_give(web, {"ids": ids})["entries"]
			state.at = 0
			_give(peer)
		"give":
			var page: int = int(msg.get("p", -1))
			var batch: int = int(msg.get("b", -1))
			var state: Dictionary = _in.get(peer, {})
			if state.is_empty() or page != int(state.page) or String(msg.get("run", "")) != String(state.run):
				return
			if batch == int(state.batch):
				var entries: Variant = msg.get("entries", null)
				if not entries is Array or (entries as Array).size() > ENTRIES_PER_BATCH:
					return
				var result: Dictionary = LedgerScript.wallet_take(web, {"entries": entries})
				if not bool(result.get("ok", false)) and String(result.get("reason", "")) != "":
					return
				if not (result.get("refused", []) as Array).is_empty():
					refused.emit(peer, result["refused"])
				state.batch = batch + (entries as Array).size()
			if batch < int(state.batch):
				_send(peer, {"m": "ack", "p": page, "b": batch, "run": String(state.run)})
		"ack":
			if not _out.has(peer):
				return
			var state: Dictionary = _out[peer]
			var pending: Dictionary = state.pending
			if String(pending.get("m", "")) != "give" or int(msg.get("p", -1)) != int(state.page) or int(msg.get("b", -1)) != int(pending.get("b", -2)) or String(msg.get("run", "")) != String(state.run):
				return
			state.at = int(state.at) + (pending["entries"] as Array).size()
			_give(peer)
		"end":
			var state: Dictionary = _in.get(peer, {})
			if state.is_empty() and int(msg.get("p", -2)) == -1:
				settled.emit(peer)
				return
			if state.is_empty() or int(msg.get("p", -1)) != int(state.page) or String(msg.get("run", "")) != String(state.run):
				return
			_in.erase(peer)
			settled.emit(peer)


func _summary(peer: String) -> void:
	var state: Dictionary = _out[peer]
	var page: int = int(state.page)
	var ids: Array = state.ids
	if page * IDS_PER_PAGE >= ids.size():
		_send(peer, {"m": "end", "p": page - 1, "run": String(state.run)})
		_out.erase(peer)
		return
	var msg := {"m": "sum", "p": page, "run": String(state.run), "ids": ids.slice(page * IDS_PER_PAGE, (page + 1) * IDS_PER_PAGE)}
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
	var msg := {"m": "give", "p": int(state.page), "b": at, "run": String(state.run), "entries": batch}
	state.pending = msg
	_send(peer, msg)


func _send(peer: String, msg: Dictionary) -> void:
	if bool(mesh.send_wallet(peer, msg)):
		sent += 1
