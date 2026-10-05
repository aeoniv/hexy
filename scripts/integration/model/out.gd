extends RefCounted
## 08 OUT, config: the settings view (the folds and their rows) and the panel's
## own calls (a fold, the Dials sub-fold, a setting, a button, the close),
## moved whole out of the screen model (wire-s): no state of its own, every
## function takes the host model `m` and reads or sets what it holds
## (out_open, dial_who, settings, override, came_from). The panel does not tap
## through face_tap: ui/out_panel.gd's calls land on the model's delegates.

## 08 (extras.ts settingsHtml order): the folds, collapsed, one open at a time.
const OUT_GROUPS: PackedStringArray = ["Brain", "Add-ons", "Connect", "Language model", "Memory", "Screen", "Leave"]
## interface.config.groups[Senses].items: the add-ons' rows.
const SENSE_ITEMS: PackedStringArray = ["Sight · camera", "Sound · microphone", "Body · motion", "Place · location",
	"People nearby · radio", "Prompt · always on"]
## interface.config.items: the knobs of the Dials sub-fold.
const KNOBS: Array[Dictionary] = [
	{"label": "δ", "sub": "band around a threshold that counts as changing", "key": "delta", "min": 0.0, "max": 0.2, "step": 0.01},
	{"label": "habit days", "sub": "days a line stays open to count as a habit", "key": "k", "min": 1.0, "max": 8.0, "step": 1.0},
	{"label": "tick", "sub": "seconds between samples", "key": "tickS", "min": 0.5, "max": 5.0, "step": 0.5},
]

## No face tap ids: the panel's taps are the calls below.
const TAPS: PackedStringArray = []
## No card kinds of its own: the state's card (Keep / Reset) is the shell's "choice".
const CARDS: PackedStringArray = []


## The settings: the alignment line, then the folds, one open at a time.
static func view(m: Object) -> Dictionary:
	var d: Variant = m.tick.get("d")
	var groups: Array[Dictionary] = []
	for g in OUT_GROUPS:
		groups.append({"title": g, "open": g == m.out_open, "items": _group_items(m, g) if g == m.out_open else []})
	return {"kind": "settings", "align": "d " + ("—" if d == null else str(d)), "groups": groups, "dial_who": m.dial_who}


## A shown value: the config drawer's when it has the key, else what the
## backend accepted, else unknown (null).
static func setting(m: Object, key: String) -> Variant:
	if m.config != null and is_instance_valid(m.config) and not (m.config.call("row", key) as Dictionary).is_empty():
		return m.config.call("get_value", key)
	return m.settings.get(key)


## A config drawer row as a control (slider / switch), or {} when absent.
static func _cfg_item(m: Object, key: String, label: String) -> Dictionary:
	if m.config == null or not is_instance_valid(m.config):
		return {}
	var row: Dictionary = m.config.call("row", key)
	if row.is_empty():
		return {}
	if String(row.get("type", "")) == "bool":
		return {"type": "switch", "label": label, "sub": key, "key": key, "on": m.config.call("get_value", key), "disabled": false}
	return {"type": "slider", "label": label, "sub": key, "key": key, "value": m.config.call("get_value", key),
		"min": float(row.get("min", 0.0)), "max": float(row.get("max", 1.0)), "step": maxf(0.0001, float(row.get("step", 1.0)))}


