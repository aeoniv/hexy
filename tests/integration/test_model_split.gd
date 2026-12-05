extends SceneTree
## OWN TEST (wire-s): THE SPLIT OF THE SCREEN MODEL BY FACE changed no behaviour.
##
## scripts/integration/screen_model.gd keeps the frame (navigation, the cube,
## the chat, the card shell, the 04 Save worker, the dials, the act seam) and
## all state; each face's view, taps and card live in a static file
## scripts/integration/model/<key>.gd (hexy live teach learn connect share
## reflect out).
##   golden   tests/golden/screen_views.json was written from the code BEFORE
##            the split (HEXY_WRITE_GOLDEN=1, see _write) and holds, on five
##            ticks (nothing; the fake backend's fields; the mesh on with a
##            recording; every field filled; a finished recording), in all eight
##            states: face_view, card_view, dials_view, chat_line, title; 07's
##            sections and each of 08's folds; and, for every tap id of every
##            face, every card accept / dismiss / swipe and every 08 action, the
##            answer, the chat line, the model's state and the backend's calls.
##            The code must equal it, number for number and word for word.
##   routing  no tap id is in two TAPS lists; each id goes to its own file; the
##            ids that stay shared stay in the model; "ring" goes by its key;
##            every id and every card kind has its branch in its file
##   cycle    no file under model/ loads the screen model or the ui
##
## To write the golden again after a change of a view that is meant (never to
## hide a move that was not): HEXY_WRITE_GOLDEN=1 through run1.sh on this file.

const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const GOLDEN: String = "res://tests/golden/screen_views.json"
const MODEL_DIR: String = "res://scripts/integration/model"
const FACES: PackedStringArray = ["hexy", "live", "teach", "learn", "connect", "share", "reflect", "out"]
const SHARED_IDS: PackedStringArray = ["download", "allow", "jump", "raise", "anchor", "say"]
const WRITE_ENV: String = "HEXY_WRITE_GOLDEN"
const GROUPS: PackedStringArray = ["Brain", "Dials", "Senses", "Add-ons · together", "Connect", "Voice and words", "Memory", "Corners", "Screen", "Leave", "Permissions", "human", "hexy", "remap"]

var failed: bool = false
var _t: int = 0
var _sm: Variant = ScreenModel


func _initialize() -> void:
	# (b186) the views read the one Clock (Reflect's wheel: the Sun, the Moon and the double-hour):
	# a fixed clock keeps the golden the same at any hour of the day
	Clock.use(Clock.fake(0, 1_790_000_000_000, 0))
	var snap: Dictionary = _snapshots()
	var review_path: String = OS.get_environment("HEXY_REVIEW_GOLDEN")
	if review_path != "":
		var review: FileAccess = FileAccess.open(review_path, FileAccess.WRITE)
		review.store_string(JSON.stringify(snap, "\t", true))
		review.close()
	if OS.get_environment(WRITE_ENV) == "1":
		_write(snap)
		print("probe: the host's constants through the instance: ", _probe())
		quit(1 if failed else 0)
		return
	_compare(snap)
	_test_routing()
	_test_files()
	check(_probe(), "a face file reads the host's constants and members through the instance (m.GAPS, m.STRUTS, m.tick)")
	quit(1 if failed else 0)


## --- the snapshots -------------------------------------------------------------------

