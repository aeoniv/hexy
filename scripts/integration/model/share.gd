extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
## 06 SHARE, what this phone holds and gives: the view (the balance, the web of
## the newest entries, the six kinds, the Hexys that can receive, the transfers,
## the exchange of a skill for one coin), the taps and the Keep / Send cards of
## the sixth state. Static: every function takes the host model `m`. The one
## thing it keeps is the kind chosen and the recipient waiting for its second
## touch, in a dictionary on the host (`m.set_meta(META)`).
##
## What it reads from the tick (scripts/integration/actions.gd wire_tick):
##   wallet    {balance, entries [{id, kind, parents[2], void}] (the newest 50, oldest first), holds {skills, coins, history_hours}}
##             or null when the wallet is not readable
##   peers     the Hexys the mesh holds (null while it is not on)       records   the saved skills
##   events    the exchanges over the mesh (mesh.events())              exchange  {peer, name, step, done, reason, ...} or null
## A value the tick does not hold stays null here and is drawn absent; nothing is drawn as paid or received that the wallet does not hold.

const Connect = preload("res://scripts/integration/model/connect.gd")
const ActSession = preload("res://scripts/logic/mesh/act_session.gd")

const NO_SEND: String = "nothing to send — no link yet"
const META: String = "face_l3_06"
const KINDS: PackedStringArray = [Spine.RADIO.skill, Spine.RADIO.coin, "history", "figure", Spine.RADIO.song, Spine.RADIO.shot]
## At most this many coins are drawn one by one; above it the exact count is printed.
const COIN_CELLS: int = 19
## The web: layers of 6, 8, 10, 12 and 14 places at 17, 29, 42, 56 and 71 units: the newest 50 entries.
const WEB_LAYERS: Array[int] = [6, 8, 10, 12, 14]
const WEB_RADII: Array[float] = [17.0, 29.0, 42.0, 56.0, 71.0]
const WEB_MAX: int = 50
## The recipient nodes sit on the circle of this radius (units), from 30 degrees.
const NODE_UNITS: float = 88.0
## The steps of an exchange and how far from the centre its hexagon sits (a fraction of the node's distance).
const STEPS: PackedStringArray = ["confirm", "receive", "staged", "restore", "done"]
const STEP_T: Array[float] = [0.9, 0.75, 0.6, 0.45, 0.3]

## The tap ids this face answers (the model sends each id to the one file that lists it).
## pick: a kind hexagon.  to: a recipient node.  state / incoming: a hexagon on its way.
## exch_*: the handles of an exchange that waits for me, or failed.
const TAPS: PackedStringArray = ["pick", "to", "state", "incoming", "exch_confirm", "exch_refuse", "exch_retry", "activity_door", "join_offer", "pay_skill", "song_pause", "song_resume", "song_retry", "share_stop", "net_press", "shot_hold", "share_cell", "share_back"]
## (port batch 2) The two cells the owner added to the honeycomb: LOOK (one tap, the original
## world_sense look) and LIVE (the original live wire's start / stop, on_live_set).
const CELL_LOOK: String = "look"
const CELL_LIVE: String = "live"
## (one tap per feature, owner 2026-11-10) Song and shot are the port's own one-tap paths
## (together.gd); the original bar's handles (song share/sync/beat/calibrate/pause/resume,
## shot join/arm/cut) are off the screen. net_press stays a tap id for the seams only.
const RING_HANDLES: Dictionary = {}
## (gd6, owner-approved Share redesign) one act at a time: the act a cell tap selected
## (meta share_open) says its purpose in the chat with chips that run it; strictly one act runs;
## leaving Share stops it (share_pipes.gd). The near Hexys sit on one circle at their REAL angle.
const ACTS: PackedStringArray = [Spine.DOOR_PAY, Spine.DOOR_RHYTHM, Spine.DOOR_SONG, Spine.DOOR_SHOT, "look", "live"]
const PURPOSE: Dictionary = {
	Spine.DOOR_PAY: "Pay one coin for a skill the chosen Hexy offers.",
	Spine.DOOR_RHYTHM: "Buzz together on one beat with the Hexys near.",
	Spine.DOOR_SONG: "Pick a song and play it together on both phones.",
	Spine.DOOR_SHOT: "Take one picture together at the same instant.",
	"look": "Look at what the other phone's camera sees.",
	"live": "Send this phone's camera live to the Hexys near.",
}
## A measured bearing is snapped to this many degrees so the dot never jitters.
const ANGLE_SNAP: float = 15.0
## What Share says when a paid skill waits for the touch that pays.
const CONFIRM_SAID: String = "This skill costs one coin. Touch confirm to pay."


## A failed payment in plain words: what the exchange gave, said so a person can act on it. Nothing here
## names an action id or a Hexy's raw name.
static func fail_words(reason: String) -> String:
	match reason:
		"", "refused":
			return "The skill was refused. No coin moved."
		"no coin":
			return "You have no coin to pay with."
		"not linked", "not linked directly":
			return "That Hexy is no longer linked."
		"transfer expired":
			return "The skill did not arrive in time."
		"You already hold this skill.":
			return "You already hold this skill. No coin moved."
		"too many transfers":
			return "Too many transfers are open. Try again soon."
	return reason