static func _group_items(m: Object, g: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var packs: Dictionary = m._dict("packs")
	match g:
		"Brain":
			out.append({"type": "row", "label": "tier", "sub": "ffbrain: connectome pack or sketch",
				"value": "—" if m.tick.get("tier") == null else str(m.tick.get("tier"))})
			out.append({"type": "row", "label": "pack", "sub": str(packs.get("brain", "ffbrain-flywire-v2 hash")),
				"value": "present" if String(packs.get("brain", "")) == "present" else "—"})
			out.append({"type": "row", "label": "needs", "sub": "six lines from their cells", "value": "DA · NPF · OA · 5-HT · ACh · Fru"})
			# The pack on the device: nothing to download.
			if String(packs.get("brain", "")) != "present":
				out.append({"type": "act", "label": "Download", "do": "download", "pack": "brain"})
		"Add-ons":
			# (B3) Each sense's permission state (granted · denied: open
			# Settings · unknown: Allow all on 01 · no reader), and a
			# denied one's own "open Settings". No Allow all here: it lives on 01.
			var grants: Dictionary = m._dict("grants")
			var perms: Dictionary = m._dict("permissions")
			for i in range(6):
				var gv: Variant = grants.get(m.SENSE_KEYS[i])
				var perm: String = String(perms.get(m.SENSE_KEYS[i], ""))
				var v: Variant = m._signal_value(m.human_signals()[i])
				var st: String = {"denied": m.DENIED, "unknown": "unknown: Allow all on 01", "asked": "asked: Android's dialog is open",
					"no reader": "no reader in this build" if i == 0 else "no reader on this device"}.get(perm, perm)
				var sub: String = (st + " · " if st != "" else "") + (("reading %.1f" % float(v)) if v != null else (m._human_why(i) if m._human_why(i) != "" and perm in ["granted", "built in"] else "—"))
				out.append({"type": "switch", "label": SENSE_ITEMS[i], "key": "sense-%d" % i, "on": gv,
					"disabled": true, "sub": sub, "denied": perm == "denied"})
				if perm == "denied":
					out.append({"type": "act", "label": "open Settings", "do": "open_settings", "sense": m.SENSE_KEYS[i]})
		"Connect":
			var mesh: Dictionary = m._dict("mesh")
			out.append({"type": "row", "label": "mesh", "sub": str(mesh.get("why", "")) if mesh.get("why") != null else "Nearby",
				"value": str(mesh.get("state", "—"))})
			for k in [["mesh.link_after_s", "link after (s)"], ["mesh.link_receipts_per_day", "link receipts a day"], ["mesh.q6_on_wire", "Q6 on the wire"]]:
				var it: Dictionary = _cfg_item(m, String(k[0]), String(k[1]))
				if not it.is_empty():
					out.append(it)
			out.append({"type": "select", "label": "radar frame", "key": "radar frame", "choices": ["heading-up", "north-up"],
				"value": setting(m, "radar frame")})
		"Language model":
			out.append({"type": "row", "label": "voice pack", "sub": str(packs.get("voice", "")),
				"value": "present" if String(packs.get("voice", "")) == "present" else "—"})
			out.append({"type": "row", "label": "Qwen", "sub": str(m.tick.get("voice_why", "")) if m.tick.get("voice_why") != null else "",
				"value": "loaded" if m.has_voice() else "unavailable"})
			if String(packs.get("voice", "")) != "present":
				out.append({"type": "act", "label": "Download", "do": "download", "pack": "voice"})
		"Memory":
			var recs: Array = m._list("records")
			out.append({"type": "row", "label": "records", "sub": "skills taught or kept", "value": str(recs.size()) if not recs.is_empty() else "—"})
			out.append({"type": "row", "label": "receipts", "sub": "sensed acts committed", "value": str(m.tick.get("receipts_count", "—"))})
			out.append({"type": "act", "label": "export all records", "do": "export"})
			out.append({"type": "act", "label": "clear records", "do": "clear", "danger": true})
		"Screen":
			out.append({"type": "fold", "label": "Dials", "open": m.dial_who != ""})
			if m.dial_who != "":
				out.append({"type": "row", "label": ("human" if m.dial_who == "user" else "hexy") + " θ", "sub": "", "value": ""})
				for i in range(6):
					out.append({"type": "slider", "label": str(i + 1), "key": "%s θ%d" % [m.dial_who, i + 1],
						"value": setting(m, "%s θ%d" % [m.dial_who, i + 1]), "min": 0.0, "max": 1.0, "step": 0.05})
			else:
				out.append({"type": "note", "label": "human thresholds θ1–θ6 (tap the human dial)"})
				out.append({"type": "note", "label": "hexy thresholds θ1–θ6 (tap the hexy dial)"})
			for k3 in [["acts.body_hold_s", "walk hold (s)"]]:
				var it3: Dictionary = _cfg_item(m, String(k3[0]), String(k3[1]))
				if not it3.is_empty():
					out.append(it3)
			out.append({"type": "switch", "label": "motion: core breathes, cube turns smoothly",
				"key": "motion: core breathes, cube turns smoothly", "on": setting(m, "motion: core breathes, cube turns smoothly"), "disabled": false})
			out.append({"type": "switch", "label": "reduce motion", "key": "reduce motion", "on": setting(m, "reduce motion"), "disabled": false})
		"Leave":
			out.append({"type": "act", "label": "Back", "do": "back"})
			out.append({"type": "act", "label": "Close", "do": "close"})
	return out


## 08 has no card of its own.
static func card(_m: Object) -> Dictionary:
	return {}


## 08 takes no face tap: the panel calls the functions below.
static func tap(_m: Object, _a: Dictionary, _v: Dictionary, _now_ms: int) -> Dictionary:
	return {}


## A fold tapped: open it (others close) or close it.
static func tap_fold(m: Object, g: String) -> void:
	m._tapped()
	m.out_open = "" if m.out_open == g else g


## The Dials sub-fold inside Screen.
static func tap_subfold(m: Object, now_ms: int) -> void:
	m._tapped()
	if m.dial_who == "":
		m.say("tap the human or hexy dial for its thresholds", now_ms)
	else:
		m.dial_who = ""


## A settings control changed: through setting_set; shown only if accepted.
static func set_setting(m: Object, key: String, value: Variant, now_ms: int) -> bool:
	m._tapped()
	var r: Dictionary = m._do_reason("setting_set", {"key": key, "value": value}, now_ms)
	if bool(r["ok"]):
		m.settings[key] = value
	return bool(r["ok"])


## 08 buttons (extras .config-act / data-do).
static func out_act(m: Object, item: Dictionary, now_ms: int) -> void:
	m._tapped()
	match String(item.get("do", "")):
		"download":
			m._do("download", {"pack": String(item.get("pack", ""))}, "downloading the %s pack" % String(item.get("pack", "")), now_ms)
		"allow":
			m._do_reason("allow_all", {}, now_ms)
		"open_settings":
			m.act("open_settings")
			m.say("%s: %s" % [String(item.get("sense", "")), m.DENIED] if String(item.get("sense", "")) != "" else m.DENIED, now_ms)
		"export", "clear":
			var what: String = String(item["do"])
			if m._list("records").is_empty():
				m.say("nothing to %s — no records" % what, now_ms)
			else:
				m.override = {"text": "%s all records?" % what.capitalize(), "accept": "Yes", "dismiss": "No",
					"yes_act": what, "no_line": "%s cancelled" % what}
		"back":
			var r: Dictionary = m.act("leave")
			var prev: int = m.came_from
			m.exit_config(now_ms)
			if prev >= 1 and prev != 8:
				m.go(prev, now_ms)
			m.say(String(r["reason"]), now_ms)
		"close":
			var r2: Dictionary = m.act("leave")
			m.exit_config(now_ms)
			m.say(String(r2["reason"]), now_ms)


## The ✕ of the settings panel.
static func close_config(m: Object, now_ms: int) -> void:
	m._tapped()
	m.exit_config(now_ms)