func _ticks() -> Dictionary:
	var nothing: Dictionary = Fakes.nothing()
	var fb = Fakes.FakeBackend.new()
	var fake: Dictionary = nothing.duplicate()
	fake.merge(fb.tick_fields(0.7), true)
	# The mesh on, a recording running, the mic asked.
	var fm = Fakes.FakeBackend.new()
	fm.mesh_on = true
	fm.learn = {"state": "recording", "need": "rest", "elapsed_s": 3.0, "senses": ["body"], "steps": 1}
	var mesh: Dictionary = nothing.duplicate()
	mesh.merge(fm.tick_fields(0.7), true)
	var mesh_perms: Dictionary = mesh["permissions"]
	mesh_perms["sound"] = "asked"
	# Every field filled: a figure pair, needs, fed, the brain, the voice, a card, a practising skill.
	var ff = Fakes.FakeBackend.new()
	ff.mesh_on = true
	ff.teach = {"skill": "wave", "step": 2, "steps": 3, "match": 0.4, "held_s": 1.5, "why": null}
	ff.learn = {"state": "paused", "need": "rest", "elapsed_s": 4.5, "senses": ["body", "sound"], "steps": 2}
	var full: Dictionary = nothing.duplicate()
	full.merge(ff.tick_fields(0.8), true)
	full.merge({
		"X": 21, "H": 38, "d": 3, "k": 2, "moving": 5, "number_X": 44, "number_H": 12, "name_X": "Gou", "name_H": "Pi",
		"needs": [0.2, 0.8, 0.5, 0.9, 0.1, 0.6], "fed": [true, false, true, false, false, true], "tier": "real",
		"packs": {"voice": "present", "brain": "present"}, "voice_available": true, "voice_why": "ready",
		"card": {"text": "Stretch now?"}, "line": "stretch", "ask": {"text": "calm is the lowest line"}, "heading": 45.0,
		"human_signals": [0.3, null, {"value": 0.8}, {"value": 0.2}, null, {"value": 0.0}],
		"human_why": [null, "the microphone is denied", null, null, "stale reading", null],
		"grants": {"sight": true, "sound": false, "body": true, "place": true, "people": true, "prompt": true},
		"permissions": {"sight": "granted", "sound": "denied", "body": "built in", "place": "granted", "people": "granted", "prompt": "built in"},
		"allow_all": {"due": false, "text": "", "line2": "", "accept": "Allow all"},
		"line_tiles": [{"key": "body", "sources": ["body"]}, {"key": "focus", "sources": ["prompt", "sight"]}],
		"receipts": [{"act": "walk", "need": "body", "applied": true, "day": "2026-10-01"}, {"act": "focus", "need": "focus", "applied": false, "day": "2026-10-02"}],
		"receipts_count": 2,
		"events": [{"id": "t-1", "dir": "in", "item": "stretch", "peer": "fab-b2", "peer_name": "hexy-b2", "state": "offered"},
			{"id": "t-2", "dir": "out", "item": "wave", "peer": "fab-b2", "peer_name": "hexy-b2", "state": "delivered", "why": null}],
		"peers": [{"id": "fab-b2", "name": "hexy-b2", "ring": "room", "bearing": null, "hexagram": 9, "d": 2, "linked": true, "near_s": 12.0},
			{"id": "fab-c3", "name": "hexy-c3", "ring": "far", "bearing": 120.0, "hexagram": 3, "d": 4, "linked": false, "near_s": 2.0}],
	}, true)
	var finished: Dictionary = full.duplicate(true)
	finished["learn"] = {"state": "finished", "need": "rest", "elapsed_s": 9.0, "senses": ["body"], "steps": 2}
	finished["allow_all"] = {"due": true, "text": "Let Hexy sense: motion", "line2": "the microphone", "accept": "Allow all"}
	return {"nothing": nothing, "fake": fake, "mesh": mesh, "full": full, "finished": finished}


func _at(m: Object, n: int) -> void:
	m.turn_until_ms = 0
	m.go(n, 0)
	m.turn_until_ms = 0


## Every view the screen draws, on every tick, in every state.
func _view_snapshots(snap: Dictionary, ticks: Dictionary) -> void:
	for name in ticks:
		for n in range(1, 9):
			var m = ScreenModel.new()
			m.update(ticks[name], 1000)
			_at(m, n)
			var face: Dictionary = m.face_view()
			snap["view/%s/%d" % [name, n]] = _norm({"face": face, "same_as_face_n": face == m.face_view(n), "card": m.card_view(),
				"chat": m.chat_line(2000), "title": m.title(), "teach": m.frame_view(2000).teach})
		var md = ScreenModel.new()
		md.update(ticks[name], 1000)
		snap["view/%s/dials" % name] = _norm(md.dials_view())
	# 07's sections and 08's folds (with and without a config drawer), on the full tick.
	for s in range(3):
		var m7 = ScreenModel.new()
		m7.update(ticks["full"], 1000)
		_at(m7, 7)
		m7.section = s
		snap["view/full/7s%d" % s] = _norm(m7.face_view())
	for with_config in [false, true]:
		for g in GROUPS:
			var m8 = ScreenModel.new()
			m8.update(ticks["full"], 1000)
			if with_config:
				m8.config = Fakes.FakeConfig.new()
			_at(m8, 8)
			m8.out_open = g
			snap["view/full/8:%s%s" % [g, ":config" if with_config else ""]] = _norm(m8.face_view())
		for who in ["user", "hexy"]:
			var m9 = ScreenModel.new()
			m9.update(ticks["full"], 1000)
			if with_config:
				m9.config = Fakes.FakeConfig.new()
			_at(m9, 8)
			m9.out_open = "Screen"
			m9.dial_who = who
			snap["view/full/8:dials-%s%s" % [who, ":config" if with_config else ""]] = _norm(m9.face_view())


