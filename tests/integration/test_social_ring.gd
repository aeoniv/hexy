extends SceneTree
## OWN TEST (b205c, mock v7): Connect, Share and Reflect on the ring.
##   CONNECT  every dot carries a bond ring; the Hexy followed (touched, else nearest) gets the gold
##            line and hot / cold from its distance; touching a dot fills the ring with its remote
##            acts, a cell sends the act to THAT Hexy through the one sender (P2P door); meeting a
##            Hexy marks the journey's next person step done for Reflect
##   SHARE    the stage and six seats in the disc; the six acts on the ring (tap = select, again =
##            start); an ask from another phone: the gold dot on every other face, Hexy flies, the
##            chat asks yes / no on every face; yes joins on Share, no hides it
##   REFLECT  12 phases (now, next window), 64 steps (done lit), you, the Sun and the Moon; layer
##            rings say codon / centre / nerve; the cast in the middle; the step's tasks go to faces
##   every face prints its hexy proof line

const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const SR = preload("res://scripts/integration/model/social_ring.gd")
const Journey = preload("res://scripts/logic/q6/journey.gd")
const KingWen = preload("res://scripts/logic/q6/king_wen.gd")
const Proof = preload("res://scripts/logic/floor/proof.gd")
const SocialDraw = preload("res://ui/faces/social_draw.gd")

var failed: bool = false


class Rec:
	extends RefCounted
	var calls: Array = []

	func act(id: String, args: Dictionary) -> Dictionary:
		calls.append([id, args])
		return {"ok": true, "reason": ""}


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _peer(id: String) -> Dictionary:
	return {"id": id, "name": "hexy-" + id, "ring": "here", "band": "here", "bearing": null, "wedge": 0, "hexagram": null, "d": null,
		"linked": true, "hops": 1, "direct": true, "via": "", "skills": [], "near_s": 12.0, "last_seen_ms": 0}


func _tick(together: Variant, extra: Dictionary = {}) -> Dictionary:
	var tk: Dictionary = Fakes.nothing()
	tk["mesh"] = {"state": "on", "why": null, "allow": false}
	tk.merge({"peers": [_peer("b998aa11"), _peer("65d8bb22")], "records": [], "events": [],
		"wallet": {"balance": 3, "entries": [], "holds": {"skills": 1, "coins": 3, "history_hours": 0}}, "exchange": null,
		"X": 5, "together": together, "together_seams": {"song": {"ready": true}, "shot": {"ready": true}}}, true)
	tk.merge(extra, true)
	return tk


func _model(rec: Object, tk: Dictionary, state: int) -> Object:
	var m = ScreenModel.new()
	m.ring = rec
	m.set_meta("journey_hour", 3)  # phase 1, Ordinary World
	m.update(tk, 1000)
	m.state = state
	if m.birth_ask.active():
		m.send("later", 1001)  # (the birth asked on opening Connect: let go, it keeps the chat's last line)
	m.turn_steps = []
	m.turn_until_ms = 0
	m.ring_refresh()
	return m


func _face(path: String, v: Dictionary) -> Object:
	var f = (load(path) as GDScript).new()
	f.size = Vector2(400, 400)
	f.u = 1.0
	f.view = v
	f.build(v)
	return f


func _proofs(from: int, word: String) -> Array:
	var out: Array = []
	for i in range(from, Proof.tail.size()):
		if String(Proof.tail[i]).contains(word):
			out.append(String(Proof.tail[i]))
	return out


