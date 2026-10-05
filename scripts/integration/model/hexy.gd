extends RefCounted
## 01 HEXY, the core: the view, the taps and the card of the first state. Moved
## whole out of the screen model (wire-s): no state of its own, every function
## takes the host model `m` and reads or sets what it holds. The shared ids
## (download allow jump raise anchor say), the Allow all card's answers, the
## cube, the chat and the act seam stay in the model.

## The tap ids this face answers (the model sends each id to the one file that lists it).
const TAPS: PackedStringArray = ["strut"]
## The card kinds whose accept / dismiss this face answers (none: 01's card is the shell's permission kind).
const CARDS: PackedStringArray = []


## The acts the body add-on is holding toward a receipt (actions.held,
## read through the ring: {rule: seconds}) with each rule's hold.
static func acts_progress(m: Object) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var acts: Object = m.ring.get("actions") if m.ring != null and is_instance_valid(m.ring) else null
	if acts == null:
		return out
	var held: Object = acts.get("held")
	if held == null or not held.has_method("holding"):
		return out
	var running: Dictionary = held.call("holding", m._now_ms)
	var hold: Dictionary = held.get("hold_s") if held.get("hold_s") is Dictionary else {}
	for rule in running:
		var need: String = "body" if String(rule) == "walk" else "focus"
		out.append({"rule": String(rule), "need": need, "s": float(running[rule]), "of": float(hold.get(rule, 0))})
	return out


## 01 core: struts lit by the hexy lines, dashed without the brain pack (with
## its reason from packs); under it what is fed, the acts on their way to a
## receipt and the receipts so far.
static func view(m: Object) -> Dictionary:
	var x: Variant = m.tick.get("X")
	var needs: Array = m._list("needs")
	var fed: Array = m._list("fed")
	var brain: bool = m.has_brain()
	var struts: Array[Dictionary] = []
	for i in range(6):
		var v: Variant = needs[i] if needs.size() == 6 else null
		struts.append({"need": m.STRUTS[i]["need"], "chemistry": m.STRUTS[i]["chemistry"], "value": v,
			"lit": x != null and ((int(x) >> i) & 1) == 1, "absent": not brain,
			"unfed": fed.size() == 6 and fed[i] != true})
	var notes: PackedStringArray = PackedStringArray()
	var fed_names: PackedStringArray = PackedStringArray()
	for i in range(mini(6, fed.size())):
		if fed[i] == true:
			fed_names.append(String(m.STRUTS[i]["need"]))
	if x != null:
		notes.append(m.UNFED if fed_names.is_empty() else "fed: " + ", ".join(fed_names))
	for a in acts_progress(m):
		notes.append("%s %ds of %ds → %s" % [a["rule"], int(a["s"]), int(a["of"]), a["need"]])
	var rc: Variant = m.tick.get("receipts_count")
	notes.append("receipts %s" % ("—" if rc == null else str(rc)))
	var pack: String = String(m._dict("packs").get("brain", ""))
	return {"kind": "core", "struts": struts, "absent": not brain, "dashed": not brain,
		"line": "" if brain else m.NO_BRAIN, "button": "" if brain else "Download pack",
		"why": "" if brain else (pack if pack != "" else "brain tier: %s" % str(m.tick.get("tier"))),
		"unfed_note": m.unfed_note(), "notes": notes}


## (B3) 01's Allow all is the first and only card while a permission is not
## granted and no Allow all tap of this app is on record for it. {} = none.
static func card(m: Object) -> Dictionary:
	if m.allow_due():
		var a: Dictionary = m._dict("allow_all")
		return {"visible": true, "kind": "permission", "text": String(a.get("text", "")), "sub": String(a.get("line2", "")),
			"accept": String(a.get("accept", "Allow all")), "dismiss": "", "field": false, "swipe": true}
	return {}


## One tap of this face's ids; `v` is the view of the current state.
static func tap(m: Object, a: Dictionary, _v: Dictionary, now_ms: int) -> Dictionary:
	match String(a.get("do", "")):
		"strut":
			var s: Dictionary = (view(m)["struts"] as Array)[int(a["i"])]
			if not m.has_brain() or s["value"] == null:
				m.say("%s: — (%s)" % [s["need"], "no brain pack" if not m.has_brain() else "no needs on the tick"], now_ms)
			else:
				m.say("%s: %.1f (%s)%s" % [s["need"], float(s["value"]), s["chemistry"], " — unfed since launch" if s["unfed"] else ""], now_ms)
	return {}