## [label, state, steps]. A step: ["tap", {args}] face_tap, ["accept"], ["dismiss"], ["swipe", dx], ["fold", g],
## ["subfold"], ["set", key, value], ["out", item], ["close"], ["dial", i], ["prep", {member: value}].
func _scenarios() -> Array:
	var out: Array = []
	var row: Dictionary = {"name": "wave", "available": true}
	var gone: Dictionary = {"name": "stretch", "available": false, "why": "no pack"}
	var ev_in: Dictionary = {"id": "t-1", "dir": "in", "item": "stretch", "peer": "fab-b2", "peer_name": "hexy-b2", "state": "offered"}
	var ev_out: Dictionary = {"id": "t-2", "dir": "out", "item": "wave", "peer": "fab-b2", "peer_name": "hexy-b2", "state": "delivered", "why": "ok"}
	# the shared ids, on 01
	out.append(["01 download", 1, [["tap", {"do": "download", "pack": "brain"}]]])
	out.append(["01 download default", 1, [["tap", {"do": "download"}]]])
	out.append(["01 allow", 1, [["tap", {"do": "allow"}]]])
	out.append(["01 jump", 1, [["tap", {"do": "jump", "n": 4}]]])
	out.append(["01 raise", 1, [["tap", {"do": "raise"}]]])
	out.append(["01 raise peer", 1, [["tap", {"do": "raise", "peer": "fab-b2"}]]])
	out.append(["01 anchor", 1, [["tap", {"do": "anchor"}]]])
	out.append(["01 say", 1, [["tap", {"do": "say", "text": "hello"}]]])
	out.append(["01 unknown id", 1, [["tap", {"do": "nothing"}]]])
	out.append(["01 empty", 1, [["tap", {}]]])
	for i in [0, 3, 5]:
		out.append(["01 strut %d" % i, 1, [["tap", {"do": "strut", "i": i}]]])
	# 02
	for i in range(6):
		out.append(["02 tile %d" % i, 2, [["tap", {"do": "tile", "i": i}]]])
		out.append(["02 bar %d" % i, 2, [["tap", {"do": "bar", "i": i}]]])
	out.append(["02 install", 2, [["tap", {"do": "install", "i": 0}]]])
	out.append(["02 allow", 2, [["tap", {"do": "allow"}]]])
	out.append(["02 download voice", 2, [["tap", {"do": "download", "pack": "voice"}]]])
	out.append(["02 body_sense", 2, [["tap", {"do": "body_sense"}]]])  # (lb1) the body sense's one handle
	# 03
	out.append(["03 skill", 3, [["tap", {"do": "skill", "row": row}]]])
	out.append(["03 skill gone", 3, [["tap", {"do": "skill", "row": gone}]]])
	out.append(["03 teach_practice_done", 3, [["tap", {"do": "teach_practice_done"}]]])
	out.append(["03 teach_practice_skip", 3, [["tap", {"do": "teach_practice_skip"}]]])
	for i in range(3):
		out.append(["03 dot %d" % i, 3, [["tap", {"do": "dot", "i": i}]]])
	out.append(["03 match", 3, [["tap", {"do": "match"}]]])
	out.append(["03 ring no key", 3, [["tap", {"do": "ring"}]]])
	out.append(["03 jump", 3, [["tap", {"do": "jump", "n": 4}]]])
	# 04
	out.append(["04 need", 4, [["tap", {"do": "need", "need": "rest"}]]])
	out.append(["04 need then rec", 4, [["tap", {"do": "need", "need": "calm"}], ["tap", {"do": "rec"}]]])
	out.append(["04 rec", 4, [["tap", {"do": "rec"}]]])
	out.append(["04 learn_record_finish", 4, [["tap", {"do": "learn_record_finish"}]]])
	out.append(["04 learn_record_discard", 4, [["tap", {"do": "learn_record_discard"}]]])
	out.append(["04 mark", 4, [["tap", {"do": "mark", "k": 2}]]])
	out.append(["04 chip", 4, [["tap", {"do": "chip", "sense": "body"}]]])
	out.append(["04 chip twice", 4, [["tap", {"do": "chip", "sense": "body"}], ["tap", {"do": "chip", "sense": "body"}]]])
	out.append(["04 chip two", 4, [["tap", {"do": "chip", "sense": "body"}], ["tap", {"do": "chip", "sense": "sound"}]]])
	out.append(["04 trace", 4, [["tap", {"do": "trace"}]]])
	out.append(["04 allow", 4, [["tap", {"do": "allow"}]]])
	# 05
	out.append(["05 heading", 5, [["tap", {"do": "heading"}]]])
	out.append(["05 me", 5, [["tap", {"do": "me"}]]])
	out.append(["05 me north-up", 5, [["prep", {"settings": {"radar frame": "north-up"}}], ["tap", {"do": "me"}]]])
	out.append(["05 peer", 5, [["tap", {"do": "peer", "name": "hexy-b2"}]]])
	out.append(["05 peer id", 5, [["tap", {"do": "peer", "name": "fab-c3"}]]])
	out.append(["05 peer unknown", 5, [["tap", {"do": "peer", "name": "nobody"}]]])
	out.append(["05 ring room", 5, [["tap", {"do": "ring", "ring": "room", "v": 0.56}]]])
	out.append(["05 ring touch", 5, [["tap", {"do": "ring", "ring": "touch", "v": 0.3}]]])
	out.append(["05 allow", 5, [["tap", {"do": "allow"}]]])
	# 06
	out.append(["06 pick", 6, [["tap", {"do": "pick"}]]])
	out.append(["06 pick twice", 6, [["tap", {"do": "pick"}], ["tap", {"do": "pick"}]]])
	out.append(["06 to linked", 6, [["tap", {"do": "to", "name": "hexy-b2", "linked": true}]]])
	out.append(["06 to unlinked", 6, [["tap", {"do": "to", "name": "hexy-c3", "linked": false}]]])
	out.append(["06 send without peer", 6, [["tap", {"do": "send"}]]])
	out.append(["06 arrow with peer", 6, [["tap", {"do": "to", "name": "hexy-b2", "linked": true}], ["tap", {"do": "arrow"}]]])
	out.append(["06 send with peer", 6, [["tap", {"do": "to", "name": "hexy-b2", "linked": true}], ["tap", {"do": "send"}]]])
	out.append(["06 state out", 6, [["tap", {"do": "state", "event": ev_out}]]])
	out.append(["06 state in", 6, [["tap", {"do": "state", "event": ev_in}]]])
	out.append(["06 incoming", 6, [["tap", {"do": "incoming", "event": ev_in}]]])
	out.append(["06 incoming accept", 6, [["tap", {"do": "incoming", "event": ev_in}], ["accept"]]])
	out.append(["06 incoming dismiss", 6, [["tap", {"do": "incoming", "event": ev_in}], ["dismiss"]]])
	out.append(["06 incoming swipe", 6, [["tap", {"do": "incoming", "event": ev_in}], ["swipe", 60.0]]])
	out.append(["06 jump", 6, [["tap", {"do": "jump", "n": 5}]]])
	# 07
	for sec in ["pair", "neighbours", "board", "time"]:
		out.append(["07 goto %s" % sec, 7, [["tap", {"do": "goto", "sec": sec}]]])
	for by in [-1, 1]:
		out.append(["07 scroll %d" % by, 7, [["tap", {"do": "scroll", "by": by}]]])
		out.append(["07 scroll %d from the last" % by, 7, [["prep", {"section": 2}], ["tap", {"do": "scroll", "by": by}]]])
	for who in ["H", "X"]:
		for i in [0, 2, 5]:
			out.append(["07 hline %s %d" % [who, i], 7, [["tap", {"do": "hline", "who": who, "i": i}]]])
		out.append(["07 kw %s" % who, 7, [["tap", {"do": "kw", "who": who}]]])
	out.append(["07 tri", 7, [["tap", {"do": "tri", "name": "Qian", "lines": "111"}]]])
	out.append(["07 nbr", 7, [["tap", {"do": "nbr", "need": "calm", "line": 4}]]])
	out.append(["07 receipt", 7, [["tap", {"do": "receipt", "row": {"act": "walk", "need": "body", "applied": true}}]]])
	out.append(["07 receipt open", 7, [["tap", {"do": "receipt", "row": {"act": "focus", "need": "focus", "applied": false}}]]])
	# 08
	out.append(["08 fold Brain", 8, [["fold", "Brain"]]])
	out.append(["08 fold twice", 8, [["fold", "Brain"], ["fold", "Brain"]]])
	out.append(["08 fold then another", 8, [["fold", "Brain"], ["fold", "Memory"]]])
	out.append(["08 subfold", 8, [["subfold"]]])
	out.append(["08 subfold open", 8, [["prep", {"dial_who": "user"}], ["subfold"]]])
	out.append(["08 set", 8, [["set", "reduce motion", true]]])
	out.append(["08 set slider", 8, [["set", "mesh.link_after_s", 12]]])
	out.append(["08 dial human", 8, [["dial", 0]]])
	out.append(["08 dial world", 8, [["dial", 1]]])
	out.append(["08 dial hexy twice", 8, [["dial", 2], ["dial", 2]]])
	out.append(["08 close", 8, [["close"]]])
	for item in [{"do": "download", "pack": "voice"}, {"do": "allow"}, {"do": "open_settings"}, {"do": "open_settings", "sense": "sound"},
			{"do": "export"}, {"do": "clear"}, {"do": "back"}, {"do": "close"}, {"do": "unknown"}]:
		out.append(["08 out %s%s" % [item["do"], " " + String(item["sense"]) if item.has("sense") else ""], 8, [["out", item]]])
	out.append(["08 export accept", 8, [["out", {"do": "export"}], ["accept"]]])
	out.append(["08 export dismiss", 8, [["out", {"do": "export"}], ["dismiss"]]])
	out.append(["08 clear accept", 8, [["out", {"do": "clear"}], ["accept"]]])
	# the cards, in every state
	for n in range(1, 9):
		out.append(["card %02d accept" % n, n, [["accept"]]])
		out.append(["card %02d dismiss" % n, n, [["dismiss"]]])
		out.append(["card %02d swipe" % n, n, [["swipe", 60.0]]])
		out.append(["card %02d short swipe" % n, n, [["swipe", 10.0]]])
	out.append(["card 04 accept named", 4, [["prep", {"card_field": "stretch"}], ["accept"]]])
	out.append(["card 04 dismiss named", 4, [["prep", {"card_field": "stretch"}], ["dismiss"]]])
	out.append(["card 04 accept blank", 4, [["prep", {"card_field": "   "}], ["accept"]]])
	out.append(["card 04 accept why", 4, [["prep", {"learn_why": "a refusal"}], ["accept"]]])
	out.append(["card 03 accept then 03 view", 3, [["accept"], ["tap", {"do": "teach_practice_skip"}]]])
	return out