## The phone's path: wake (state 1, the radar at rest), a tick with one Hexy linked directly (no
## distance yet), the blip tapped through face_tap, then a ring cell tapped through face_tap.
func _home() -> void:
	var rec := Rec.new()
	var t: Dictionary = {"phase": "idle", "kind": null, "lines": [], "ranges": {}}
	var tk: Dictionary = _tick(t)
	tk["peers"] = [_peer("b99829ee")]
	var m = ScreenModel.new()
	m.ring = rec
	m.set_meta("journey_hour", 3)
	m.wake(500)
	var mark: int = Proof.tail.size()
	m.update(tk, 1000)
	if m.birth_ask.active():
		m.send("later", 1001)
	check(int(m.state) == 1, "home: the app rests on 01 (state %d)" % int(m.state))
	m.update(tk, 1500)
	var cp: Array = _proofs(mark, "connect7 dots=")
	check(not cp.is_empty() and String(cp[-1]).contains("b99829ee:?:") and String(cp[-1]).contains("target=b99829ee"),
		"home: proof connect7 prints (%s)" % (String(cp[-1]) if not cp.is_empty() else "none"))
	check(not _proofs(mark, "journey_meet hex=").is_empty() and not _proofs(mark, "peer=b99829ee").is_empty(),
		"home: a Hexy linked directly and here: journey_meet")
	var sent: Array = []
	m.set_meta("remote_send", func(action: String, peer: String) -> Dictionary:
		sent.append([action, peer])
		return {"ok": true, "reason": "", "to": peer})
	m.face_tap({"do": "peer", "id": "b99829ee"}, 2000)
	m.update(tk, 2100)
	var ids: Array = m.ring_cells().map(func(c): return String(c.id))
	check(ids == ["remote:vibrate", "remote:sound", "remote:torch", "remote:photo", "remote:chat"],
		"home: a touched Hexy fills the ring with its remote acts (%s)" % str(ids))
	var chips: Array = []
	for bb: Dictionary in m.chat_view(2100).get("bubbles", []):
		for c: Dictionary in bb.get("chips", []):
			if String(c.id).begins_with("peer|"):
				chips.append(String(c.label))
	check(not chips.has("chat") and not chips.has("leave"), "home: the chat chips do not repeat the ring's acts (%s)" % str(chips))
	var g: Dictionary = m.guide_view()
	check(String(g.get("face", "")) == "connect" and String(g.get("text", "")) == SR.connect_line(m) and (g.get("chips", []) as Array).map(func(c): return String(c.label)) == ["match", "together"],
		"home: Hexy's one line follows the touched Hexy, with match and together (%s)" % String(g.get("text", "")))
	var mk2: int = Proof.tail.size()
	m.face_tap({"do": "ring_cell", "id": "remote:vibrate"}, 2200)
	check(sent == [["vibrate", "b99829ee"]], "home: the cell sends buzz to the touched Hexy (%s)" % str(sent))
	check(not _proofs(mk2, "connect_remote to=b99829ee action=vibrate ok=true").is_empty(), "home: proof connect_remote")
	m.update(tk, 2300)
	var cp2: Array = _proofs(mark, "connect7 dots=")
	check(not cp2.is_empty() and String(cp2[-1]).contains("remote=b99829ee"), "home: connect7 names the remote target")


## (Fold, build 71f9eda: share7 stage=shot here=2, the disc's stage showed plain rings) a shot
## lights the stage while it runs and a moment after: the three stage rings drawn gold.
## The face's gold stage rings (wide, unfilled circles in the stage's gold).
func _gold(f: Object) -> int:
	var n: int = 0
	for it: Dictionary in f.items:
		if String(it.type) == "circle" and not bool(it.filled) and float(it.width) >= 2.0:
			var c: Color = it.color
			if is_equal_approx(c.r, SocialDraw.GOLD.r) and is_equal_approx(c.g, SocialDraw.GOLD.g) and is_equal_approx(c.b, SocialDraw.GOLD.b):
				n += 1
	return n


func _stage() -> void:
	var rec := Rec.new()
	var shot: Dictionary = {"phase": "running", "kind": "shot", "by": "", "roster": ["b998aa11"], "lines": []}
	var idle: Dictionary = {"phase": "idle", "kind": null, "lines": []}
	var m = _model(rec, _tick(shot), 6)
	m.update(_tick(shot), 2000)
	m.state = 6
	var f1 = _face("res://ui/faces/face_share.gd", m.face_view(6))
	check(String(m.face_view(6).v7.stage) == "shot" and _gold(f1) == 3,
		"a shot running: the three stage rings are gold (%d, %s)" % [_gold(f1), String(f1.get_meta("drawn7", ""))])
	m.update(_tick(idle), 2000 + SR.STAGE_HOLD_MS - 500)
	m.state = 6
	var f2 = _face("res://ui/faces/face_share.gd", m.face_view(6))
	check(_gold(f2) == 3, "the shot just ended: the stage stays lit a moment (%d)" % _gold(f2))
	m.update(_tick(idle), 2000 + SR.STAGE_HOLD_MS + 1500)
	m.state = 6
	var f3 = _face("res://ui/faces/face_share.gd", m.face_view(6))
	check(_gold(f3) == 0 and String(f3.get_meta("drawn7", "")).begins_with("share7 stage=none"), "then the stage is dark again")


