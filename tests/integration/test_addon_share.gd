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
	var t: String = "extends HexyAddon\n## %s: a test add-on.\n" % id
	for i in range(pad):
		t += "## a line of padding, so the file travels in several pieces %d\n" % i
	t += "func writes() -> PackedStringArray:\n\treturn PackedStringArray([\"%s\"])\n" % writes
	t += "func version() -> String:\n\treturn \"1\"\n"
	return t.to_utf8_buffer()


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

	check(ActionsScript.IDS.has("addon_install_file") and ActionsScript.IDS.has("addon_request"), "the two acts are in the seam")

	# -- from a file ---------------------------------------------------------------
	check(not a.share.install_file().ok and _last(a) == "add-on · no new add-on file on this phone", "an empty inbox: one line")
	_put(a.inbox.path_join("hexy_tide.gd"), addon_text("hexy_tide", "/sense/barometer", 60))
	_put(a.inbox.path_join("hexy_bad.gd"), addon_text("hexy_bad", "/brain", 0))
	var n0: int = a.share.view().lines.size()
	var r: Dictionary = a.share.install_file()
	check(r.ok, "the inbox: the good file is installed (%s)" % str(r))
	check(a.loader.names().has("hexy_tide") and a.installed.has(ROOT + "a/hexy_tide/addon.gd"), "hexy_tide is on the bus at once, where the loader reads")
	var row: Dictionary = _row(a, "hexy_tide")
	check(row.get("source") == "place" and not bool(row.get("offer", false)), "hexy_tide shows in its source, place (%s)" % str(row))
	check(not a.loader.names().has("hexy_bad") and not FileAccess.file_exists(ROOT + "a/hexy_bad/addon.gd"), "the bad manifest attaches nothing and writes nothing")
	var lines: Array = _texts(a).slice(n0)
	check(lines.size() == 2 and lines.has("hexy_tide · installed from a file"), "one line for the install (%s)" % str(lines))
	check(lines.filter(func(l: String) -> bool: return l.begins_with("hexy_bad · refused: it writes outside Sense and Act")).size() == 1, "refusal 1, a manifest from a file: one line")
	check(b.loader.names().is_empty() or not b.loader.names().has("hexy_tide"), "phone b lacks hexy_tide")
	check(not a.share.install_file().ok, "the inbox again: the installed one is not installed twice")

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
	var nb: int = b.share.view().lines.size()
	check(b.share.request(String(offer.hash)).ok, "the tap asks for it")
	air.flush()
	var chunks: Array = air.sent.filter(func(s: Dictionary) -> bool: return s.msg.get("m") == "addon_chunk")
	check(chunks.size() >= 3, "the file came in %d pieces" % chunks.size())
	check(chunks.all(func(s: Dictionary) -> bool: return CleanScript.refusal(s.msg, s.to, CleanScript.allowance("addon", [s.to])) == "" and (String(s.msg.addon_chunk.data).length() <= 256 or CleanScript.refusal(s.msg, s.to) != "")),
		"every piece passes under the addon allowance; a full piece is refused without it")
	check(b.loader.names().has("hexy_tide") and FileAccess.file_exists(ROOT + "b/hexy_tide/addon.gd"), "phone b: hexy_tide installed and on the bus, no restart")
	row = _row(b, "hexy_tide")
	check(row.get("source") == "place" and not bool(row.get("offer", false)) and _offer_row(b, "hexy_tide").is_empty(), "phone b: hexy_tide in place, no more an offer (%s)" % str(row))
	check(_texts(b).slice(nb) == ["hexy_tide · installed from phone_a"], "one line for the install from a Hexy near (%s)" % str(_texts(b).slice(nb)))

	# -- refusal 2: a corrupt transfer ---------------------------------------------------
	_put(a.inbox.path_join("hexy_wave.gd"), addon_text("hexy_wave", "/sense/gps", 40))
	check(a.share.install_file().ok, "phone a installs hexy_wave from a file")
	air.flush()
	offer = _offer_row(b, "hexy_wave")
	check(not offer.is_empty(), "phone b: hexy_wave offered")
	nb = b.share.view().lines.size()
	air.tamper = true
	b.share.request(String(offer.hash))
	air.flush()
	var said: Array = _texts(b).slice(nb)
	check(not b.loader.names().has("hexy_wave") and not FileAccess.file_exists(ROOT + "b/hexy_wave/addon.gd"), "a corrupt transfer installs nothing")
	check(said.size() == 1 and String(said[0]).begins_with("hexy_wave · sha256 mismatch"), "refusal 2, a corrupt transfer: one line (%s)" % str(said))

	# -- refusal 3: a retry exhaustion ---------------------------------------------------
	nb = b.share.view().lines.size()
	air.drop = true
	check(b.share.request(String(offer.hash)).ok, "asked again")
	for i in range(1, 6):
		mb.pumped.emit(i * 2600)
		ma.pumped.emit(i * 2600)
		air.flush()
	said = _texts(b).slice(nb)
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
	nb = b.share.view().lines.size()
	b.share.request(String(offer.hash))
	air.flush()
	said = _texts(b).slice(nb)
	check(not b.loader.names().has("hexy_liar") and not FileAccess.file_exists(ROOT + "b/hexy_liar/addon.gd"), "the whole file came, its manifest fails: nothing attaches")
	check(said.size() == 1 and String(said[0]).begins_with("hexy_liar · refused: it writes outside Sense and Act"), "refusal 4, a manifest from a Hexy near: one line (%s)" % str(said))

	# -- the send check -------------------------------------------------------------------
	var piece: Dictionary = AddonShareScript.wire(TrackPool.make_chunk(String(offer.hash), 0, liar.slice(0, 768)))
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