## The backends of the tap snapshots: [tick name, backend kind].
func _configs() -> Array:
	return [["nothing", "none"], ["fake", "fake"], ["mesh", "fake"], ["full", "fake"], ["finished", "fake"]]


## What a model holds that a tap can change (everything but the tick, which is read below).
func _members(m: Object) -> Dictionary:
	var card: Dictionary = m.card_view()
	return _norm({"state": m.state, "pos": m.pos, "core": m.core_mode, "config_mode": m.config_mode, "section": m.section,
		"picked": m.picked, "to_peer": m.to_peer, "peer": m.peer, "rec_off": m.rec_off, "learn_need": m.learn_need,
		"override": m.override, "card_field": m.card_field, "learn_why": m.learn_why, "saving": m.saving, "folded": m.folded,
		"allow_folded": m.allow_folded, "out_open": m.out_open, "dial_who": m.dial_who, "settings": m.settings,
		"turn": m.turn_until_ms > 0, "card": [card["visible"], card["kind"], card["text"]],
		"tick_allow": m.tick.get("allow_all"), "tick_learn": m.tick.get("learn"),
		"tick_skills": (m.tick.get("skills") as Array).size() if m.tick.get("skills") is Array else null,
		"tick_records": (m.tick.get("records") as Array).size() if m.tick.get("records") is Array else null})