## (Fold, 63ce972) the peer is known first by its endpoint (found: link:UZL8, not yet proven), then
## by its hexy id; its hexy row has not set direct / linked yet, but the link is up (found's hexy):
## buzz sent "not_linked_yet" and the match / together chips never showed under Hexy's line.
func _endpoint() -> void:
	var rec := Rec.new()
	var t: Dictionary = {"phase": "idle", "kind": null, "lines": [], "ranges": {"b99829ee": {"m": 2.1, "at_ms": 0}}}
	var row: Dictionary = _peer("b99829ee")
	row["linked"] = false
	row["direct"] = false
	var tk: Dictionary = _tick(t, {"found": [{"id": "link:UZL8", "hexy": "", "found_ms": 0}]})
	tk["peers"] = []
	var m = ScreenModel.new()
	m.ring = rec
	m.set_meta("journey_hour", 3)
	m.wake(500)
	m.update(tk, 1000)
	if m.birth_ask.active():
		m.send("later", 1001)
	var tk2: Dictionary = _tick(t, {"found": [{"id": "link:UZL8", "hexy": "b99829ee", "found_ms": 0}]})
	tk2["peers"] = [row]
	m.update(tk2, 1500)
	var sent: Array = []
	m.set_meta("remote_send", func(action: String, peer: String) -> Dictionary:
		sent.append([action, peer])
		return {"ok": true, "reason": "", "to": peer})
	m.face_tap({"do": "peer", "id": "b99829ee"}, 2000)
	m.update(tk2, 2100)
	check(bool(m.ring_cells()[0].get("fill", false)), "endpoint then hexy id: the remote cells are live (link up)")
	var mk: int = Proof.tail.size()
	m.face_tap({"do": "ring_cell", "id": "remote:vibrate"}, 2200)
	check(sent == [["vibrate", "b99829ee"]] and not _proofs(mk, "connect_remote to=b99829ee action=vibrate ok=true").is_empty(),
		"endpoint then hexy id: buzz is sent (%s)" % str(sent))
	m.update(tk2, 2300)
	var g: Dictionary = m.guide_view()
	var labels: Array = (g.get("chips", []) as Array).map(func(c): return String(c.label))
	check(labels == ["match", "together"], "Hexy's line under the touched Hexy carries match and together (%s)" % str(labels))
	var shown: Array = []
	for bb: Dictionary in m.chat_view(2300).get("bubbles", []):
		for c: Dictionary in bb.get("chips", []):
			shown.append(String(c.id))
	check(shown.has("guide|match") and shown.has("guide|together") and not shown.any(func(i: String) -> bool: return i.begins_with("peer|")),
		"the chips ride on the last line the chat shows, once (%s)" % str(shown))
	rec.calls.clear()
	m.chip_pressed("guide|together", 2400)
	var tl: Array = []
	for bb: Dictionary in m.chat_view(2400).get("bubbles", []):
		for c: Dictionary in bb.get("chips", []):
			if String(c.id).begins_with("together|"):
				tl.append(String(c.label))
	check(not tl.is_empty(), "together: Hexy asks what, the choices as chips (%s)" % str(tl))