## Once per failed exchange, while Share is shown: one plain line with the reason (the retry hexagon stays).
static func tick(m: Object, _now_ms: int) -> bool:
	if m.state != 6:
		return false
	var x: Dictionary = exchange_reading(m)
	if x.is_empty() or not bool(x.get("failed", false)):
		if String(_state(m).get("said_fail", "")) != "":
			_put(m, "said_fail", "")
		return false
	var key: String = "%s|%s|%s" % [x.get("peer", ""), x.get("name", ""), x.get("reason", "")]
	if String(_state(m).get("said_fail", "")) == key:
		return false
	_put(m, "said_fail", key)
	m.say(fail_words(str(x.get("reason", "")) if x.get("reason") != null else ""), _now_ms)
	return false


## The card kinds whose accept / dismiss this face answers: "keep" (an offer
## that came in) and "offer" (06's own Send / Keep).
const CARDS: PackedStringArray = ["keep", "offer"]


# --- pure readings -----------------------------------------------------------------------

## The place of entry `i` (the walk ordinal, oldest first) in the web: {layer, slot, capacity, units,
## start (degrees)}. Entry 0 is innermost; the place depends on the ordinal alone.
static func web_place(i: int) -> Dictionary:
	var layer: int = 0
	var slot: int = i
	while layer < WEB_LAYERS.size() - 1 and slot >= WEB_LAYERS[layer]:
		slot -= WEB_LAYERS[layer]
		layer += 1
	return {"layer": layer, "slot": slot, "capacity": WEB_LAYERS[layer], "units": WEB_RADII[layer], "start": float(layer) * 11.0}


## The balance as the drawing packs it: {count, cells (at most 19), overflow (above 19: the exact count is
## printed)}; null when the balance is not held.
static func coins(balance: Variant) -> Variant:
	if not (balance is int):
		return null
	var n: int = maxi(0, int(balance))
	return {"count": n, "cells": mini(COIN_CELLS, n), "overflow": n > COIN_CELLS}


## The wallet of the tick, checked: {balance, entries, holds}; null when it is not a readable wallet.
static func wallet(m: Object) -> Variant:
	var w: Variant = m.tick.get("wallet")
	if not (w is Dictionary) or not ((w as Dictionary).get("balance") is int) or not ((w as Dictionary).get("entries") is Array):
		return null
	var entries: Array = []
	for e in (w as Dictionary)["entries"]:
		if not (e is Dictionary) or String((e as Dictionary).get("id", "")) == "":
			continue
		var parents: Array = []
		if (e as Dictionary).get("parents") is Array:
			for p in (e as Dictionary)["parents"]:
				parents.append(String(p))
		entries.append({"id": String((e as Dictionary)["id"]), "kind": String((e as Dictionary).get("kind", "")), "parents": parents,
			"void": (e as Dictionary).get("void") == true})
	var holds: Dictionary = (w as Dictionary).get("holds", {}) if (w as Dictionary).get("holds") is Dictionary else {}
	return {"balance": int((w as Dictionary)["balance"]), "entries": entries.slice(maxi(0, entries.size() - WEB_MAX)), "holds": holds}


## How many of a kind this phone holds: an int, or null when it holds none that it can count (the figure,
## the song and the shot are not held by this build; the coin and the hours need the wallet).
static func held(m: Object, kind: String) -> Variant:
	var w: Variant = wallet(m)
	match kind:
		"skill":
			return m._list("records").size()
		"coin":
			return int(w["balance"]) if w != null else null
		"history":
			return int((w["holds"] as Dictionary).get("history_hours", 0)) if w != null and (w["holds"] as Dictionary).get("history_hours") is int else null
	return null