## One snapshot per scenario and backend: the answer, the chat line, the backend's calls and every member
## the steps changed (the start is the same fresh model, so the changes pin the behaviour).
func _tap_snapshots(snap: Dictionary, ticks: Dictionary) -> void:
	for cfg in _configs():
		for sc in _scenarios():
			var tick: Dictionary = (ticks[cfg[0]] as Dictionary).duplicate(true)
			var fb = Fakes.FakeBackend.new() if cfg[1] == "fake" else null
			var m = ScreenModel.new()
			if fb != null:
				fb.mesh_on = tick.get("mesh", {}).get("state") == "on"
				fb.learn = (tick["learn"] as Dictionary).duplicate(true) if tick.get("learn") is Dictionary else null
				fb.teach = (tick["teach"] as Dictionary).duplicate(true) if tick.get("teach") is Dictionary else null
				m.ring = fb
			m.config = Fakes.FakeConfig.new() if sc[1] == 8 else null
			m.update(tick, 1000)
			_at(m, int(sc[1]))
			var before: Dictionary = _members(m)
			_t = 5000
			var ret: Variant = _run(m, sc[2])
			var after: Dictionary = _members(m)
			var changed: Dictionary = {}
			for k in after:
				if after[k] != before[k]:
					changed[k] = after[k]
			snap["tap/%s/%s" % [cfg[0], sc[0]]] = _norm({"ret": ret, "line": m.chat_line(_t)["text"], "changed": changed,
				"calls": fb.calls if fb != null else null})