func _initialize() -> void:
	_endpoint()
	_stage()
	var idle: Dictionary = {"phase": "idle", "kind": null, "lines": [], "ranges": {"b998aa11": {"m": 2.0, "at_ms": 0}, "65d8bb22": {"m": 6.0, "at_ms": 0}}}
	var rec := Rec.new()
	var tk: Dictionary = _tick(idle, {"match": {"b998aa11": {"result": {"sun_figure_distance": 2, "sun_line_distance": 1}}}})
	var m = _model(rec, tk, 5)
	m.update(tk, 1500)  # Connect's first tick: the distances heard

	# ── LIVE (mock v7): its own line, from the real readings: the camera granted and no body ->
	# the invitation; a body seen (the fresh pose) -> "I see you. Wave at me!"
	var LR: GDScript = load("res://scripts/integration/model/live_ring.gd")
	var lv = _model(Rec.new(), _tick(idle, {"permissions": {"sight": "granted"}}), 2)
	lv.update(_tick(idle, {"permissions": {"sight": "granted"}}), 1700)
	lv.state = 2
	check(String(LR.guide(lv).get("text", "")) == LR.INVITE_LINE, "Live, no body: '%s' (%s)" % [LR.INVITE_LINE, str(LR.guide(lv))])
	var pose := PackedFloat32Array()
	pose.resize(33 * 4)
	pose.fill(0.5)
	load("res://scripts/integration/gesture_skill.gd").of(lv).feed_pose(pose, 1700)
	check(String(LR.guide(lv).get("text", "")) == "I see you. Wave at me!", "Live, a body seen: 'I see you. Wave at me!' (%s)" % str(LR.guide(lv)))
	lv.update(_tick(idle, {"permissions": {"sight": "granted"}}), 3000)
	check(String(LR.guide(lv).get("text", "")) == LR.INVITE_LINE, "the body gone (pose stale): the invitation again")

	# ── CONNECT ──
	# (mock v7) Connect's own line: with someone near the real reading (name · distance · bond)
	check(String(m.guide_view().text).contains(" m") and String(m.guide_view().text).contains("bond 67%"), "near: the radar line (%s)" % String(m.guide_view().text))
	var lone = _model(Rec.new(), _tick(idle, {"peers": []}), 5)
	lone.update(_tick(idle, {"peers": []}), 1500)
	lone.state = 5
	check(String(lone.guide_view().text) == SR.ALONE_LINE, "nobody near, the mesh on: '%s' (%s)" % [SR.ALONE_LINE, str(lone.guide_view())])
	var off_tk: Dictionary = _tick(idle, {"peers": []})
	off_tk["mesh"] = {"state": "absent", "why": null, "allow": false}
	lone.update(off_tk, 1600)
	check(lone.guide_view().is_empty(), "the mesh off: no line (silence)")
	var v: Dictionary = m.face_view(5)
	var v7: Dictionary = v.get("v7", {})
	check((v7.dots as Dictionary).size() == 2 and absf(float(v7.dots["b998aa11"].bond) - 4.0 / 6.0) < 0.01 and v7.dots["65d8bb22"].bond == null,
		"every dot carries its bond (match agreed 4 of 6 lines; none for the other)")
	check(String(v7.target) == "b998aa11", "nothing touched: the nearest Hexy is followed (%s)" % String(v7.target))
	check(m.ring_cells().is_empty(), "nothing touched: no remote cells")
	var f = _face("res://ui/faces/face_connect.gd", v)
	check(String(f.get_meta("drawn7", "")).begins_with("connect7 bonds=") and String(f.get_meta("drawn7", "")).contains("b998aa11:67"),
		"the radar draws a bond ring per dot (%s)" % String(f.get_meta("drawn7", "")))
	# hot / cold: closer is warmer, farther is colder
	idle.ranges["b998aa11"] = {"m": 1.2, "at_ms": 0}
	m.update(_tick(idle, {"match": tk.match}), 2000)
	check(SR.hot(m) == "warmer" and String(m.guide_view().text).contains("warmer"), "closer: warmer (%s)" % String(m.guide_view().text))
	idle.ranges["b998aa11"] = {"m": 3.0, "at_ms": 0}
	m.update(_tick(idle, {"match": tk.match}), 3000)
	check(SR.hot(m) == "colder", "farther: colder")
	check(String(m.guide_view().text).contains("3.0 m · colder · bond 67%"),
		"one line: name · distance · hot/cold · bond (%s)" % String(m.guide_view().text))
	# meeting: the journey's next person step done
	var done0: Array = m.get_meta("journey_done", [])
	check(done0.size() == 2 and SR.lens_of(int(done0[0])) == "person" and SR.lens_of(int(done0[1])) == "person",
		"meeting two Hexys near: two person steps done for Reflect (%s)" % str(done0))
	check(not _proofs(0, "journey_meet hex=%d peer=b998aa11" % int(done0[0])).is_empty(), "proof: journey_meet")
	# remote: touch a dot, the ring holds its acts, a cell sends it to that Hexy
	var sent: Array = []
	m.set_meta("remote_send", func(action: String, peer: String) -> Dictionary:
		sent.append([action, peer])
		return {"ok": true, "reason": "", "to": peer})
	m.face_tap({"do": "peer", "id": "65d8bb22"}, 4000)
	m.ring_refresh()
	var ids: Array = m.ring_cells().map(func(c): return String(c.id))
	check(ids == ["remote:vibrate", "remote:sound", "remote:torch", "remote:photo", "remote:chat"],
		"a touched Hexy: the ring holds its remote acts (%s)" % str(ids))
	check(String(m.face_view(5).v7.target) == "65d8bb22", "the touched Hexy is the one followed")
	var mark: int = Proof.tail.size()
	m.face_tap({"do": "ring_cell", "id": "remote:torch"}, 5000)
	check(sent == [["torch", "65d8bb22"]], "the cell sends the act to the touched Hexy (%s)" % str(sent))
	check(not _proofs(mark, "connect_remote to=65d8bb22 action=torch ok=true").is_empty(), "proof: connect_remote")
	m.ring_refresh()
	check(bool(m.ring_cells()[2].gold), "the act sent is gold")
	# (2026-12-07, owner) "hi": sent to that Hexy over the same P2P door, the chat opened here too
	mark = Proof.tail.size()
	rec.calls.clear()
	m.face_tap({"do": "ring_cell", "id": "remote:chat"}, 5100)
	check(sent == [["torch", "65d8bb22"], ["chat", "65d8bb22"]], "hi: the cell sends chat to the touched Hexy (%s)" % str(sent))
	check(not _proofs(mark, "connect_remote to=65d8bb22 action=chat ok=true why=-").is_empty(), "proof: connect_remote action=chat ok=true")
	check(rec.calls.any(func(c): return String(c[0]) == "together_chat" and String((c[1] as Dictionary).get("peer", "")) == "65d8bb22"),
		"hi: the chat with that Hexy opened here (%s)" % str(rec.calls))
	var sent_n: int = sent.size()
	m.set_meta("remote_send", func(action: String, peer: String) -> Dictionary:
		sent.append([action, peer])
		return {"ok": false, "reason": "too soon", "to": peer})
	mark = Proof.tail.size()
	m.face_tap({"do": "ring_cell", "id": "remote:chat"}, 5200)
	check(sent.size() == sent_n + 1 and not _proofs(mark, "connect_remote to=65d8bb22 action=chat ok=false why=too_soon").is_empty(),
		"hi: the proof carries the real send result (%s)" % str(_proofs(mark, "connect_remote")))
	m.update(_tick(idle, {"match": tk.match}), 6000)
	m.state = 5
	var cp: Array = _proofs(0, "connect7 dots=")
	check(not cp.is_empty() and String(cp[-1]).contains("65d8bb22:6.0:") and String(cp[-1]).contains("remote=65d8bb22"),
		"proof: connect7 dots with distance and bearing, the remote target (%s)" % (String(cp[-1]) if not cp.is_empty() else "none"))

	# ── HOME (build 71f9eda, Fold cover): the app wakes on 01, whose face IS Connect's radar
	# (cube_view.face_of(1) == 5). The ring, the line, the proof and the meeting run there too.
	_home()

	# ── SHARE ──
	m.state = 6
	m.ring_refresh()
	var sc: Array = m.ring_cells()
	check(sc.map(func(c): return String(c.id)) == ["rhythm", "song", "shot", "look", "live", "pay"], "the six acts on the ring")
	var sv: Dictionary = m.face_view(6)
	check((sv.v7.seats as Array).size() == 3 and bool(sv.v7.seats[0].me) and String(sv.v7.stage) == "", "seats: me and the two Hexys linked; no stage yet")
	var fs = _face("res://ui/faces/face_share.gd", sv)
	check(fs.hits.filter(func(h): return String(h.action.do) == "to").size() == 2 and fs.hits.filter(func(h): return String(h.action.do) == "share_cell").is_empty(),
		"the disc holds the seats (a seat picks a Hexy), not the act cells")
	check(String(fs.get_meta("drawn7", "")).begins_with("share7 stage=none"), "drawn: share7 (%s)" % String(fs.get_meta("drawn7", "")))
	m.face_tap({"do": "ring_cell", "id": "rhythm"}, 7000)
	check(String(m.get_meta("share_open", "")) == "rhythm", "a ring cell selects the act")
	rec.calls.clear()
	m.face_tap({"do": "ring_cell", "id": "rhythm"}, 7100)
	check(rec.calls.any(func(c): return String(c[0]) == "act_start"), "tapped again: the act starts (%s)" % str(rec.calls))
	var running: Dictionary = {"phase": "running", "kind": "rhythm", "by": "", "roster": ["b998aa11"], "lines": []}
	m.update(_tick(running), 8000)
	var sv2: Dictionary = SR.share_view(m)
	check(String(sv2.stage) == "rhythm" and int(sv2.here) == 2, "the stage lit, two seated (%s)" % str(sv2.proof))
	check(not _proofs(0, "share7 stage=rhythm here=2").is_empty(), "proof: share7 seats and stage")
	# an ask from another phone, seen on Reflect
	var offered: Dictionary = {"phase": "offered", "kind": null, "lines": [], "offer": {"kind": "song", "by": "65d8bb22"}}
	m.state = 7
	m.update(_tick(offered), 9000)
	check(m.waiting_elsewhere(), "an ask while away: the gold dot")
	var g: Dictionary = m.guide_view()
	check(String(g.text).ends_with(" asks: song together?") and (g.chips as Array).map(func(c): return c.label) == ["yes", "no"],
		"the chat asks yes / no on any face (%s)" % String(g.text))
	check(not _proofs(0, "share_ask kind=song by=65d8bb22 face=7").is_empty(), "proof: share_ask")
	rec.calls.clear()
	m.chip_pressed("guide|yes", 9100)
	check(int(m.state) == 6 and rec.calls.any(func(c): return String(c[0]) == "act_join"), "yes: Share in front, joined (%s)" % str(rec.calls))
	var offered2: Dictionary = {"phase": "offered", "kind": null, "lines": [], "offer": {"kind": "shot", "by": "b998aa11"}}
	m.update(_tick(offered2), 9200)
	# (2026-12-07, owner) the receiving phone always answers before its camera takes the picture
	check(String(m.guide_view().text).ends_with(" asks: shot together?") and (m.guide_view().chips as Array).map(func(c): return c.label) == ["yes", "no"],
		"a shot offered: yes / no asked (%s)" % String(m.guide_view().text))
	check(not _proofs(0, "shot_ask shown by=b998aa11").is_empty(), "proof: shot_ask shown")
	rec.calls.clear()
	m.chip_pressed("guide|no", 9300)
	m.ring_refresh()
	check(SR.ask(m).is_empty() and not m.waiting_elsewhere(), "no: the ask is gone")
	check(rec.calls.any(func(c): return String(c[0]) == "act_leave") and not rec.calls.any(func(c): return String(c[0]) == "act_join"),
		"no: the shot declined (act_leave), never joined (%s)" % str(rec.calls))
	check(not _proofs(0, "shot_ask no by=b998aa11").is_empty() and not _proofs(0, "shot_decline by=b998aa11").is_empty(), "proof: shot_ask no, shot_decline")
	# (2026-12-07, Fold on Share: a no to one shot hid the next; a [join] chip bypassed the ask)
	# the next shot asked by the same Hexy, the receiver already on Share: yes / no again, no join
	m.state = 6
	var mk3: int = Proof.tail.size()
	var offered3: Dictionary = {"phase": "idle", "kind": null, "lines": [], "offer": {"kind": "shot", "by": "b998aa11", "act": "ask:0000beef"}}
	m.update(_tick(offered3), 9400)
	m.state = 6
	var g3: Dictionary = m.guide_view()
	check(String(g3.text).ends_with(" asks: shot together?") and (g3.chips as Array).map(func(c): return c.label) == ["yes", "no"],
		"on Share, a new shot ask from the same Hexy: yes / no again (%s)" % String(g3.text))
	check(not _proofs(mk3, "shot_ask shown by=b998aa11 face=6").is_empty(), "proof: shot_ask shown face=6")
	var all_chips: Array = []
	for bb: Dictionary in m.chat_view(9400).get("bubbles", []):
		for c: Dictionary in bb.get("chips", []):
			all_chips.append(String(c.label))
	check(not all_chips.has("join"), "no [join] chip bypasses the shot's ask (%s)" % str(all_chips))
	rec.calls.clear()
	m.chip_pressed("guide|no", 9500)
	check(rec.calls.any(func(c): return String(c[0]) == "act_leave"), "no on an ask: declined (act_leave -> shot_no) (%s)" % str(rec.calls))
	# the starter waiting for a yes: Share's line says so, with stop; stop and back cancel the wait
	var waiting: Dictionary = {"phase": "idle", "kind": null, "lines": [], "offer": null,
		"shot_wait": {"id": "0000cafe", "peer": "65d8bb22", "name": "Fold"}}
	m.update(_tick(waiting), 9600)
	m.state = 6
	var gw: Dictionary = m.guide_view()
	check(String(gw.text) == "Shot · waiting for Fold to say yes." and (gw.chips as Array).map(func(c): return c.label) == ["stop", "back"],
		"the starter's line waits for the yes, with stop and back (%s %s)" % [String(gw.text), str((gw.chips as Array).map(func(c): return c.label))])
	rec.calls.clear()
	m.chip_pressed("guide|stop", 9700)
	check(rec.calls.any(func(c): return String(c[0]) == "act_stop"), "stop while waiting: the wait cancelled (act_stop) (%s)" % str(rec.calls))
	rec.calls.clear()
	m.chip_pressed("guide|back", 9800)
	check(rec.calls.any(func(c): return String(c[0]) == "act_stop"), "back while waiting: the wait cancelled too (%s)" % str(rec.calls))

	# ── REFLECT ──
	m.state = 7
	m.update(_tick(idle), 10000)
	m.state = 7
	var rv: Dictionary = m.face_view(7).v7
	check(int(rv.phase) == 1 and int(rv.next) == 2 and String(rv.phase_name) == "Ordinary World", "the clock's phase and the next window (%s)" % str(rv.phase))
	var you: Dictionary = SR.your_step(m)
	# (mock v7) under the centre number: the step's name and its own phase
	var yph: Dictionary = Journey.phases()[int(you.phase) - 1]
	check(String(rv.step_name) == "%d %s" % [int(you.hex), String(you.title)] and String(rv.step_phase) == "phase %d · %s" % [int(you.phase), String(yph.phase_name).to_lower()],
		"the centre: '%s' / '%s'" % [String(rv.step_name), String(rv.step_phase)])
	check(int(you.hex) != 31 or (String(rv.step_name) == "31 Influence" and String(rv.step_phase) == "phase 7 · approach to the cave"), "31: 'Influence', 'phase 7 · approach to the cave'")
	check(int(rv.you) == int(you.index) and (rv.done as Array).size() == done0.size(), "your step and the steps done (%d, %s)" % [int(rv.you), str(rv.done)])
	check(int(rv.sun) >= 0 and int(rv.sun) < 64 and int(rv.moon) >= 0 and int(rv.moon) < 64, "the Sun and the Moon on the 64 (%d, %d)" % [int(rv.sun), int(rv.moon)])
	var fr = _face("res://ui/faces/face_reflect.gd", m.face_view(7))
	var kinds: Array = fr.hits.map(func(h): return String(h.action.do))
	check(kinds.count("rf7_phase") == 12 and kinds.count("rf7_layer") == 3 and kinds.has("rf_line") and not kinds.has("rf_hour") and not kinds.has("rf_need"),
		"the wheel: 12 phases, 3 layer rings, the cast in the middle; no hours or needs cells")
	check(String(fr.get_meta("drawn7", "")).begins_with("reflect7 you="), "drawn: reflect7")
	var rp: Array = _proofs(0, "reflect7 step=")
	check(not rp.is_empty() and String(rp[-1]).contains("phase=1") and String(rp[-1]).contains("next=2"), "proof: reflect7 step, phase and forecast (%s)" % (String(rp[-1]) if not rp.is_empty() else "none"))
	m.face_tap({"do": "rf7_layer", "k": "codon"}, 11000)
	check(String(m.get_meta("reflect7_layer", "")) == "codon", "a layer ring tapped: Hexy says it")
	m.ring_refresh()
	var tasks: Array = m.ring_cells()
	check(not tasks.is_empty() and String(tasks[0].id) == "task:3" and bool(tasks[0].gold), "the step's first task is Teach (gold)")
	check(String(m.guide_view().text).begins_with("Step %d · %d" % [int(you.index) + 1, int(you.hex)]) and (m.guide_view().chips as Array).map(func(c): return c.label) == ["go", "cast", "why"],
		"one line: the step and its face; go, cast, why (%s)" % String(m.guide_view().text))
	m.face_tap({"do": "ring_cell", "id": "task:3"}, 12000)
	check(int(m.state) == 3 and String(m.get_meta("teach7_pick", "")) == "step:%d" % int(you.hex), "a task goes to its face: Teach on the step")
	quit(1 if failed else 0)