## The Hexys that can receive: held by the mesh, linked directly, a lit band (the drawing's direct, not gone).
static func nodes(peers: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for mk in Connect.marks(peers):
		if bool(mk["direct"]):
			out.append({"id": String(mk["id"]), "name": String(mk["name"]), "linked": bool(mk["linked"])})
	return out


## (gd6, build 768) The one line while a picked song waits for a Hexy to link (together.gd SONG_READY).
const SONG_READY: String = "song ready, it plays when a Hexy links"


## The song picked that waits for the next Hexy to link ("" when none): the tick's song_pending.
static func song_pending(m: Object) -> String:
	var p: Variant = Connect.together(m).get("song_pending")
	return String(p) if p is String else ""


## (share refactor, owner 2026-11-09) THE HEXY CHOSEN FOR THE ACTS, one rule for all four doors:
## the one touched while it is linked, else the first linked; "" when none is linked.
static func chosen_peer(m: Object) -> String:
	var sel: String = String(_state(m).get("peer", ""))
	for p: Dictionary in nodes(m.tick.get("peers")):
		if String(p["id"]) == sel and bool(p["linked"]):
			return sel
	return _first_linked(m)


## Whether act `act` runs on this phone now (its Start reads Stop).
static func act_running(m: Object, act: String) -> bool:
	# (one tap per feature) look and live are the original lanes (tick "net"); song and shot native.
	var nv: Dictionary = net_view(m)
	match act:
		CELL_LOOK:
			return bool((nv.get("look", {}) as Dictionary).get("looking", false))
		CELL_LIVE:
			return bool((nv.get("live", {}) as Dictionary).get("sending", false))
	if act == Spine.DOOR_PAY:
		var x: Dictionary = exchange_reading(m)
		return not x.is_empty() and not bool(x.get("failed", false)) and String(x.get("state", "")) == "pending"
	var t: Dictionary = Connect.together(m)
	return _s(t.get("kind")) == act and _s(t.get("phase")) in ["counting", "running"]


## An act's bar: {words, frac (0..1, or null when nothing is measured)}, from the tick's own values.
##   song    the song's step; the play position in its track, else the transfer (received or sent)
##   rhythm  the countdown, then "beat N of M" from the act's instants and its period
##   shot    the countdown (from the start's stamp to its instant), then its phase
##   pay     the exchange's step (sending ... done) by its index in STEPS
static func act_bar(m: Object, act: String) -> Dictionary:
	# (one tap per feature) look and live read the original lanes; song and shot their native acts.
	var nv: Dictionary = net_view(m)
	match act:
		CELL_LOOK:
			return {"words": String((nv.get("look", {}) as Dictionary).get("note", "")), "frac": null}
		CELL_LIVE:
			return {"words": "live" if act_running(m, CELL_LIVE) else "", "frac": null}
	var t: Dictionary = Connect.together(m)
	if act == Spine.DOOR_PAY:
		var x: Dictionary = exchange_reading(m)
		if x.is_empty():
			return {"words": "", "frac": null}
		if bool(x.get("failed", false)):
			return {"words": fail_words(str(x.get("reason", "")) if x.get("reason") != null else ""), "frac": null}
		var idx: int = int(x.get("index", -1))
		var done: bool = String(x.get("state", "")) == "arrived"
		return {"words": "done" if done else ("sending" if String(x.get("step", "")) != "confirm" else "confirm to pay"),
			"frac": 1.0 if done else float(idx + 1) / float(STEPS.size())}
	if _s(t.get("kind")) != act:
		return {"words": "", "frac": null}
	var now: Variant = t.get("room_now")
	var at: Variant = t.get("at")
	var end_at: Variant = t.get("end_at")
	var t0: Variant = t.get("t0")
	var count: Variant = t.get("count")
	match act:
		Spine.DOOR_SONG:
			var play: Variant = t.get("song_play")
			var words: String = String(t.get("song_step", "")) if t.get("song_step") is String else ""
			if _num(play):
				return {"words": words, "frac": float(play)}
			var got: Variant = t.get("song_progress")
			if _num(got) and float(got) > 0.0:
				return {"words": words, "frac": float(got)}
			var sent: Variant = t.get("song_sent")
			return {"words": words, "frac": float(sent) if _num(sent) and float(sent) > 0.0 else null}
		Spine.DOOR_RHYTHM:
			if count is int:
				return {"words": "rhythm in %d" % int(count), "frac": _between(t0, at, now)}
			var period: Variant = t.get("period_ms")
			if _num(now) and _num(at) and _num(end_at) and _num(period) and float(period) > 0.0:
				var n: int = int(floorf((float(now) - float(at)) / float(period))) + 1
				var total: int = maxi(1, int(floorf((float(end_at) - float(at)) / float(period))))
				return {"words": "beat %d of %d" % [clampi(n, 0, total), total], "frac": clampf(float(n) / float(total), 0.0, 1.0)}
			return {"words": "rhythm", "frac": _between(at, end_at, now)}
		Spine.DOOR_SHOT:
			if count is int:
				return {"words": "shot in %d" % int(count), "frac": _between(t0, at, now)}
			return {"words": _s(t.get("shot_state", t.get("phase"))), "frac": _between(at, end_at, now)}
	return {"words": "", "frac": null}


## (port batch 2) What the original lanes read now (actions wire_tick "net"), {} while the mesh is off.
static func net_view(m: Object) -> Dictionary:
	var v: Variant = m.tick.get("net") if m.get("tick") is Dictionary else null
	return v if v is Dictionary else {}


## (port batch 2) The lanes' shell (scripts/integration/net_shell.gd), or null.
static func net_shell(m: Object) -> Object:
	var r: Variant = m.get("ring")
	if r == null or not is_instance_valid(r) or r.get("mesh") == null:
		return null
	return r.mesh.get("net_shell")


static func _s(x: Variant) -> String:
	return x if x is String else ""


static func _num(x: Variant) -> bool:
	return x is int or x is float


## Where `now` lies between two instants, 0..1; null when any is not a number.
static func _between(a: Variant, b: Variant, now: Variant) -> Variant:
	if not (_num(a) and _num(b) and _num(now)) or float(b) <= float(a):
		return null
	return clampf((float(now) - float(a)) / (float(b) - float(a)), 0.0, 1.0)


## The first Hexy linked directly now ("" when none).
static func _first_linked(m: Object) -> String:
	for p: Dictionary in nodes(m.tick.get("peers")):
		if bool(p["linked"]):
			return String(p["id"])
	return ""


## Why a kind cannot go to a Hexy by hand, "" when it can: not held, or no path (a coin pays only for a
## skill; the history goes when a Hexy links). (build 768) While a picked song waits for a link, the
## song's "no song held" and every "no Hexy linked directly" are the one line SONG_READY.
static func kind_reason(m: Object, kind: String, has_node: bool) -> String:
	var why: String = _kind_reason(m, kind, has_node)
	if song_pending(m) != "" and (kind == Spine.RADIO.song or why == "no Hexy linked directly"):
		return SONG_READY
	return why


static func _kind_reason(m: Object, kind: String, has_node: bool) -> String:
	var n: Variant = held(m, kind)
	if not (n is int) or int(n) <= 0:
		return "no %s held" % kind
	if not has_node:
		return "no Hexy linked directly"
	match kind:
		"coin":
			return "a coin pays only for a skill"
		"history":
			return "history goes when a Hexy links"
	return ""


## The six kinds, each {kind, n (null = not held), state}: dim when none is held, solid when it can go to a
## Hexy linked directly now, else outline (held, but it cannot now: no Hexy, or no hand path).
static func kinds(m: Object, has_node: bool) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for k in KINDS:
		var n: Variant = held(m, k)
		var state: String = "dim"
		if n is int and int(n) > 0:
			state = "solid" if kind_reason(m, k, has_node) == "" else "outline"
		out.append({"kind": k, "n": n, "state": state})
	return out


## An event's state as the drawing's transfer: pending, arrived, lost, refused (null = not drawn).
static func transfer_state(e: Dictionary) -> Variant:
	var st: String = String(e.get("state", ""))
	if String(e.get("dir", "")) == "in":
		return "offered" if st == "offered" else null
	match st:
		"pending":
			return "pending"
		"delivered", "kept":
			return "arrived"
		"failed":
			return "lost"
		"refused":
			return "refused"
	return null


## The exchange of the tick as one reading: {peer, name, step, index (-1 once failed), state (pending, arrived,
## lost), confirm (waits for my touch), failed, t (where its hexagon sits)}; {} before any request.
static func exchange_reading(m: Object) -> Dictionary:
	var x: Dictionary = Connect.exchange(m)
	if x.is_empty():
		return {}
	var step: String = String(x.get("step", ""))
	var done: bool = x.get("done") == true
	var failed: bool = step == "failed" or (done and x.get("reason") != null)
	var idx: int = -1 if failed else STEPS.find(step)
	var state: String = "lost" if failed else ("arrived" if done else "pending")
	return {"peer": String(x.get("peer", "")), "name": String(x.get("name", "")), "step": step, "index": idx, "state": state,
		"confirm": not done and step == "confirm", "failed": failed, "t": 0.5 if idx < 0 else STEP_T[idx],
		"reason": x.get("reason")}


## The transfers to draw: the newest event of each Hexy and direction, then the exchange. {to, dir (out, in,
## xchg), state, t (the hexagon's distance from the centre, a fraction of its node's), hollow, event}.
static func transfers(m: Object) -> Array[Dictionary]:
	var newest: Dictionary = {}
	var order: Array = []
	for e in m._list("events"):
		if not (e is Dictionary):
			continue
		var st: Variant = transfer_state(e)
		var key: String = "%s:%s" % [String((e as Dictionary).get("peer", "")), String((e as Dictionary).get("dir", ""))]
		if not newest.has(key):
			order.append(key)
		newest[key] = {"to": String((e as Dictionary).get("peer", "")), "dir": String((e as Dictionary).get("dir", "")), "state": st,
			"t": 0.9 if st == "pending" else (1.0 if st == "arrived" else (0.75 if st == "offered" else 0.5)),
			"hollow": st == "offered", "event": e}
	var out: Array[Dictionary] = []
	for key in order:
		if newest[key]["state"] != null:
			out.append(newest[key])
	var x: Dictionary = exchange_reading(m)
	if not x.is_empty():
		out.append({"to": x["peer"], "dir": "xchg", "state": x["state"], "t": x["t"], "hollow": x["step"] == "confirm", "event": {}})
	return out


# --- the view ----------------------------------------------------------------------------

static func _state(m: Object) -> Dictionary:
	var d: Variant = m.get_meta(META, {})
	return (d as Dictionary) if d is Dictionary else {}


static func _put(m: Object, key: String, value: Variant) -> void:
	var d: Dictionary = _state(m)
	d[key] = value
	m.set_meta(META, d)


## The song door opens the phone picker before the phone holds a song file.
static func _door_reason(m: Object, act: String, linked: bool) -> String:
	if act != Spine.DOOR_SONG:
		return Connect.together_reason(m, act, linked)
	if Connect.together(m).is_empty():
		return Connect.NOT_BUILT
	# (one tap per feature, owner 2026-11-10) the song cell is lit with or without a link:
	# tap -> pick a track -> it waits for a Hexy (song_pending) or plays together on the chirp clock.
	# (build 724) the clock never dims a door
	return ""


## Does this phone hold the skill `name` that Hexy `peer` advertises: a record bought from it
## under that name (from_name; a record kept before from_name: its own name, or "<name> N").
static func holds_from(records: Array, peer: String, name: String) -> bool:
	for r: Variant in records:
		if not (r is Dictionary) or String((r as Dictionary).get("from_id", "")) != peer or peer == "":
			continue
		var d: Dictionary = r
		var fn: String = String(d.get("from_name", ""))
		var own: String = String(d.get("name", ""))
		if fn == name or (fn == "" and (own == name or (own.begins_with(name + " ") and own.trim_prefix(name + " ").is_valid_int()))):
			return true
	return false


## 06 share. Keys the older drawing read stay (kind, absent, line, button, jump, why, record, records,
## peers, to, events, incoming, mesh_on, mesh_why); the new drawing adds: wallet, coins, web, kinds, nodes,
## chosen, transfers, skill_exchange. Nothing in it is a default: a wallet that is not readable is null.
static func view(m: Object) -> Dictionary:
	var recs: Array = m._list("records")
	var peers: Array = m._list("peers")
	var events: Array = m._list("events")
	var incoming: Array = events.filter(func(e): return e is Dictionary and String(e.get("dir", "")) == "in" and String(e.get("state", "")) == "offered")
	var mesh_on: bool = String(m._dict("mesh").get("state", "off")) == "on"
	var w: Variant = wallet(m)
	var recipients: Array[Dictionary] = nodes(m.tick.get("peers"))
	var x: Dictionary = exchange_reading(m)
	var out: Dictionary = {"kind": "exchange", "absent": recs.is_empty() and peers.is_empty() and events.is_empty(),
		"line": NO_SEND, "button": "Connect", "jump": 5, "why": m.GAPS["memory"] + "; " + m.GAPS["peers"],
		"record": m._record_name(m.picked), "records": recs.size(), "peers": peers, "to": m.to_peer, "events": events,
		"incoming": incoming, "mesh_on": mesh_on,
		"mesh_why": String(m._dict("mesh").get("why", "")) if m._dict("mesh").get("why") != null else "",
		"wallet": w, "coins": coins(w["balance"]) if w != null else null, "web": (w["entries"] if w != null else []),
		"kinds": kinds(m, not recipients.is_empty()), "nodes": recipients, "chosen": String(_state(m).get("kind", "")),
		"transfers": transfers(m), "skill_exchange": x if not x.is_empty() else null}
	var selected: String = chosen_peer(m)
	var selected_linked: bool = selected != ""
	out["selected_peer"] = selected
	var offered: Array = []
	if selected_linked:
		for peer: Dictionary in Connect.marks(m.tick.get("peers")):
			if String(peer["id"]) == selected and peer.get("skills") is Array:
				offered = (peer.skills as Array).duplicate()
	# (gd6, build 732: every advertised skill was one the buyer held, nothing buyable) only what
	# this phone does not hold from that Hexy: its own skills of the same name stay buyable
	var advertised: int = offered.size()
	offered = offered.filter(func(n: Variant) -> bool: return not holds_from(m._list("records"), selected, String(n)))
	out["look_on"] = act_running(m, CELL_LOOK)  # (b176) the near Hexy's picture drawn in the disc
	out["pay_picker"] = bool(_state(m).get("pay_picker", false)) and selected_linked and not offered.is_empty()
	out["pay_skills"] = offered
	out["pay_nothing_new"] = selected_linked and advertised > 0 and offered.is_empty()
	var acts: Array = []
	for key: String in Spine.DOOR_KEYS:
		if String(Spine.DOORS[key]["face"]) == "share":
			var why: String = _door_reason(m, key, selected_linked)
			if key == Spine.DOOR_PAY:
				why = "choose a linked Hexy" if not selected_linked else "nothing new to buy" if bool(out["pay_nothing_new"]) else "no coin" if held(m, "coin") is int and int(held(m, "coin")) < 1 else "wallet absent" if wallet(m) == null else "no advertised skill" if offered.is_empty() else ""
			acts.append({"name": key, "why": why})
	# (port batch 2) the honeycomb's six: pay, rhythm, song, shot, look, live. Song and shot are
	# the port's native one-tap acts (one tap per feature, owner 2026-11-10); look and live are
	# the original lanes and need nothing but this phone and the mesh.
	var nv: Dictionary = net_view(m)
	acts.append({"name": CELL_LOOK, "why": "" if not nv.is_empty() else "the mesh is off"})
	acts.append({"name": CELL_LIVE, "why": "" if not nv.is_empty() else "the mesh is off"})
	out["activity_doors"] = acts
	# (one tap per feature) no handles on the screen. (gd6 teach grid) no gallery on Share: the
	# takes are cells of Teach's vision grid.
	out["net_ring"] = ""
	out["net_handles"] = []
	# (share refactor) each act: one button (start, stop while it runs) and its progress bar
	var rows: Array = []
	for d: Dictionary in acts:
		var bar: Dictionary = act_bar(m, String(d["name"]))
		rows.append({"name": String(d["name"]), "why": String(d["why"]), "running": act_running(m, String(d["name"])),
			"words": String(bar["words"]), "frac": bar["frac"]})
	out["acts"] = rows
	out["rhythm_offer"] = Connect.together(m).get("offer")
	var rhythm: bool = Connect.together(m).get("kind") == Spine.DOOR_RHYTHM
	out["rhythm_count"] = Connect.together(m).get("count") if rhythm else null
	out["rhythm_buzz"] = bool(Connect.together(m).get("buzz", false)) if rhythm else false
	out["song_state"] = String(Connect.together(m).get("song_state", "")) if Connect.together(m).get("kind") == Spine.DOOR_SONG else ""
	out["song_progress"] = float(Connect.together(m).get("song_progress", 0.0))
	var song_by: Variant = Connect.together(m).get("by")
	out["song_starter"] = song_by is String and String(song_by) == Connect.my_id(m)
	# (gd6, build 782) the song's step in plain words, from the pick to the end (together.gd song_step)
	var step: Variant = Connect.together(m).get("song_step")
	out["song_step"] = String(step) if step is String else ""
	out["song_retry"] = String(out["song_step"]).ends_with("tap to retry")
	var song_why: Variant = Connect.together(m).get("why")
	out["song_notice"] = String(song_why) if song_why != null else ""
	var shot: Dictionary = Connect.together(m)
	out["shot_frames"] = shot.get("shot_frames", []) if shot.get("shot_frames") is Array else []
	out["shot_state"] = String(shot.get("phase", "")) if shot.get("kind") == Spine.DOOR_SHOT else ""
	# The board: my figure and where its moving lines take it (the tick's judgement).
	out["figure"] = int(m.tick["X"]) if m.tick.get("X") is int else null
	out["becoming"] = int(m.tick["becoming"]) if m.tick.get("becoming") is int else null
	out["share_open"] = String(m.get_meta("share_open", ""))
	out["active"] = active(m)
	out["peer_angles"] = peer_angles(m)
	return out


## An offer that came in and waits (an exchange in, state offered) asks Keep /
## Refuse. {} = none.
static func card(m: Object) -> Dictionary:
	if m.folded.get(6, false):
		return {}
	if String(_state(m).get("pending", "")) != "":
		return {"visible": true, "kind": "offer", "text": "Send %s to %s?" % [m._record_name(m.picked), m.to_peer],
			"accept": "Send", "dismiss": "Keep", "field": false}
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
			var ok: bool = m._do("share_send", {"record": m._record_name(m.picked), "peer": m._peer_id(m.to_peer)}, "", now_ms)
			if ok:
				_put(m, "pending", "")
			return ok
	return true


## The card's Dismiss for kinds "keep" and "offer". True = the card folds ("keep" never does).
static func dismiss(m: Object, c: Dictionary, now_ms: int) -> bool:
	match String(c["kind"]):
		"keep":
			m._do_reason("share_refuse", {"event": String(c["event"])}, now_ms)
			return false
		"offer":
			_put(m, "pending", "")
			m.say("kept", now_ms)
	return true


# --- taps --------------------------------------------------------------------------------

## One tap of this face's ids; `v` is the view of the current state.
static func tap(m: Object, a: Dictionary, _v: Dictionary, now_ms: int) -> Dictionary:
	match String(a.get("do", "")):
		"share_cell":
			var cid: String = String(a.get("act", ""))
			if ACTS.has(cid):
				m.set_meta("share_open", cid)
				print("hexy proof: share_select act=%s" % cid)
		"share_back":
			if shot_waiting(m):
				# (2026-12-07, owner) back while the shot waits for a yes: the wait is cancelled
				print("hexy proof: share_back cancels shot_wait")
				m._do_reason(Spine.ACT_ACT_STOP, {"kind": Spine.DOOR_SHOT}, now_ms)
			_put(m, "pay_picker", false)
			m.set_meta("share_open", "")
		"share_stop":
			# (share refactor) Stop: the act ends on both phones (the act's stop, said to the room)
			var sact: String = String(a.get("act", ""))
			# (port batch 2) look and live stop their own way (the live toggle); song and shot
			# stop as the native acts do (act_stop to the room).
			if sact in [CELL_LOOK, CELL_LIVE]:
				return tap(m, {"do": "activity_door", "act": sact}, _v, now_ms)
			print("hexy proof: share_stop act=%s" % sact)
			if sact == Spine.DOOR_PAY:
				m._do_reason("skill_refuse", {}, now_ms)
			else:
				m._do_reason(Spine.ACT_ACT_STOP, {"kind": sact}, now_ms)
		"net_press":
			# (port batch 2) one of the original bar's controls, pressed (net_shell.press).
			var sh: Object = net_shell(m)
			if sh == null:
				m.say("the mesh is off", now_ms)
			else:
				print("hexy proof: net_press handle=%s" % String(a.get("handle", "")))
				sh.press(String(a.get("handle", "")))
		"activity_door":
			var act: String = String(a.get("act", ""))
			# (one tap per feature) look and live are one tap on the original lanes; song and
			# shot take the native path below (one tap, result, one stop).
			if act in [CELL_LOOK, CELL_LIVE]:
				var was: String = active(m)
				if was != "" and was != act:
					tap(m, {"do": "share_stop", "act": was}, _v, now_ms)
					print("hexy proof: share_switch from=%s to=%s" % [was, act])
				print("hexy proof: door_tap act=%s" % act)
				if net_shell(m) == null:
					m.say("the mesh is off", now_ms)
				else:
					net_shell(m).press(act)
				return {}
			# (share refactor) one rule for the four doors: the Hexy touched, else the first linked
			var selected: String = chosen_peer(m)
			var linked: bool = selected != ""
			if act_running(m, act):
				return tap(m, {"do": "share_stop", "act": act}, _v, now_ms)
			var other: String = active(m)
			if other != "" and other != act:
				tap(m, {"do": "share_stop", "act": other}, _v, now_ms)
				print("hexy proof: share_switch from=%s to=%s" % [other, act])
			var why: String = _door_reason(m, act, linked)
			if act == Spine.DOOR_PAY:
				var v: Dictionary = view(m)
				why = "choose a linked Hexy" if not linked else "nothing new to buy" if bool(v.get("pay_nothing_new", false)) else "no coin" if held(m, "coin") is int and int(held(m, "coin")) < 1 else "wallet absent" if wallet(m) == null else "no advertised skill" if (v.pay_skills as Array).is_empty() else ""
			# (gd6, build 710) one tap, one door, said: door_tap act=<door>
			print("hexy proof: door_tap act=%s" % act)
			if act == Spine.DOOR_SHOT:
				print("hexy proof: shot_tap peer=%s linked=%s why=%s" % [selected.substr(0, 8), str(linked), why if why != "" else "-"])
				if why != "":
					print("hexy proof: shot_fail why=%s" % why)
			if why != "":
				m.say(("shot · " + why) if act == Spine.DOOR_SHOT else why, now_ms)
			elif act == Spine.DOOR_PAY:
				_put(m, "pay_picker", true)
				m.folded.erase(6)
			else:
				if act == Spine.DOOR_SONG:
					m.act(Spine.ACT_ACT_START, {"kind": act, "args": {"peer": selected}})
				else:
					m._do_reason(Spine.ACT_ACT_START, {"kind": act, "args": {"peer": selected}}, now_ms, "shot · " if act == Spine.DOOR_SHOT else "")
		"shot_hold":
			# (owner 2026-11-14) ONE SHOT BUTTON: pressed and held = a video on every linked
			# phone from a shared instant; released = the stop to all at a shared instant
			if String(a.get("phase", "")) == "end":
				print("hexy proof: shot_hold phase=end")
				m._do_reason(Spine.ACT_ACT_STOP, {"kind": Spine.DOOR_SHOT}, now_ms)
				return {}
			var hpeer: String = chosen_peer(m)
			var hwhy: String = _door_reason(m, Spine.DOOR_SHOT, hpeer != "")
			print("hexy proof: shot_hold phase=start peer=%s why=%s" % [hpeer.substr(0, 8), hwhy if hwhy != "" else "-"])
			if hwhy != "":
				m.say("shot · " + hwhy, now_ms)
			elif not act_running(m, Spine.DOOR_SHOT):
				m._do_reason(Spine.ACT_ACT_START, {"kind": Spine.DOOR_SHOT, "args": {"peer": hpeer, "hold": true}}, now_ms, "shot · ")
		"pay_skill":
			var index: int = int(a.get("i", -1))
			var skills: Array = view(m).get("pay_skills", [])
			if index >= 0 and index < skills.size():
				_put(m, "pay_picker", false)
				# The act is on Share, so the prompt names what to touch on Share: the confirm hexagon.
				var asked: Dictionary = m.act("skill_request", {"peer": chosen_peer(m), "name": String(skills[index])})
				m.say(CONFIRM_SAID if bool(asked.get("ok", false)) else fail_words(String(asked.get("reason", ""))), now_ms)
		"join_offer":
			var offer: Variant = Connect.together(m).get("offer")
			if offer is Dictionary and String((offer as Dictionary).get("kind", "")) in [Spine.DOOR_RHYTHM, Spine.DOOR_SONG, Spine.DOOR_SHOT]:
				m._do(Spine.ACT_ACT_JOIN, {"by": String(offer["by"])}, "", now_ms)
		"song_pause":
			m._do_reason(Spine.ACT_SONG_PAUSE, {}, now_ms)
		"song_resume":
			m._do_reason(Spine.ACT_SONG_RESUME, {}, now_ms)
		"song_retry":
			m._do_reason(Spine.ACT_ACT_START, {"kind": Spine.DOOR_SONG, "args": {"peer": "", "retry": true}}, now_ms)
		"pick":
			# A kind hexagon: choose what to share. Touching the skill again picks the next saved skill.
			var k: String = String(a.get("kind", ""))
			var has_node: bool = not nodes(m.tick.get("peers")).is_empty()
			_put(m, "pay_picker", false)
			_put(m, "pending", "")
			var why: String = kind_reason(m, k, has_node)
			if why != "":
				_put(m, "kind", "")
				m.say(why, now_ms)
			else:
				if k == "skill" and String(_state(m).get("kind", "")) == "skill":
					m.picked = (m.picked + 1) % maxi(1, m._list("records").size())
				_put(m, "kind", k)
				m.say("choose a linked Hexy for %s" % (m._record_name(m.picked) if k == "skill" else k), now_ms)
		"to":
			# A recipient node: the first touch says what goes where, the second sends it.
			var id: String = String(a.get("id", ""))
			if id == "":
				id = m._peer_id(String(a.get("name", "")))
			var p: Dictionary = Connect.peer_row(m, id)
			var kind: String = String(_state(m).get("kind", ""))
			var name: String = String(p.get("name", id))
			_put(m, "pay_picker", false)
			if p.is_empty() or p.get("direct") != true:
				_put(m, "pending", "")
				m.say("not linked directly", now_ms)
			elif p.get("linked") != true:
				_put(m, "pending", "")
				m.say("not linked yet", now_ms)
			elif kind == "":
				_put(m, "peer", id)
				m.say("%s selected; choose an act" % name, now_ms)
			elif kind_reason(m, kind, true) != "":
				_put(m, "peer", id)
				_put(m, "pending", "")
				m.say(kind_reason(m, kind, true), now_ms)
			else:
				_put(m, "peer", id)
				var key: String = "%s:%s" % [kind, id]
				var item: String = m._record_name(m.picked)
				m.to_peer = name
				if String(_state(m).get("pending", "")) != key:
					_put(m, "pending", key)
					m.folded.erase(6)
					m.say("send %s to %s; touch their node again to confirm" % [item, name], now_ms)
				else:
					_put(m, "pending", "")
					m._do_reason("share_send", {"record": item, "peer": id}, now_ms)
		"state":
			var ev: Dictionary = a.get("event", {})
			m.say("%s %s %s: %s%s" % [ev.get("item", ""), "to" if String(ev.get("dir", "")) == "out" else "from", ev.get("peer_name", ""),
				ev.get("state", ""), (" — " + str(ev.get("why"))) if ev.get("why") != null else ""], now_ms)
		"incoming":
			m.folded.erase(6)
			var item: Dictionary = a.get("event", {})
			m.override = {"kind": "keep", "text": "Keep %s from %s?" % [item.get("item", ""), item.get("peer_name", "")], "accept": "Keep", "dismiss": "Refuse",
				"yes_act": "share_keep", "no_act": "share_refuse", "args": {"event": item.get("id", "")}}
		"exch_confirm":
			m._do_reason("skill_confirm", {}, now_ms)
		"exch_refuse":
			m._do_reason("skill_refuse", {}, now_ms)
		"exch_retry":
			m._do_reason("skill_retry", {}, now_ms)
	return {}


# --- one act at a time (gd6, owner-approved Share redesign) -------------------------------

## The act running now ("" none): the first of ACTS whose act runs on this phone.
## (2026-12-07) This phone's shot asked of the other phone, waiting for its yes.
static func shot_waiting(m: Object) -> bool:
	return Connect.together(m).get("shot_wait") is Dictionary


static func active(m: Object) -> String:
	for a: String in ACTS:
		if act_running(m, a):
			return a
	return ""


## Stop whatever runs (leaving Share). True when something was stopped.
static func stop_all(m: Object, now_ms: int) -> bool:
	var a: String = active(m)
	if a == "":
		return false
	tap(m, {"do": "share_stop", "act": a}, {}, now_ms)
	print("hexy proof: share_switch from=%s to=none" % a)
	return true


## Where each Hexy linked directly sits on Share's one circle: id -> {angle (degrees clockwise
## from the top, heads-up), by (gps | ear | slot)}. A measured bearing (goal_bearing.gd) minus my
## compass, snapped to ANGLE_SNAP; without one the radar's own layout slot (Connect.marks, from
## the mesh order, never random).
static func peer_angles(m: Object) -> Dictionary:
	var out: Dictionary = {}
	var heading: Variant = Connect.facing_of(m.tick.get("radar_facing")).get("deg")
	var direct: Array = Connect.marks(m.tick.get("peers")).filter(func(mk: Dictionary) -> bool: return bool(mk["direct"]))
	for i in range(direct.size()):
		var mk: Dictionary = direct[i]
		var id: String = String(mk["id"])
		var pb: Dictionary = Connect.GoalBearing.peer_bearing(m.tick, Connect.peer_row(m, id))
		if not pb.is_empty():
			var raw: float = float(pb["deg"]) - (float(heading) if (heading is float or heading is int) else 0.0)
			out[id] = {"angle": fposmod(roundf(raw / ANGLE_SNAP) * ANGLE_SNAP, 360.0), "by": String(pb["src"])}
		else:
			# no measured bearing: its even slot in the mesh's order (claims no direction)
			out[id] = {"angle": fposmod(30.0 + 360.0 * float(i) / float(direct.size()), 360.0), "by": "slot"}
	return out


## THE CHAT LINE on Share: the selected act's purpose and the chips valid now.
static func guide(m: Object) -> Dictionary:
	if int(m.state) != 6:
		return {}
	if shot_waiting(m):
		# (2026-12-07, owner) the tap asked the other phone: its line waits for the yes, with stop
		var w: Dictionary = Connect.together(m).get("shot_wait")
		return {"face": "share", "phase": "shot_waiting", "text": "Shot · waiting for %s to say yes." % String(w.get("name", "the other Hexy")),
			"chips": [{"label": "stop", "taps": [{"do": "share_stop", "act": Spine.DOOR_SHOT}]}, {"label": "back", "taps": [{"do": "share_back"}]}]}
	var offer: Variant = Connect.together(m).get("offer")
	var run: String = active(m)
	var id: String = String(m.get_meta("share_open", ""))
	var chips: Array = []
	# (2026-12-07, owner) a shot is answered by its yes / no ask only (social_ring.ask): no join chip
	if offer is Dictionary and String((offer as Dictionary).get("kind", "")) in [Spine.DOOR_RHYTHM, Spine.DOOR_SONG]:
		chips.append({"label": "join", "taps": [{"do": "join_offer"}]})
	if run != "":
		chips.append({"label": "stop", "taps": [{"do": "share_stop", "act": run}]})
	if id == "" or not ACTS.has(id):
		var t0: String = ("%s is running." % run.capitalize()) if run != "" else "Tap an act to share it with the Hexys near."
		return {"face": "share", "phase": "run_" + run if run != "" else "idle", "text": t0, "chips": chips}
	var why: String = ""
	for d: Dictionary in view(m).get("activity_doors", []):
		if String(d["name"]) == id:
			why = String(d["why"])
	var text: String = String(PURPOSE.get(id, id))
	if run == id:
		text = "%s is running. Stop ends it on both phones." % id.capitalize()
	elif why != "":
		text += " Not now: " + why + "."
	if run != id:
		chips.push_front({"label": "start", "taps": [{"do": "activity_door", "act": id}]})
	chips.append({"label": "back", "taps": [{"do": "share_back"}]})
	return {"face": "share", "phase": "%s_%s" % [id, "running" if run == id else "ready"], "text": text, "chips": chips}