func _run(m: Object, steps: Array) -> Variant:
	var ret: Variant = null
	for st in steps:
		_t += 100
		match String(st[0]):
			"tap":
				ret = m.face_tap(st[1], _t)
			"accept":
				ret = m.card_accept(_t)
			"dismiss":
				m.card_dismiss(_t)
				ret = null
			"swipe":
				ret = m.card_swipe(float(st[1]), _t)
			"fold":
				m.tap_fold(String(st[1]))
			"subfold":
				m.tap_subfold(_t)
			"set":
				ret = m.set_setting(String(st[1]), st[2], _t)
			"out":
				m.out_act(st[1], _t)
			"close":
				m.close_config(_t)
			"dial":
				m.tap_dial(int(st[1]), _t)
			"prep":
				for k in st[1]:
					m.set(k, st[1][k])
	return ret


func _snapshots() -> Dictionary:
	var snap: Dictionary = {}
	var ticks: Dictionary = _ticks()
	_view_snapshots(snap, ticks)
	_tap_snapshots(snap, ticks)
	return snap


## A value as plain JSON data: keys as strings, packed arrays as arrays, vectors as arrays.
func _norm(v: Variant) -> Variant:
	match typeof(v):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING:
			return v
		TYPE_STRING_NAME:
			return String(v)
		TYPE_DICTIONARY:
			var d: Dictionary = {}
			for k in v:
				d[str(k)] = _norm(v[k])
			return d
		TYPE_ARRAY, TYPE_PACKED_STRING_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY:
			var a: Array = []
			for x in v:
				a.append(_norm(x))
			return a
		TYPE_VECTOR2:
			return [v.x, v.y]
		TYPE_VECTOR3:
			return [v.x, v.y, v.z]
	return "<%s> %s" % [type_string(typeof(v)), str(v)]


## One snapshot per line, keys sorted, so a change reads as a line of a diff.
func _write(snap: Dictionary) -> void:
	var keys: Array = snap.keys()
	keys.sort()
	var lines: PackedStringArray = PackedStringArray()
	for k in keys:
		lines.append("\t%s: %s" % [JSON.stringify(String(k)), JSON.stringify(snap[k], "", true)])
	var f: FileAccess = FileAccess.open(GOLDEN, FileAccess.WRITE)
	if f == null:
		check(false, "the golden can be written to %s" % GOLDEN)
		return
	f.store_string("{\n" + ",\n".join(lines) + "\n}\n")
	f.close()
	check(true, "golden written: %d snapshots to %s" % [keys.size(), GOLDEN])


## --- the comparison ------------------------------------------------------------------

func _compare(snap: Dictionary) -> void:
	var text: String = FileAccess.get_file_as_string(GOLDEN)
	var gold: Variant = JSON.parse_string(text) if text != "" else null
	check(gold is Dictionary and not (gold as Dictionary).is_empty(), "the golden %s parses (%d snapshots)" % [GOLDEN, (gold as Dictionary).size() if gold is Dictionary else 0])
	if not (gold is Dictionary):
		return
	# (ui1) No chat line in the golden carries a Hexy's raw mesh name ("hexy-" and hex).
	# The chat lines are the snapshots' "line" values said by Hexy ("Hexy · ...").
	var raw := RegEx.create_from_string("\"line\": ?\"Hexy · [^\"]*\\bhexy-[0-9a-f]{2,}\\b[^\"]*\"")
	var hits: Array = raw.search_all(text).map(func(r): return r.get_string())
	check(text.contains("\"line\":\"Hexy · ") or text.contains("\"line\": \"Hexy · "), "ui1: the golden holds chat lines to check")
	check(hits.is_empty(), "ui1: no raw 'hexy-<hex>' name in the golden %s" % str(hits.slice(0, 3)))
	var live: Variant = JSON.parse_string(JSON.stringify(snap))
	var only_gold: Array = []
	var only_live: Array = []
	for k in gold:
		if not live.has(k):
			only_gold.append(k)
	for k in live:
		if not gold.has(k):
			only_live.append(k)
	check(only_gold.is_empty() and only_live.is_empty(), "the code and the golden hold the same snapshots (missing %s, new %s)" % [str(only_gold.slice(0, 3)), str(only_live.slice(0, 3))])
	var groups: Array = ["view/nothing/", "view/fake/", "view/mesh/", "view/full/", "view/finished/"]
	for cfg in _configs():
		groups.append("tap/%s/" % cfg[0])
	for pre in groups:
		var n: int = 0
		var diffs: Array = []
		for k in gold:
			if String(k).begins_with(pre) and live.has(k):
				n += 1
				_diff(String(k), gold[k], live[k], diffs)
		check(diffs.is_empty() and n > 0, "%s: %d snapshots equal the golden %s" % [pre, n, "" if diffs.is_empty() else str(diffs.slice(0, 4))])


