extends RefCounted
## 05 CONNECT, the calcium radar: the view (the rings and the Hexys heard), the
## taps and the Ask card of the fifth state. Moved whole out of the screen
## model (wire-s): no state of its own, every function takes the host model `m`.

## interface.json states[connect].radar.
const RADAR_WEDGES: int = 8
const RADAR_RINGS: Array[Dictionary] = [{"k": "touch", "v": 0.3}, {"k": "room", "v": 0.56}, {"k": "far", "v": 0.82}]
const RADAR_FRAME: String = "heading-up"
const NO_PEERS: String = "no Hexy near"

## The tap ids this face answers (the model sends each id to the one file that
## lists it). "ring" is not listed: with a "ring" key it is this face's ring tap
## and the model sends it here; without one it is 03's (face_of_tap).
const TAPS: PackedStringArray = ["heading", "me", "peer"]
## The card kinds whose accept / dismiss this face answers.
const CARDS: PackedStringArray = ["person"]


## 05 radar: the rings and the peers heard (no bearing: listed, not placed),
## linked or near. (b6w) No tap opens the mesh: while it is not on, where the
## button was stands its state as a reading (waiting / absent) with why; when
## the reason is a permission not granted, the one handle there is Allow all
## (the same request as 01's card).
static func view(m: Object) -> Dictionary:
	var mesh: Dictionary = m._dict("mesh")
	var st: String = String(mesh.get("state", "absent"))
	var on: bool = st == "on"
	var allow: bool = not on and mesh.get("allow") == true
	var peers: Array = m._list("peers")
	return {"kind": "radar", "absent": peers.is_empty(), "wedges": RADAR_WEDGES, "rings": RADAR_RINGS,
		"heading": m.tick.get("heading"), "peers": peers, "mesh_on": on, "mesh_state": st, "allow": allow,
		"mesh_why": String(mesh.get("why", "")) if mesh.get("why") != null else "",
		"line": NO_PEERS if peers.is_empty() else "", "button": String(m._dict("allow_all").get("accept", "Allow all")) if allow else "",
		"why": m.GAPS["heading"]}


## 05 has no card of its own: its state's card (Ask for it) is the shell's generic one.
static func card(_m: Object) -> Dictionary:
	return {}


## The card's Accept for kind "person": ask the peer for the link. True = the card folds.
static func accept(m: Object, c: Dictionary, now_ms: int) -> bool:
	match String(c["kind"]):
		"person":
			return m._do("link_request", {"peer": m.peer}, "", now_ms)
	return true


## The card's Dismiss for kind "person": nothing to answer, it folds.
static func dismiss(_m: Object, _c: Dictionary, _now_ms: int) -> bool:
	return true


## One tap of this face's ids; `v` is the view of the current state.
static func tap(m: Object, a: Dictionary, _v: Dictionary, now_ms: int) -> Dictionary:
	match String(a.get("do", "")):
		"ring":
			m.say("ring %s = %.2f" % [a["ring"], float(a["v"])], now_ms)
		"heading":
			m.say("heading %s°" % str(m.tick.get("heading")), now_ms)
		"me":
			m.say("you; frame %s" % String(m.settings.get("radar frame", RADAR_FRAME)), now_ms)
		"peer":
			var pid: String = m._peer_id(String(a.get("name", "")))
			m._do_reason("link_request", {"peer": pid}, now_ms)
	return {}
