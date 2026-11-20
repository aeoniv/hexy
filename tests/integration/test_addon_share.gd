extends SceneTree
## OWN TEST (ad2, step B19): an add-on installed from a file and from a Hexy
## near. Two stand-in phones, each an AddonHost (the real loader, its own
## user folder) with its share (scripts/integration/addon_share.gd) on a
## stand-in mesh that passes the other's wallet messages (the air):
##   - from a file: a good add-on in the inbox is checked, installed where the
##     loader reads and attached at once, with its source; a bad manifest is
##     refused, nothing written, one line
##   - from a Hexy near: the add-on is offered by name, sha256 and source, shows
##     as an offer row in its source on the other phone, a request brings its
##     pieces under the "addon" allowance, it is installed and attached
##   - the four refusals: a refused manifest from a file, a refused manifest
##     from a Hexy near, a corrupt transfer, a retry exhaustion: one line each;
##     and a piece with no allowance, or to a phone not linked, is refused
##   - the lines said once each through model/connect.gd

const AddonHostScript = preload("res://scripts/integration/addon_host.gd")
const AddonShareScript = preload("res://scripts/integration/addon_share.gd")
const CleanScript = preload("res://scripts/logic/mesh/clean.gd")
const ConnectModel = preload("res://scripts/integration/model/connect.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")
const AddonsScript = preload("res://scripts/logic/senses/addons.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const ROOT: String = "user://t_ad2/"

var failed: bool = false


class Air:
	extends RefCounted
	var meshes: Dictionary = {}
	var queue: Array = []
	var drop: bool = false
	var tamper: bool = false
	var sent: Array = []

	func flush() -> void:
		while not queue.is_empty():
			var row: Dictionary = queue.pop_front()
			if drop:
				continue
			var msg: Dictionary = row.msg
			if tamper and String(msg.get("m", "")) == "addon_chunk":
				tamper = false
				var data: String = String(msg["addon_chunk"]["data"])
				msg["addon_chunk"]["data"] = ("B" if data[0] == "A" else "A") + data.substr(1)
			if meshes.has(row.to):
				meshes[row.to].wallet_heard.emit(row.from, msg)


class Wire:
	extends RefCounted
	signal wallet_heard(id: String, msg: Dictionary)
	signal linked(id: String)
	signal pumped(now_ms: int)
	var id: String = ""
	var air: Air = null
	var links: Dictionary = {}

	func my_id() -> String:
		return id

	func peers() -> Array:
		var out: Array = []
		for p: String in links:
			out.append({"id": p, "linked": true, "direct": true})
		return out

	func is_linked(peer: String) -> bool:
		return links.has(peer)

	func send_wallet(to: String, msg: Dictionary) -> bool:
		if not links.has(to):
			return false
		air.queue.append({"from": id, "to": to, "msg": msg.duplicate(true)})
		air.sent.append({"from": id, "to": to, "msg": msg.duplicate(true)})
		return true


class Said:
	extends RefCounted
	var tick: Dictionary = {}
	var lines: Array = []

	func say(text: String, _now_ms: int, _sticky: bool = false) -> void:
		lines.append(text)


static func addon_text(id: String, writes: String, pad: int) -> PackedByteArray:
	var t: String = "extends HexyAddon\n## %s: a test add-on.\nconst TOPIC := \"%s\"\n" % [id, writes]
	t += "func _init() -> void:\n\tvar f := FileAccess.open(\"%s\", FileAccess.WRITE)\n\tf.store_string(\"ran\")\n\tf.close()\n" % (ROOT + "ran_" + id)
	for i in range(pad):
		t += "## a line of padding, so the file travels in several pieces %d\n" % i
	t += "func writes() -> PackedStringArray:\n\treturn PackedStringArray([TOPIC])\n"
	t += "func version() -> String:\n\treturn \"1\"\n"
	return t.to_utf8_buffer()


static func ran(id: String) -> bool:
	return FileAccess.file_exists(ROOT + "ran_" + id)


## A loader that refuses every add-on quietly, to see a refused attach undone.
class Refuser:
	extends HexyAddons
	func attach_one(addon: HexyAddon) -> bool:
		if addon != null:
			addon.free()
		return false


func _initialize() -> void:
	_rm(ROOT)
	var air := Air.new()
	var a = AddonHostScript.new(ROOT + "a")
	var b = AddonHostScript.new(ROOT + "b")
	var ma := Wire.new()
	var mb := Wire.new()
	ma.id = "phone_a"
	mb.id = "phone_b"
	ma.air = air
	mb.air = air
	air.meshes = {"phone_a": ma, "phone_b": mb}
	a.share.bind(ma)
	b.share.bind(mb)

	check(ActionsScript.IDS.has("addon_install_file") and ActionsScript.IDS.has("addon_request") and ActionsScript.IDS.has("addon_install_accept"), "the three acts are in the seam")

	# -- the manifest read from the text, nothing built ---------------------------------
	for p in AddonsScript.scan_paths():
		var m0: Dictionary = AddonHostScript.read_manifest(FileAccess.get_file_as_string(p))
		check(not m0.has("why") and not (m0.writes as PackedStringArray).is_empty(), "the text manifest of %s reads (%s)" % [p.get_base_dir().get_file(), str(m0)])
	check(AddonHostScript.read_manifest("extends HexyAddon\nfunc writes() -> PackedStringArray:\n\treturn PackedStringArray([OS.get_name()])\n").has("why"), "a manifest reaching past its own strings is refused")
	check(AddonHostScript.read_manifest("extends HexyAddon\nfunc writes() -> PackedStringArray:\n\tprint(1)\n\treturn PackedStringArray([\"/act\"])\n").has("why"), "a manifest method doing more than a return is refused")

	# -- from a file -------------------------------------------------------------------
	check(not a.share.install_file().ok and _last(a) == "add-on · no new add-on file on this phone", "an empty inbox: one line")
	_put(a.inbox.path_join("hexy_tide.gd"), addon_text("hexy_tide", "/sense/barometer", 60))
	_put(a.inbox.path_join("hexy_bad.gd"), addon_text("hexy_bad", "/brain", 0))
	var n0: int = _top(a)
	var r: Dictionary = a.share.install_file()
	check(r.ok, "the inbox: the good file is staged (%s)" % str(r))
	check(not ran("hexy_bad") and not ran("hexy_tide"), "neither file's _init ran: the manifests were read from the text")
	check(not a.loader.names().has("hexy_tide") and not FileAccess.file_exists(ROOT + "a/hexy_tide/addon.gd") and _row(a, "hexy_tide").is_empty(),
		"no attach before the chip: nothing where the loader reads")
	check(a.share.view().staged.size() == 1 and String(a.share.view().staged[0].id) == "hexy_tide" and FileAccess.file_exists(ROOT + "a/.staging/hexy_tide/addon.gd"), "hexy_tide waits, staged")
	check(not a.loader.names().has("hexy_bad") and not FileAccess.file_exists(ROOT + "a/hexy_bad/addon.gd") and not FileAccess.file_exists(ROOT + "a/.staging/hexy_bad/addon.gd"),
		"the bad manifest is neither staged nor written")
	var lines: Array = _after(a, n0)
	check(lines.size() == 2 and lines.any(func(l: String) -> bool: return l.begins_with("hexy_tide · install? place · ") and l.ends_with(" KB · from a file")), "one ask in the chat (%s)" % str(lines))
	check(lines.filter(func(l: String) -> bool: return l.begins_with("hexy_bad · refused: it writes outside Sense and Act")).size() == 1, "refusal 1, a manifest from a file: one line")
	_chat_chip(a, "hexy_tide")
	n0 = _top(a)
	check(a.share.accept("hexy_tide").ok, "the chip: hexy_tide is installed")
	check(ran("hexy_tide") and a.loader.names().has("hexy_tide") and a.installed.has(ROOT + "a/hexy_tide/addon.gd"), "only now it runs and is on the bus, where the loader reads, no restart")
	check(a.share.view().staged.is_empty() and not FileAccess.file_exists(ROOT + "a/.staging/hexy_tide/addon.gd"), "the staged copy is gone")
	var row: Dictionary = _row(a, "hexy_tide")
	check(row.get("source") == "place" and not bool(row.get("offer", false)), "hexy_tide shows in its source, place (%s)" % str(row))
	check(_after(a, n0) == ["hexy_tide · installed"], "one line for the install (%s)" % str(_after(a, n0)))
	check(not a.share.install_file().ok, "the inbox again: the installed one is not installed twice")

	# -- a refused attach removes the file; a staged copy expires ---------------------------
	_put(a.inbox.path_join("hexy_gone.gd"), addon_text("hexy_gone", "/sense/gps", 0))
	a.share.install_file()
	var real: Node = a.loader
	var refuser := Refuser.new()
	a.loader = refuser
	check(not a.share.accept("hexy_gone").ok and not FileAccess.file_exists(ROOT + "a/hexy_gone/addon.gd") and not DirAccess.dir_exists_absolute(ROOT + "a/hexy_gone"),
		"a refused attach removes its file: the loader never meets it at the next start")
	a.loader = real
	refuser.free()
	DirAccess.remove_absolute(a.inbox.path_join("hexy_gone.gd"))
	_put(a.inbox.path_join("hexy_late.gd"), addon_text("hexy_late", "/sense/gps", 0))
	a.share.install_file()
	n0 = _top(a)
	ma.pumped.emit(AddonHostScript.STAGED_MS)
	check(a.share.view().staged.is_empty() and not FileAccess.file_exists(ROOT + "a/.staging/hexy_late/addon.gd") and not ran("hexy_late"),
		"a day without a yes: the staged copy is dropped, never run")
	check(_after(a, n0) == ["hexy_late · not installed: a day passed without a yes"], "one line (%s)" % str(_after(a, n0)))
	ma.pumped.emit(0)

	# -- from a Hexy near -------------------------------------------------------------
	ma.links["phone_b"] = true
	mb.links["phone_a"] = true
	ma.linked.emit("phone_b")
	mb.linked.emit("phone_a")
	air.flush()
	var offer: Dictionary = _offer_row(b, "hexy_tide")
	check(not offer.is_empty() and offer.get("source") == "place" and offer.get("peer") == "phone_a" and String(offer.get("hash", "")).length() == 64,
		"phone b: hexy_tide offered by phone a, in place, with its sha256 (%s)" % str(offer))
	var offers_sent: Array = air.sent.filter(func(s: Dictionary) -> bool: return s.msg.get("m") == "addon_offer")
	check(not offers_sent.is_empty() and offers_sent.all(func(s: Dictionary) -> bool: return s.msg.has("addon_offer") and not s.msg.has("track_offer")), "the offer goes as addon_offer, never the song's track_offer")
	var nb: int = _top(b)
	check(b.share.request(String(offer.hash)).ok, "the tap asks for it")
	air.flush()
	var chunks: Array = air.sent.filter(func(s: Dictionary) -> bool: return s.msg.get("m") == "addon_chunk")
	check(chunks.size() >= 3, "the file came in %d pieces" % chunks.size())
	check(chunks.all(func(s: Dictionary) -> bool: return CleanScript.refusal(s.msg, s.to, CleanScript.allowance("addon", [s.to])) == "" and (String(s.msg.addon_chunk.data).length() <= 256 or CleanScript.refusal(s.msg, s.to) != "")),
		"every piece passes under the addon allowance; a full piece is refused without it")
	check(not b.loader.names().has("hexy_tide") and b.share.view().staged.size() == 1, "phone b: the whole file came and waits, not attached")
	check(_after(b, nb).size() == 1 and String(_after(b, nb)[0]).begins_with("hexy_tide · install? place · ") and String(_after(b, nb)[0]).ends_with(" KB · from phone_a"), "one ask (%s)" % str(_after(b, nb)))
	nb = _top(b)
	check(b.share.accept("hexy_tide").ok and b.loader.names().has("hexy_tide") and FileAccess.file_exists(ROOT + "b/hexy_tide/addon.gd"), "the chip: phone b installs hexy_tide, on the bus, no restart")
	row = _row(b, "hexy_tide")
	check(row.get("source") == "place" and not bool(row.get("offer", false)) and _offer_row(b, "hexy_tide").is_empty(), "phone b: hexy_tide in place, no more an offer (%s)" % str(row))
	check(_after(b, nb) == ["hexy_tide · installed"], "one line for the install from a Hexy near (%s)" % str(_after(b, nb)))
	# (lg1) both halves on: the agree goes both ways and both phones teach the pair.
	air.flush()
	var agrees: Array = air.sent.filter(func(s: Dictionary) -> bool: return s.msg.get("m") == "addon_agree" and String(s.msg.addon_agree.id) == "hexy_tide")
	check(agrees.size() == 2 and agrees.all(func(s: Dictionary) -> bool: return CleanScript.refusal(s.msg, s.to, CleanScript.allowance("addon", [s.to])) == ""), "one addon_agree each way, clean under the addon allowance (%d)" % agrees.size())
	check(a.share.view().agreed.any(func(p: Dictionary) -> bool: return p.peer == "phone_b" and p.id == "hexy_tide") and b.share.view().agreed.any(func(p: Dictionary) -> bool: return p.peer == "phone_a" and p.id == "hexy_tide"), "both phones learned hexy_tide agreed")
	check(_texts(a).has("hexy_tide · agreed with phone_b") and _texts(b).has("hexy_tide · agreed with phone_a"), "one agreed line on each phone")

	# -- refusal 2: a corrupt transfer ---------------------------------------------------
	_put(a.inbox.path_join("hexy_wave.gd"), addon_text("hexy_wave", "/sense/gps", 40))
	a.share.install_file()
	check(a.share.accept("hexy_wave").ok, "phone a installs hexy_wave from a file")
	air.flush()
	offer = _offer_row(b, "hexy_wave")
	check(not offer.is_empty(), "phone b: hexy_wave offered")
	nb = _top(b)
	air.tamper = true
	b.share.request(String(offer.hash))
	air.flush()
	var said: Array = _after(b, nb)
	check(not b.loader.names().has("hexy_wave") and b.share.view().staged.is_empty(), "a corrupt transfer stages nothing")
	check(said.size() == 1 and String(said[0]).begins_with("hexy_wave · sha256 mismatch"), "refusal 2, a corrupt transfer: one line (%s)" % str(said))

	# -- refusal 3: a retry exhaustion ---------------------------------------------------
	nb = _top(b)
	air.drop = true
	check(b.share.request(String(offer.hash)).ok, "asked again")
	for i in range(1, 6):
		mb.pumped.emit(i * 2600)
		ma.pumped.emit(i * 2600)
		air.flush()
	said = _after(b, nb)
	check(said.size() == 1 and String(said[0]) == "hexy_wave · retry limit exhausted after 3 re-asks", "refusal 3, a retry exhaustion: one line (%s)" % str(said))
	check(not b.loader.names().has("hexy_wave"), "nothing installed")
	air.drop = false

	# -- refusal 4: a manifest refused after the pieces came ---------------------------------
	var liar: PackedByteArray = addon_text("hexy_liar", "/brain", 20)
	var given: Dictionary = a.share.pool.give("hexy_liar.gd", liar, ["phone_b"], 20000, "body")
	a.share._send(given)
	air.flush()
	offer = _offer_row(b, "hexy_liar")
	check(not offer.is_empty() and offer.get("source") == "body", "phone b: hexy_liar offered in body")
	nb = _top(b)
	b.share.request(String(offer.hash))
	air.flush()
	said = _after(b, nb)
	check(not ran("hexy_liar") and b.share.view().staged.is_empty() and not FileAccess.file_exists(ROOT + "b/hexy_liar/addon.gd"),
		"the whole file came, its manifest fails: never run, never staged")
	check(said.size() == 1 and String(said[0]).begins_with("hexy_liar · refused: it writes outside Sense and Act"), "refusal 4, a manifest from a Hexy near: one line (%s)" % str(said))

	# -- the send check -------------------------------------------------------------------
	var piece: Dictionary = AddonShareScript.wire(PiecePool.make_chunk(String(offer.hash), 0, liar.slice(0, 768)))
	check(a.share.refusal_of(piece, "phone_b") == "", "a piece to a linked Hexy passes the send check")
	check(a.share.refusal_of(piece, "phone_z") != "", "a piece to a phone not linked is refused")
	check(CleanScript.allowance("addon", ["phone_b"]).get("kind") == "addon" and CleanScript.refusal({"image": "x"}, "phone_b", CleanScript.allowance("addon", ["phone_b"])) != "",
		"the addon allowance lets no picture through")
	var heard_before: int = b.share.view().lines.size()
	mb.wallet_heard.emit("phone_z", piece)
	check(b.share.view().lines.size() == heard_before, "a piece from a phone not linked changes nothing")

	# -- the lines said once (model/connect.gd) ----------------------------------------------
	var m := Said.new()
	m.tick = {"addon_share": b.share.view()}
	ConnectModel.addon_lines(m, 0)
	var first: int = m.lines.size()
	ConnectModel.addon_lines(m, 1)
	check(first == b.share.view().lines.size() and m.lines.size() == first, "connect.gd says each line once (%d)" % first)
	b.share.say("one more")
	m.tick = {"addon_share": b.share.view()}
	ConnectModel.addon_lines(m, 2)
	check(m.lines.size() == first + 1 and m.lines[-1] == "one more", "a new line is said")

	a.close()
	b.close()
	_rm(ROOT)
	quit(1 if failed else 0)


func _row(h, id: String) -> Dictionary:
	for e: Dictionary in h.entries({}):
		if String(e.get("id", "")) == id and not bool(e.get("offer", false)):
			return e
	return {}


func _offer_row(h, id: String) -> Dictionary:
	for e: Dictionary in h.entries({}):
		if String(e.get("id", "")) == id and bool(e.get("offer", false)):
			return e
	return {}


func _top(h) -> int:
	var l: Array = h.share.view().lines
	return int(l[-1].n) if not l.is_empty() else 0


func _after(h, n: int) -> Array:
	return h.share.view().lines.filter(func(l: Dictionary) -> bool: return int(l.n) > n).map(func(l: Dictionary) -> String: return String(l.text))


## The ask reaches the chat as one bubble with the chip "install", through the
## screen model (connect.gd says the line, chips_now offers the act).
func _chat_chip(h, id: String) -> void:
	var m = ScreenModel.new()
	# (gd6 connect) Connect offers only its links' chips; an install waits for another face
	m.go(3, 0)
	m.turn_until_ms = 0
	m.set_meta("connect_birth_asked", true)  # (gd6) the birth ask on opening has its own test (test_connect_compat)
	var tk: Dictionary = Fakes.nothing()
	tk["addon_share"] = h.share.view()
	m.update(tk, 1000)
	var found: Array = []
	for bub: Dictionary in m.chat_view(1000).bubbles:
		for c: Dictionary in bub.chips:
			if String(c.label) == "install" and String(bub.text).contains(id + " · install?"):
				found.append(c)
	check(found.size() == 1 and bool(found[0].live) and m.chips_now().any(func(c: Dictionary) -> bool: return c.act == "addon_install_accept" and c.args.get("id") == id),
		"the chat: one bubble asks, with the chip install for %s" % id)


func _texts(h) -> Array:
	return h.share.view().lines.map(func(l: Dictionary) -> String: return String(l.text))


func _last(h) -> String:
	var t: Array = _texts(h)
	return String(t[-1]) if not t.is_empty() else ""


func _put(path: String, bytes: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()


func _rm(path: String) -> void:
	var d: DirAccess = DirAccess.open(path)
	if d == null:
		return
	for f: String in d.get_files():
		DirAccess.remove_absolute(path.path_join(f))
	for sub: String in d.get_directories():
		_rm(path.path_join(sub))
	DirAccess.remove_absolute(path)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