## What differs between the golden `a` and the code `b` (numbers by value, words exactly).
func _diff(path: String, a: Variant, b: Variant, out: Array) -> void:
	if a is Dictionary and b is Dictionary:
		for k in a:
			if not b.has(k):
				out.append("%s/%s missing" % [path, k])
			else:
				_diff(path + "/" + String(k), a[k], b[k], out)
		for k in b:
			if not a.has(k):
				out.append("%s/%s new" % [path, k])
	elif a is Array and b is Array:
		if a.size() != b.size():
			out.append("%s size %d -> %d" % [path, a.size(), b.size()])
			return
		for i in range(a.size()):
			_diff("%s[%d]" % [path, i], a[i], b[i], out)
	elif (a is float or a is int) and (b is float or b is int):
		# (gd6) Reflect's wheel reads the wall clock (the Sun and Moon now): its degrees move
		# between the write and the run, so only its presence is the golden's.
		if path.contains("/rw/wheel/") and path.ends_with("/deg"):
			return
		if absf(float(a) - float(b)) > 1e-9 * maxf(1.0, maxf(absf(float(a)), absf(float(b)))):
			out.append("%s %s -> %s" % [path, str(a), str(b)])
	elif typeof(a) != typeof(b) or a != b:
		out.append("%s %s -> %s" % [path, str(a).left(60), str(b).left(60)])


## --- the routing and the files -----------------------------------------------------------

func _test_routing() -> void:
	var owner_of: Dictionary = {}
	var twice: Array = []
	var scripts: Array = []
	for i in range(FACES.size()):
		var s: Script = load("%s/%s.gd" % [MODEL_DIR, FACES[i]])
		scripts.append(s)
		for id in (_const(s, "TAPS") as PackedStringArray):
			if owner_of.has(id):
				twice.append(id)
			owner_of[id] = i + 1
	check(twice.is_empty() and not owner_of.is_empty(), "no tap id is in two TAPS lists (%d ids; twice: %s)" % [owner_of.size(), str(twice)])
	var wrong: Array = []
	for id in owner_of:
		if int(_sm.call("face_of_tap", id, {})) != owner_of[id]:
			wrong.append(id)
	check(wrong.is_empty(), "every tap id goes to the file that lists it %s" % str(wrong))
	var kept: Array = []
	for id in SHARED_IDS:
		if int(_sm.call("face_of_tap", id, {})) != 0 or owner_of.has(id):
			kept.append(id)
	check(kept.is_empty() and int(_sm.call("face_of_tap", "nothing", {})) == 0, "the shared ids and an unknown id stay in the model %s" % str(kept))
	check(int(_sm.call("face_of_tap", "ring", {"ring": "room"})) == 5 and int(_sm.call("face_of_tap", "ring", {})) == 3,
		"the ring id goes to 05 with a ring key and to 03 without one (as today)")
	var cards: Dictionary = {}
	for i in range(FACES.size()):
		for kind in (_const(scripts[i], "CARDS") as PackedStringArray):
			cards[kind] = i + 1
	var card_wrong: Array = []
	for kind in cards:
		if int(_sm.call("face_of_card", kind)) != cards[kind]:
			card_wrong.append(kind)
	check(cards.size() == 5 and cards.get("why") == 7 and card_wrong.is_empty() and int(_sm.call("face_of_card", "permission")) == 0,
		"the card kinds keep, offer, step, person, why go to their face; permission, choice, hold stay (%s)" % str(card_wrong))
	# Every id and every card kind has its branch in its file.
	var missing: Array = []
	for i in range(FACES.size()):
		var src: String = FileAccess.get_file_as_string("%s/%s.gd" % [MODEL_DIR, FACES[i]])
		var ids: Array = Array(_const(scripts[i], "TAPS") as PackedStringArray)
		ids.append_array(Array(_const(scripts[i], "CARDS") as PackedStringArray))
		if FACES[i] == "teach" or FACES[i] == "connect":
			ids.append("ring")
		for id in ids:
			if not src.contains("\"%s\":" % id) and not src.contains("\"%s\", " % id):
				missing.append("%s:%s" % [FACES[i], id])
	check(missing.is_empty(), "every tap id and card kind has a branch in its own file %s" % str(missing))


