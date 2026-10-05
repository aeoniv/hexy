extends RefCounted
## 06 SHARE, give a way to restore a line: the view (the record to send, the
## Hexy to send it to, the exchanges), the taps and the Keep / Send cards of
## the sixth state. Moved whole out of the screen model (wire-s): no state of
## its own, every function takes the host model `m`.

const NO_SEND: String = "nothing to send — no link yet"

## The tap ids this face answers (the model sends each id to the one file that lists it).
const TAPS: PackedStringArray = ["pick", "to", "arrow", "send", "state", "incoming"]
## The card kinds whose accept / dismiss this face answers: "keep" (an offer
## that came in) and "offer" (06's own Send / Keep).
const CARDS: PackedStringArray = ["keep", "offer"]


## 06 exchange: a record to send, the peer to send it to, the exchanges and
## their states; offers that came in, to keep or refuse.
static func view(m: Object) -> Dictionary:
	var recs: Array = m._list("records")
	var peers: Array = m._list("peers")
	var events: Array = m._list("events")
	if recs.is_empty() and peers.is_empty() and events.is_empty():
		return {"kind": "exchange", "absent": true, "line": NO_SEND, "button": "Connect", "jump": 5,
			"why": m.GAPS["memory"] + "; " + m.GAPS["peers"]}
	var incoming: Array = events.filter(func(e): return e is Dictionary and String(e.get("dir", "")) == "in" and String(e.get("state", "")) == "offered")
	var mesh_on: bool = String(m._dict("mesh").get("state", "off")) == "on"
	return {"kind": "exchange", "absent": false, "record": m._record_name(m.picked), "records": recs.size(), "peers": peers,
		"to": m.to_peer, "events": events, "incoming": incoming, "mesh_on": mesh_on,
		"mesh_why": String(m._dict("mesh").get("why", "")) if m._dict("mesh").get("why") != null else ""}


## An offer that came in and waits (an exchange in, state offered) asks Keep /
## Refuse. {} = none.
static func card(m: Object) -> Dictionary:
	for e in m._list("events"):
		if e is Dictionary and String(e.get("dir", "")) == "in" and String(e.get("state", "")) == "offered":
			return {"visible": true, "kind": "keep", "text": "Keep %s from %s?" % [e.get("item", ""), e.get("peer_name", "")],
				"accept": "Keep", "dismiss": "Refuse", "field": false, "event": String(e.get("id", ""))}
	return {}


## The card's Accept for kinds "keep" and "offer". True = the card folds ("keep" never does).
static func accept(m: Object, c: Dictionary, now_ms: int) -> bool:
	match String(c["kind"]):
		"keep":
			m._do_reason("share_keep", {"event": String(c["event"])}, now_ms)
			return false
		"offer":
			return m._do("share_send", {"record": m._record_name(m.picked), "peer": m.to_peer}, "", now_ms)
	return true


## The card's Dismiss for kinds "keep" and "offer". True = the card folds ("keep" never does).
static func dismiss(m: Object, c: Dictionary, now_ms: int) -> bool:
	match String(c["kind"]):
		"keep":
			m._do_reason("share_refuse", {"event": String(c["event"])}, now_ms)
			return false
		"offer":
			m.say("kept", now_ms)
	return true


## One tap of this face's ids; `v` is the view of the current state.
static func tap(m: Object, a: Dictionary, _v: Dictionary, now_ms: int) -> Dictionary:
	match String(a.get("do", "")):
		"pick":
			var n_rec: int = maxi(1, m._list("records").size())
			m.picked = (m.picked + 1) % n_rec
			m.say(m._record_name(m.picked), now_ms)
		"to":
			var nm: String = String(a.get("name", ""))
			if a.get("linked", false) != true:
				m._do_reason("link_request", {"peer": m._peer_id(nm)}, now_ms)
			else:
				m.to_peer = nm
				m.peer = nm
				m.say("to %s" % nm, now_ms)
		"arrow", "send":
			if m._record_name(m.picked) == "":
				m.say("nothing to send: teach a skill first (04)", now_ms)
			elif m.to_peer == "":
				m.say("pick a linked Hexy to send to", now_ms)
			else:
				m._do_reason("share_send", {"record": m._record_name(m.picked), "peer": m._peer_id(m.to_peer)}, now_ms)
		"state":
			var ev: Dictionary = a.get("event", {})
			m.say("%s %s %s: %s%s" % [ev.get("item", ""), "to" if String(ev.get("dir", "")) == "out" else "from", ev.get("peer_name", ""),
				ev.get("state", ""), (" — " + str(ev.get("why"))) if ev.get("why") != null else ""], now_ms)
		"incoming":
			var item: Dictionary = a.get("event", {})
			m.override = {"text": "Keep %s from %s?" % [item.get("item", ""), item.get("peer_name", "")], "accept": "Keep", "dismiss": "Refuse",
				"yes_act": "share_keep", "no_act": "share_refuse", "args": {"event": item.get("id", "")}}
	return {}