func _test_files() -> void:
	var files: PackedStringArray = DirAccess.get_files_at(MODEL_DIR)
	var gd: PackedStringArray = PackedStringArray()
	for f in files:
		if f.ends_with(".gd"):
			gd.append(f)
	# The frame's model (frame.gd) lives beside the eight face files: it is not a face and has no TAPS.
	var extra: PackedStringArray = PackedStringArray()
	for f in gd:
		if not FACES.has(f.get_basename()) and f != "frame.gd" and f != "comb.gd" and f != "sense.gd" and f != "trigger.gd" and f != "learn_slots.gd" and f != "gesture_live.gd" and f != "learn_board.gd" and f != "live_ring.gd" and f != "practice_ring.gd" and f != "social_ring.gd":
			extra.append(f)
	# (sh1) and comb.gd, the pattern honeycomb's readings shared by 03 and 04 (not a face, no TAPS);
	# (gd2) and sense.gd, the sense card's readings shared by 03 and 04 (no TAPS: learn.gd answers its taps);
	# (gd3) and trigger.gd, what a saved skill triggers when Hexy sees it (no TAPS: learn.gd and the chat answer)
	# (gd6) and learn_slots.gd, the Learn slots (sense cards, gesture remote map) that learn.gd answers (no TAPS)
	# (gd6 gesture_learn) and gesture_live.gd, Live's line after an own gesture fired (no TAPS: live.gd answers)
	# (b205b) and practice_ring.gd, Teach's practice and Learn's capture on the ring (no TAPS: screen_model routes ring_cell)
	# (b205c) and social_ring.gd, Connect's remote, Share's seats and ask, Reflect's wheel on the ring (no TAPS: screen_model routes them)
	# (b204) and learn_board.gd, Learn > Body's board of the 64 sign poses (no TAPS: learn.gd answers)
	check(gd.size() == FACES.size() + 10 and gd.has("social_ring.gd") and gd.has("practice_ring.gd") and gd.has("live_ring.gd") and gd.has("learn_board.gd") and gd.has("gesture_live.gd") and gd.has("frame.gd") and gd.has("comb.gd") and gd.has("sense.gd") and gd.has("trigger.gd") and gd.has("learn_slots.gd") and extra.is_empty(), "scripts/integration/model/ holds the eight face files, the frame's, comb.gd, sense.gd, trigger.gd, learn_slots.gd and gesture_live.gd (%s)" % str(gd))
	var loads: Array = []
	var shapes: Array = []
	var model_re: RegEx = RegEx.new()
	model_re.compile("(?:preload|load|extends)\\s*\\(?\\s*[\"']res://(?:scripts/integration/screen_model|ui/)")
	for face in FACES:
		var path: String = "%s/%s.gd" % [MODEL_DIR, face]
		var src: String = FileAccess.get_file_as_string(path)
		if model_re.search(src) != null or src.contains("screen_model.gd\"") or src.contains("res://ui/"):
			loads.append(face)
		var s: Script = load(path)
		var names: Array = []
		for md in s.get_script_method_list():
			names.append(String(md["name"]))
		var wanted: Array = ["view", "tap", "card"]
		if not (_const(s, "CARDS") as PackedStringArray).is_empty():
			wanted.append_array(["accept", "dismiss"])
		for want in wanted:
			if not names.has(want):
				shapes.append("%s.%s" % [face, want])
		for want in ["TAPS", "CARDS"]:
			if not s.get_script_constant_map().has(want):
				shapes.append("%s.%s" % [face, want])
	check(loads.is_empty(), "no file under model/ loads the screen model or the ui %s" % str(loads))
	check(shapes.is_empty(), "each face file has view, tap, card, TAPS and CARDS (and accept, dismiss for the kinds it lists) %s" % str(shapes))


func _const(s: Script, name: String) -> Variant:
	return s.get_script_constant_map().get(name)


## A face file is a static class: it reads the model it is handed through the instance.
func _probe() -> bool:
	var m = ScreenModel.new()
	var gaps: Variant = m.GAPS
	var struts: Variant = m.STRUTS
	return gaps is Dictionary and (gaps as Dictionary).has("card") and struts is Array and (struts as Array).size() == 6 and m.tick is Dictionary


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
