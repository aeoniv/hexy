extends RefCounted
const Comb = preload("res://scripts/integration/model/comb.gd")
const Sense = preload("res://scripts/integration/model/sense.gd")
const ArRoomScript = preload("res://scripts/logic/lens/ar_room.gd")
## 03 Teach: held and nearby skills, selection, and automatic matcher steps.
## Session metadata lives on the host model, never in the drawing.

## The records' absent line (extras.ts FACES, interface.honesty.absent).
const NO_RECORDS: String = "nothing taught yet — show me something"

## The tap ids this face answers (the model sends each id to the one file that
## lists it). "ring" is not listed: with a "ring" key it is 05's ring tap and
## goes to connect.gd; without one it is the progress of 03 and the model sends
## it here (face_of_tap).
## The match a step must hold (PAM - PPL1 on the KC code) and for how long.
const MATCH_PASS: float = 0.7
const MATCH_HOLD_S: float = 2.0
## "teach_pick" is one dot of the practice log: that held skill becomes the one in hand.
const TAPS: PackedStringArray = ["skill", "teach_practice_done", "teach_practice_skip", "dot", "match", "teach_centre", "teach_empty", "teach_allow", "teach_pick", "teach_cell", "teach_close", "teach_skill_run"]
## Dots drawn at most (the practice log's row at the foot of the disc).
const MAX_DOTS: int = 11
## The card kinds whose accept / dismiss this face answers.
const CARDS: PackedStringArray = ["step"]


## A row's why for a sense the skill reader cannot read: a build note, never a chat line.
const NO_READER: String = " has no skill reader"


## The original view keys stay; cells and chosen describe the honeycomb.
static func view(m: Object) -> Dictionary:
	var skills: Array = m._list("skills")
	var cells: Array[Dictionary] = []
	for raw in skills:
		if not raw is Dictionary:
			continue
		var row: Dictionary = raw.duplicate(true)
		row["offer"] = false
		row["allow"] = false
		for sense in row.get("senses", []):
			var key: String = String(sense).to_lower()
			if key in ["sound", "sight"] and (m._dict("grants").get(key) != true or m._dict("permissions").get(key) == "denied"):
				row["available"] = false
				row["allow"] = true
				row["why"] = key + " is not allowed (Allow all)"
			elif key not in ["sound", "body"] or m._dict("permissions").get(key) == "no reader" or (key == "body" and m._dict("grants").get(key) != true):
				row["available"] = false
				row["why"] = key + NO_READER
		row["mode"] = "solid" if row.get("available", true) else "dim"
		cells.append(row)
	for peer in m._list("peers"):
		if not peer is Dictionary:
			continue
		for name in peer.get("skills", []):
			cells.append({"name": String(name), "peer": String(peer.get("id", "")),
				"peer_name": String(peer.get("name", "")), "offer": true, "allow": false,
				"available": peer.get("linked") == true, "mode": "outline" if peer.get("linked") == true else "dim",
				"why": "not linked"})
	var teach: Dictionary = m._dict("teach")
	var chosen: Dictionary = {}
	var picked: String = String(m.get_meta("teach_pick", ""))
	for cell in cells:
		if cell_key(cell) == picked:
			chosen = cell
	if chosen.is_empty():
		for cell in cells:
			if not cell.offer and cell.mode == "solid":
				chosen = cell
				break
	if not teach.is_empty() and (picked == "" or picked == "|" + String(teach.get("skill", ""))):
		for cell in cells:
			if not cell.offer and cell.name == teach.get("skill"):
				chosen = cell
	var in_hand: bool = not chosen.get("offer", false) and chosen.get("name") == teach.get("skill") and chosen.get("available", false)
	var mt: Variant = teach.get("match") if in_hand else null
	var reading: Variant = null
	if mt != null and is_finite(float(mt)):
		reading = clampf(float(mt), 0.0, 1.0)
	var done: int = maxi(0, int(teach.get("step", 1)) - 1) if in_hand else 0
	var held: float = float(teach.get("held_s", 0.0))
	# (t9) The practice log: a dot per saved skill (how long since it was practised, how many Hexys
	# recognised it), the one in hand marked; and, while a step is practised, the recorded movement
	# next to the person's own.
	var dots: Array[Dictionary] = []
	for raw in m._list("teach_dots"):
		if raw is Dictionary and dots.size() < MAX_DOTS:
			var dot: Dictionary = (raw as Dictionary).duplicate()
			dot["chosen"] = in_hand_name(chosen) == String(dot.get("name", ""))
			dots.append(dot)
	var shown: Dictionary = m._dict("teach_view") if in_hand else {}
	var out: Dictionary = {"kind": "match", "absent": skills.is_empty() and teach.is_empty(),
		"line": NO_RECORDS, "button": "Learn", "jump": 4, "why": teach.get("why", m.GAPS["memory"]),
		"skills": skills, "cells": cells, "chosen": chosen, "practising": not teach.is_empty(),
		"name": chosen.get("name", ""), "steps": int(teach.get("steps", 0)), "step": int(teach.get("step", 0)),
		"done": done, "match": reading, "held_s": held, "lit_edges": lit_edge_count(done),
		"glow": reading != null and float(reading) >= 0.7 and held >= 2.0,
		"dots": dots, "demo": shown.get("demo", []), "live": shown.get("live", [])}
	# (sh1) The pattern honeycomb: the skill in hand at the centre, its door, the inputs.
	var sig: Variant = chosen.get("lines")
	out["comb"] = Comb.build(m, {"name": String(chosen.get("name", "")), "lines": sig if sig is Array and (sig as Array).size() == 6 else [],
		"match": reading, "count": mini(3, done), "reward": bool(out["glow"])}, Comb.door_of(chosen.get("senses", [])))
	Sense.dress(m, out["comb"])
	# (gd6, owner yes) 03 draws 04's comb: the senses only, each its number
	out["comb"]["learn"] = Sense.learn_comb(m)
	# (gd6, owner-approved redesign) ALL vision on ONE hexagonal grid: look, find, gallery, anchors.
	out["grid"] = grid(m)
	out["open_take"] = String(m.get_meta("teach_open", ""))
	# (build 147) the one active skill: its overlay is drawn on the camera picture
	out["active"] = String(m.get_meta("teach_active", ""))
	tick(m, m._now_ms)
	return out


# ── (gd6) THE VISION GRID ────────────────────────────────────────────────────

## Find cells at most (the best-scored labels of the last detector frame).
const MAX_FIND: int = 12
## Gallery cells at most (newest first).
const MAX_GALLERY: int = 24
## A detection below this score is not a cell (finder.gd MIN_SCORE).
const FIND_MIN: float = 0.4


## The LOOK lane's WorldSense (net_shell.world), or null.
static func world(m: Object) -> Object:
	var r: Variant = m.get("ring")
	if r == null or not is_instance_valid(r) or r.get("mesh") == null:
		return null
	var sh: Variant = r.mesh.get("net_shell")
	if sh == null or not is_instance_valid(sh):
		return null
	var w: Variant = sh.get("world")
	return w if w is Object and is_instance_valid(w) else null


## (build 147) The creature's fly brain (ring.brain.character.fly_brain), or null: Teach feeds
## its eye with the camera's 16 x 12 frame.
static func fly_brain(m: Object) -> Object:
	var r: Variant = m.get("ring")
	if r == null or not is_instance_valid(r) or r.get("brain") == null:
		return null
	var ch: Variant = r.brain.get("character")
	if ch == null:
		return null
	var fb: Variant = ch.get("fly_brain")
	return fb if fb is Object else null


## The AR anchors' seam: any object set as the model's meta "anchor_feed" with anchors() ->
## [{id, label}]. No ARCore in the build (com.google.ar:core is not in the offline Gradle
## cache), so nothing feeds it yet and no anchor cell is drawn.
static func anchors(m: Object) -> Array:
	var feed: Variant = m.get_meta("anchor_feed") if m.has_meta("anchor_feed") else null
	if feed is Object and is_instance_valid(feed) and (feed as Object).has_method("anchors"):
		var a: Variant = (feed as Object).call("anchors")
		return a if a is Array else []
	return []


## Every cell of the grid, in order: look first (the centre), then finds, gallery, anchors.
static func grid(m: Object) -> Array:
	var cells: Array = []
	var w: Object = world(m)
	var ev: Dictionary = w.call("last_event") if w != null else {}
	var jpeg: Variant = m.get_meta("teach_look_jpeg", PackedByteArray())
	cells.append({"kind": "look", "id": "look", "lens": w != null and bool(w.call("lens_open")),
		"text": String(ev.get("text", "")), "jpeg": jpeg if jpeg is PackedByteArray else PackedByteArray(),
		"armed": w != null and bool(w.call("find_armed")), "target": String(w.call("find_target")) if w != null else "",
		"boxes": w.call("last_boxes") if w != null and w.has_method("last_boxes") else [],
		"health": "off" if w == null else String(w.call("test_state")),
		"cam": bool(m.get_meta("teach_cam", false)), "running": String(m.get_meta("teach_active", ""))})
	# (owner, build 142: "where is the vision skills there?") ring 1 around the look cell: Hexy's
	# vision skills, padded with empty skill slots so finds and takes stay outer rings
	var sk: Array = vision_skills(m)
	cells.append_array(sk)
	# (build 149, owner: "organize the 6 icons around the center") exactly six tools in ring 1;
	# the outer rings hold only the ACTIVE tool's things (Find: the detections, Photos: the
	# takes, Room: the pins), nothing otherwise.
	var active: String = String(m.get_meta("teach_active", ""))
	var best: Dictionary = {}
	if w != null and w.has_method("last_boxes"):
		for b: Variant in w.call("last_boxes"):
			if not b is Dictionary:
				continue
			var lb: String = String((b as Dictionary).get("label", ""))
			var sc: float = float((b as Dictionary).get("score", 0.0))
			if lb != "" and sc >= FIND_MIN and sc > float(best.get(lb, -1.0)):
				best[lb] = sc
	var labels: Array = best.keys()
	labels.sort_custom(func(a: Variant, b: Variant) -> bool: return float(best[a]) > float(best[b]))
	if active != "find":
		labels = []
	for lb: Variant in labels.slice(0, MAX_FIND):
		cells.append({"kind": "find", "id": String(lb), "label": String(lb), "conf": float(best[lb])})
	var nv: Variant = m.tick.get("net") if m.get("tick") is Dictionary else null
	var takes: Array = (nv as Dictionary).get("takes", []) if nv is Dictionary and (nv as Dictionary).get("takes") is Array else []
	if active != "gallery":
		takes = []
	for t: Variant in takes.slice(0, MAX_GALLERY):
		if not t is Dictionary:
			continue
		var path: String = String((t as Dictionary).get("path", ""))
		cells.append({"kind": "gallery", "id": String((t as Dictionary).get("name", path.get_file())), "path": path,
			"clip": path.get_extension().to_lower() == "mp4"})
	# (build 149) the active tool's one-tap controls, on the screen: Room's pin and find
	if active == "room" and room_supported(m):
		cells.append({"kind": "control", "id": "room_pin", "label": "pin"})
		cells.append({"kind": "control", "id": "room_find", "label": "find"})
	for a: Variant in (anchors(m) if active == "room" else []):
		if a is Dictionary:
			cells.append({"kind": "anchor", "id": String((a as Dictionary).get("id", "")), "label": String((a as Dictionary).get("label", ""))})
	var counts: Dictionary = {"look": 0, "skill": 0, "slot": 0, "control": 0, "find": 0, "gallery": 0, "anchor": 0}
	for c: Dictionary in cells:
		counts[c.kind] = int(counts[c.kind]) + 1
	var said: String = "cells=%d look=%d skills=%d find=%d gallery=%d anchors=%d" % [cells.size(), counts.look, counts.skill, counts.find, counts.gallery, counts.anchor]
	if said != String(m.get_meta("teach_grid_said", "")):
		m.set_meta("teach_grid_said", said)
		print("hexy proof: teach_grid " + said)
	return cells


## (owner, build 143) Hexy's CAMERA VISION skills only, each one that really runs in the port
## (ported from ix64-hexy): no light sensor, no pose, no taught non-camera skills.
##   look    scene line from one frame       scripts/logic/brain/world_sense.gd look()
##   find    80-class detector + guidance    scripts/logic/brain/finder.gd, world_sense.gd find(),
##                                           find_pulse.gd, IxFinder.kt (efficientdet_lite0)
##   person  the detector's "person" class   world_sense.gd find("person")
##   motion  fly optic flow (T4/T5 EMDs)     scripts/logic/brain/fly_optic_lobe.gd (verbatim from hexy), fed
##                                           by camera preview frames in teach_find.gd eye_step()
##   loom    fly looming (LPLC2)             fly_optic_lobe.gd looming / startle_drive
##   room    AR anchors (pending, dashed)    scripts/logic/lens/find_tenant.gd, lens_sense.gd: no ARCore
const VISION: Array = [
	{"id": "find", "word": "Find", "says": "Find: pick a thing, I guide you to it with buzzes."},
	{"id": "person", "word": "Person", "says": "Person: I point you to the nearest person in view."},
	{"id": "motion", "word": "Motion", "says": "Motion: my fly eye feels which way the world slides past."},
	{"id": "loom", "word": "Loom", "says": "Loom: something rushing at the camera makes me flinch, like a fly."},
	{"id": "room", "word": "Room", "says": "Room: pin spots in this room; I find them again."},
	{"id": "gallery", "word": "Photos", "says": "Photos: your shots and clips; tap one to open it."},
]
## (build 144) the lens's horizontal field (teach_find CAMERA_FOV_DEG): box centre -> bearing.
const FOV_DEG: float = 70.0


static func _uses(m: Object, id: String) -> float:
	var u: Dictionary = m.get_meta("teach_uses", {})
	return clampf(float(u.get(id, 0)) / 10.0, 0.0, 1.0)


## Each skill shows its own result in its cell (build 144): find = bearing + word, person = lit +
## bearing + near/far, check = pass / fail + fps; "working" while it runs.
static func vision_skills(m: Object) -> Array:
	var out: Array = []
	var w: Object = world(m)
	var armed: bool = w != null and bool(w.call("find_armed"))
	var target: String = String(w.call("find_target")) if w != null else ""
	var box: Dictionary = w.call("find_box") if w != null and armed else {}
	var bearing: Variant = null
	var size: float = 0.0
	if not box.is_empty():
		bearing = (float(box.get("x", 0.0)) + float(box.get("w", 0.0)) * 0.5 - 0.5) * FOV_DEG
		size = float(box.get("h", 0.0))
	# (build 148, owner: "all features activated simultaneously, very heavy") ONE skill is live:
	# only the active cell carries readings; the others are static glyphs.
	var active: String = String(m.get_meta("teach_active", ""))
	for d: Dictionary in VISION:
		var id: String = String(d.id)
		var c: Dictionary = {"kind": "skill", "id": id, "label": String(d.word), "level": _uses(m, id), "says": String(d.says),
			"ready": id != "room", "working": false}
		if id == "room":
			c.ready = room_supported(m)
		if id != active:
			out.append(c)
			continue
		match id:
			"find":
				if armed:
					c.working = bearing == null
					c.target = target
					c.bearing = bearing
					c.box = box
			"person":
				if armed:
					c.working = bearing == null
					c.lit = bearing != null
					c.bearing = bearing
					c.near = size
					c.box = box
			"motion", "loom":
				var eye: Dictionary = m.get_meta("teach_eye", {})
				c.frames = int(eye.get("frames", 0))
				c.working = c.frames == 0
				if id == "motion":
					c.vx = float(eye.get("vx", 0.0))
					c.vy = float(eye.get("vy", 0.0))
				else:
					c.looming = float(eye.get("looming", 0.0))
					c.startle = float(eye.get("startle", 0.0))
		if id == "room":
			_room_cell(m, c)
		out.append(c)
	return out


## Whether ARCore can run here, asked once (a JNI call) and remembered.
static func room_supported(m: Object) -> bool:
	if not m.has_meta("teach_room_ok"):
		m.set_meta("teach_room_ok", bool(ar_room(m).call("is_supported")))
	return bool(m.get_meta("teach_room_ok"))


## The pipes Teach wants for `active` (build 148): exactly one of detector / eye / ar, or none.
static func pipes_for(active: String) -> Dictionary:
	return {"detector": active in ["find", "person"], "eye": active in ["motion", "loom"], "ar": active == "room",
		"camera": active in ["find", "person", "motion", "loom"]}


## The ARCore room (scripts/logic/lens/ar_room.gd, IxAr): one per model, also the anchor feed.
static func ar_room(m: Object) -> Object:
	if not m.has_meta("ar_room"):
		var r: Object = ArRoomScript.new()
		m.set_meta("ar_room", r)
		m.set_meta("anchor_feed", r)
	return m.get_meta("ar_room")


## Nearest anchor {distance, bearing deg} or {}. Bearing from the anchor's x / z (camera at the
## origin, -z ahead): approximate when the session's frame is not the camera's.
static func nearest_anchor(list: Array) -> Dictionary:
	var best: Dictionary = {}
	for a: Variant in list:
		if not a is Dictionary:
			continue
		var d: float = float((a as Dictionary).get("distance", -1.0))
		if d >= 0.0 and (best.is_empty() or d < float(best.distance)):
			best = {"id": String(a.get("id", "")), "distance": d, "bearing": ArRoomScript.bearing_of(a)}
	return best


static func _room_cell(m: Object, c: Dictionary) -> void:
	var r: Object = ar_room(m)
	var ok: bool = room_supported(m)
	var list: Array = r.call("anchors") if ok else []
	c.ready = ok
	c.anchors = list.size()
	c.reason = String(r.call("reason"))
	c.running = bool(r.call("running"))
	c.level = clampf(float(list.size()) / 6.0, 0.0, 1.0)
	var pins: Array = []
	for a: Variant in list:
		if a is Dictionary:
			pins.append({"distance": float((a as Dictionary).get("distance", -1.0)), "bearing": ArRoomScript.bearing_of(a)})
	c.pins = pins
	var near: Dictionary = nearest_anchor(list)
	if not near.is_empty():
		c.distance = near.distance
		c.bearing = near.bearing
	_room_pin_said(m, r, list)
	_room_guide(m, list)
	var said: String = "state=%s anchors=%d" % ["running" if c.running else "ready" if ok else "unsupported", list.size()]
	if said != String(m.get_meta("teach_room_said", "")):
		m.set_meta("teach_room_said", said)
		print("hexy proof: teach_room %s reason=%s" % [said, String(c.reason).replace(" ", "_") if String(c.reason) != "" else "-"])


## The chips a skill offers: each runs it now on the camera.
static func skill_chips(m: Object, id: String) -> Array:
	if id == "room":
		var r: Object = ar_room(m)
		if room_supported(m):
			return [{"label": "pin", "taps": [{"do": "teach_skill_run", "id": "room", "how": "try"}]},
				{"label": "find", "taps": [{"do": "teach_skill_run", "id": "room", "how": "find"}]}]
		if String(r.call("reason")).to_lower().contains("not installed"):
			return [{"label": "install", "taps": [{"do": "teach_skill_run", "id": "room", "how": "install"}]}]
		return []
	return []


## (build 149) THE RADIO SWITCH: the one tool that runs. The old one is stopped first (its
## readings, its overlay, its highlight: all keyed to this one value; its pipe by teach_find's
## controller on the next frame), then the new one starts. `teach_switch from=.. to=..`.
static func switch_to(m: Object, to: String) -> void:
	var was: String = String(m.get_meta("teach_active", ""))
	if was == to:
		return
	m.set_meta("teach_active", "")
	m.set_meta("teach_eye", {})
	m.set_meta("teach_active", to)
	if to != "" and bool(pipes_for(to).camera):
		m.set_meta("teach_cam", true)
	print("hexy proof: teach_switch from=%s to=%s" % [was if was != "" else "none", to if to != "" else "none"])


## A skill's chip: run it for real.
static func run_skill(m: Object, id: String, how: String, now_ms: int) -> void:
	print("hexy proof: teach_skill id=%s how=%s" % [id.replace(" ", "_"), how])
	m.set_meta("teach_skill_open", "")
	var u: Dictionary = m.get_meta("teach_uses", {})
	u[id] = int(u.get(id, 0)) + 1
	m.set_meta("teach_uses", u)
	if id == "room":
		_run_room(m, how, now_ms)
		return
	var w: Object = world(m)
	if w == null:
		m.say("%s: the camera is off" % id.capitalize(), now_ms)
		return
	var ok: bool = false
	match id:
		"look":
			ok = bool(w.call("look"))
			if ok:
				m.say("Looking…", now_ms)
		"find", "person":
			var target: String = "person"
			if id == "find":
				for c: Variant in grid(m):
					if String((c as Dictionary).kind) == "find":
						target = String((c as Dictionary).id)
						break
			ok = bool(w.call("find", target))
			if ok:
				m.say("Finding %s: turn the phone slowly." % target, now_ms)
		"motion", "loom":
			# the fly eye needs the camera streaming: the detector's stream (a find on "person")
			# keeps the lens open and its preview frames feed the optic lobe (teach_find.eye_step)
			ok = bool(w.call("find_armed")) or bool(w.call("find", "person"))
			if ok:
				m.say("Eye open: move the phone, or bring something at it.", now_ms)
	if not ok:
		m.say("%s: %s" % [id.capitalize(), String(w.call("note"))], now_ms)


static func _run_room(m: Object, how: String, now_ms: int) -> void:
	var r: Object = ar_room(m)
	match how:
		"install":
			var got: String = String(r.call("request_install"))
			m.say("ARCore installed." if got == "" else "ARCore: %s." % got, now_ms)
		"try", "find":
			# (b176) Room is the one running tool while it pins or finds: teach_find stopped the
			# AR session the frame after a pin started it (Room was never the active tool)
			switch_to(m, "room")
			if not bool(r.call("running")) and not bool(r.call("start", "room")):
				m.say("Room: %s." % String(r.call("reason")), now_ms)
				return
			if how == "try":
				# (b190, b190 A22: "Pinned this spot" was said while ARCore refused the pin, not
				# tracking) the pin is said once the room holds it, or its failure is said
				var before: int = (r.call("anchors") as Array).size()
				if r.get("last_state") != null:
					r.set("last_state", "")
				var pin: String = String(r.call("place_anchor"))
				m.remove_meta("room_finding")
				if pin == "":
					m.say("Room: %s. Point at a floor or table." % String(r.call("reason")), now_ms)
				else:
					m.set_meta("room_pin_wait", {"id": pin, "before": before, "at": now_ms})
			else:
				var near: Dictionary = nearest_anchor(r.call("anchors"))
				if near.is_empty():
					m.say("No pins yet: tap pin to pin a spot.", now_ms)
				else:
					# (b176) find GUIDES: each tick turns the nearest pin into a direction until it is reached
					m.set_meta("room_finding", String(near.id))
					m.set_meta("room_guide_said", "")
					m.say(room_guide_line(near), now_ms)
	var said: String = "state=%s anchors=%d" % ["running" if bool(r.call("running")) else "stopped", (r.call("anchors") as Array).size()]
	m.set_meta("teach_room_said", said)
	print("hexy proof: teach_room %s how=%s" % [said, how])


## (b176) How to walk back to a pin: "here" within ROOM_HERE_M, else ahead / N deg left or right.
const ROOM_HERE_M: float = 0.5
static func room_guide_line(near: Dictionary) -> String:
	var d: float = float(near.distance)
	if d >= 0.0 and d < ROOM_HERE_M:
		return "You are at the pin."
	var b: float = float(near.bearing)
	var way: String = "ahead" if absf(b) < 15.0 else ("turn around" if absf(b) > 150.0 else (("%d° right" % int(b)) if b > 0.0 else ("%d° left" % int(-b))))
	return "Pin %.1f m, %s." % [d, way]


## (b190) A pin just asked for: said when the room holds it, or why it was not pinned.
const ROOM_PIN_WAIT_MS: int = 4000
static func _room_pin_said(m: Object, r: Object, list: Array) -> void:
	var w: Variant = m.get_meta("room_pin_wait") if m.has_meta("room_pin_wait") else null
	if not (w is Dictionary):
		return
	var tk: Variant = m.get("tick")
	var now: int = int((tk as Dictionary).get("time_ms", 0)) if tk is Dictionary else 0
	if list.any(func(a): return a is Dictionary and String((a as Dictionary).get("id", "")) == String(w.id)):
		m.remove_meta("room_pin_wait")
		m.say("Pinned this spot (%d in this room)." % list.size(), now)
		print("hexy proof: room_pin ok id=%s anchors=%d" % [String(w.id), list.size()])
	elif String(r.get("last_state")) == "fault" or now - int(w.at) > ROOM_PIN_WAIT_MS:
		m.remove_meta("room_pin_wait")
		m.say("I could not pin it: point the camera at the room, move a little, and tap pin again.", now)
		print("hexy proof: room_pin failed id=%s state=%s" % [String(w.id), String(r.get("last_state"))])


## While finding, the pin's direction is said again when it changes (by 30 deg or a metre).
static func _room_guide(m: Object, list: Array) -> void:
	var id: String = String(m.get_meta("room_finding", ""))
	if id == "":
		return
	for a: Variant in list:
		if a is Dictionary and String((a as Dictionary).get("id", "")) == id:
			var near: Dictionary = {"id": id, "distance": float(a.get("distance", -1.0)), "bearing": ArRoomScript.bearing_of(a)}
			var line: String = room_guide_line(near)
			var key: String = "here" if line.begins_with("You are") else "%d:%d" % [int(roundf(float(near.bearing) / 30.0)), int(float(near.distance))]
			if key != String(m.get_meta("room_guide_said", "")):
				m.set_meta("room_guide_said", key)
				var tk: Variant = m.get("tick")
				m.say(line, int((tk as Dictionary).get("time_ms", 0)) if tk is Dictionary else 0)
				print("hexy proof: room_find pin=%s %s" % [id, key])
			if key == "here":
				m.remove_meta("room_finding")
			return


## One click on a cell: Hexy says what it is in the chat (Connect's one-click explain).
static func tap_cell(m: Object, a: Dictionary, v: Dictionary, now_ms: int) -> void:
	var kind: String = String(a.get("kind", ""))
	var id: String = String(a.get("id", ""))
	print("hexy proof: teach_tap kind=%s id=%s" % [kind, id.replace(" ", "_")])
	var cell: Dictionary = {}
	for c: Variant in (v.get("grid") if v.get("grid") is Array else grid(m)):
		if c is Dictionary and String((c as Dictionary).kind) == kind and String((c as Dictionary).id) == id:
			cell = c
	var w: Object = world(m)
	match kind:
		"look":
			# (build 149) while a tool runs the centre is its STOP: one tap ends it all
			var running: String = String(m.get_meta("teach_active", ""))
			if running != "":
				switch_to(m, "")
				m.set_meta("teach_cam", false)
				m.say("Stopped.", now_ms)
				return
			# (build 149, owner: "camera has to start deactivated") the centre is the camera's
			# switch: off by default; turning it off also ends any camera tool
			var cam: bool = not bool(m.get_meta("teach_cam", false))
			m.set_meta("teach_cam", cam)
			if not cam and String(m.get_meta("teach_active", "")) in ["find", "person", "motion", "loom"]:
				m.set_meta("teach_active", "")
			print("hexy proof: teach_cam on=%s" % str(cam))
			m.say("Camera on: pick a tool around it." if cam else "Camera off.", now_ms)
		"find":
			var conf: int = int(roundf(float(cell.get("conf", 0.0)) * 100.0))
			m.say("%s, %d%% sure. Turn the phone: I guide you to it." % [id, conf], now_ms)
			m.set_meta("teach_find_target", id)
			switch_to(m, "find")
		"gallery":
			m.set_meta("teach_open", String(cell.get("path", "")))
			# a clip plays in the phone's own player (Godot has no mp4 decoder)
			if bool(cell.get("clip", false)) and OS.has_feature("android"):
				OS.shell_open(ProjectSettings.globalize_path(String(cell.get("path", ""))))
			m.say("%s %s." % ["Clip" if bool(cell.get("clip", false)) else "Photo", id], now_ms)
		"skill":
			m.set_meta("teach_skill_open", id)
			var was: String = String(m.get_meta("teach_active", ""))
			switch_to(m, "" if was == id else id)
			print("hexy proof: teach_active skill=%s" % (String(m.get_meta("teach_active", "")) if String(m.get_meta("teach_active", "")) != "" else "none"))
			var told: Dictionary = m.get_meta("teach_told", {})
			if id == "room" and not bool(cell.get("ready", false)):
				m.say("Room: %s." % String(ar_room(m).call("reason")), now_ms)
			elif skill_chips(m, id).is_empty() and String(m.get_meta("teach_active", "")) == id and not told.has(id):
				m.say(String(cell.get("says", id)), now_ms)
			told[id] = true
			m.set_meta("teach_told", told)
		"control":
			run_skill(m, "room", "try" if id == "room_pin" else "find", now_ms)
		"slot":
			m.say("An empty vision skill slot: teach me one with the camera on 04.", now_ms)
		"anchor":
			m.say("Anchor %s in the room." % (String(cell.get("label", "")) if String(cell.get("label", "")) != "" else id), now_ms)


## (gd1) THE GUIDE, as 04's (learn.gd guide): one plain line that says what Hexy
## teaches and what the person does now, with the chips valid now; each chip runs
## its taps through face_tap. While the step card is open the card is this line
## and its Done / Skip are the chips.
## phase  empty · offer · allow · unavailable · ready · practising · holding
static func guide(m: Object) -> Dictionary:
	var v: Dictionary = view(m)
	var cells: Array = v.get("cells", [])
	var chosen: Dictionary = v.get("chosen", {})
	var practice: Dictionary = m._dict("teach")
	var out: Dictionary = {"face": "teach", "phase": "empty", "text": "", "chips": []}
	# (build 142) a vision skill clicked: its explanation and its one-tap chips, in the chat
	var open_skill: String = String(m.get_meta("teach_skill_open", ""))
	if open_skill != "" and not skill_chips(m, open_skill).is_empty():
		for c: Variant in vision_skills(m):
			if String((c as Dictionary).id) == open_skill:
				out.phase = "skill_" + open_skill.replace(" ", "_")
				out.text = String((c as Dictionary).says) if bool((c as Dictionary).get("ready", true)) else "Room: %s." % String((c as Dictionary).get("reason", ""))
				out.chips = skill_chips(m, open_skill)
				return out
	var learn: Array = [{"label": "learn", "taps": [{"do": "teach_empty"}]}]
	if not practice.is_empty():
		var name: String = String(practice.get("skill", ""))
		var k: int = int(practice.get("step", 1))
		var n: int = int(practice.get("steps", 1))
		var mt: Variant = v.get("match") if v.get("match") != null else practice.get("match")
		var held: float = float(practice.get("held_s", 0.0))
		out.chips = [{"label": "done", "taps": [{"do": "teach_practice_done"}]}, {"label": "skip", "taps": [{"do": "teach_practice_skip"}]}]
		if mt != null and is_finite(float(mt)) and float(mt) >= MATCH_PASS:
			out.phase = "holding"
			out.text = "Hold it · %s step %d of %d · match %.2f · held %.1f of %d s" % [name, k, n, float(mt), minf(held, MATCH_HOLD_S), int(MATCH_HOLD_S)]
		else:
			out.phase = "practising"
			var reading: String = (" · match %.2f, reach %.2f" % [float(mt), MATCH_PASS]) if mt != null and is_finite(float(mt)) else ""
			out.text = "Copy the movement Hexy shows · %s step %d of %d%s" % [name, k, n, reading]
		return out
	# (gd2) a sense card open: the line is the card's one sentence; its handles are on the card.
	var card: Dictionary = Sense.view(m)
	if not card.is_empty():
		var rows: Array = card.get("skills", [])
		out.phase = "card"
		if rows.is_empty():
			out.text = "%s has no skill yet · teach it one on Learn" % String(card.input).capitalize()
		else:
			out.text = "Tap practise to practise %s" % String(rows[int(card.pick)].name)
			# (gd6 B) Hexy coaches each rule into a habit: once a day, 3 days in a row
			var undone: Array = rows.filter(func(r): return String(r.get("coach", "")) != "" and String(r.get("coach", "")) != "habit" and not bool(r.get("coach_today", false)))
			if not undone.is_empty():
				out.text = "Do %s once today, 3 days in a row makes it a habit · %s" % [String(undone[0].name), String(undone[0].coach)]
		return out
	if cells.is_empty():
		out.text = "Nothing to practise yet. Learn a movement first, or take one from a Hexy near."
		out.chips = learn
		return out
	if chosen.is_empty() or bool(chosen.get("offer", false)):
		var offer: Dictionary = chosen
		if offer.is_empty():
			for row in cells:
				if bool(row.get("offer", false)) and bool(row.get("available", false)):
					offer = row
					break
		if offer.is_empty() or not bool(offer.get("available", false)):
			out.phase = "unavailable"
			out.text = "Nothing to practise now. Learn a movement first, or take one from a Hexy near."
			out.chips = learn
			return out
		out.phase = "offer"
		out.text = "%s offers %s · tap take to learn it from them" % [String(offer.get("peer_name", "a Hexy near")), String(offer.get("name", ""))]
		out.chips = [{"label": "take", "taps": [{"do": "teach_centre"}]}]
		return out
	var cname: String = String(chosen.get("name", ""))
	if bool(chosen.get("allow", false)):
		out.phase = "allow"
		out.text = "%s needs %s allowed · tap allow" % [cname, String(chosen.get("why", "a sense")).get_slice(" ", 0)]
		out.chips = [{"label": "allow", "taps": [{"do": "teach_allow"}]}]
		return out
	if not bool(chosen.get("available", true)):
		out.phase = "unavailable"
		var cwhy: String = String(chosen.get("why", ""))
		out.text = ("%s cannot be practised yet · learn another movement" % cname) if cwhy.ends_with(NO_READER) 			else "%s cannot be practised: %s · learn another movement" % [cname, cwhy]
		out.chips = learn
		return out
	out.phase = "ready"
	# (gd6, build 736: "Practise wave: Hexy shows the movement, you copy it" said again on every
	# redraw on the Fold) a hint, not a reading: no line; the cell is the practise handle
	out.text = ""
	out.chips = [{"label": "practise", "taps": [{"do": "skill", "row": chosen}]}]
	return out


## The name of the held skill a cell stands for ("" for a skill another Hexy offers).
static func in_hand_name(cell: Dictionary) -> String:
	return "" if cell.is_empty() or bool(cell.get("offer", false)) else String(cell.get("name", ""))


static func cell_key(row: Dictionary) -> String:
	return String(row.get("peer", "")) + "|" + String(row.get("name", ""))


static func skill_word(name: String) -> String:
	var words: PackedStringArray = name.replace("\t", " ").replace("\n", " ").split(" ", false)
	return "" if words.is_empty() else words[0].left(8)


static func edge_for_step(k: int) -> int:
	return (maxi(1, k) - 1) % 6


static func lit_edge_count(done: int) -> int:
	return 0 if done <= 0 else (done - 1) % 6 + 1


static func match_fill(value: float) -> int:
	return roundi(clampf(value, 0.0, 1.0) * 100.0) if is_finite(value) else 0


## Consume the matcher's held result once, even if the same tick is drawn again.
## The frame calls tick after update so practice continues off this face.
static func tick(m: Object, now: int) -> void:
	var l: Dictionary = m._dict("teach")
	var token: String = "%s|%s" % [l.get("skill", ""), l.get("step", 0)]
	var mt: Variant = l.get("match")
	if l.is_empty() or mt == null or not is_finite(float(mt)) or float(mt) < 0.7 or float(l.get("held_s", 0.0)) < 2.0:
		m.set_meta("teach_pass", "")
		return
	if String(m.get_meta("teach_pass", "")) == token:
		return
	m.set_meta("teach_pass", token)
	m._do_reason("teach_practice_done", {}, now)


## A live practice step owns its Done / Skip drop, independently of voice.
static func card(m: Object) -> Dictionary:
	var practice: Dictionary = m._dict("teach")
	if practice.is_empty() or m.folded.get(3, false):
		return {}
	return {"visible": true, "kind": "step", "text": "%s: step %d of %d" % [practice.get("skill", ""), practice.get("step", 0), practice.get("steps", 0)],
		"accept": "Done", "dismiss": "Skip", "field": false}


## The card's Accept for kind "step": Done. True = the card folds.
static func accept(m: Object, c: Dictionary, now_ms: int) -> bool:
	match String(c["kind"]):
		"step":
			return m._do("teach_practice_done", {}, "", now_ms)
	return true


## The card's Dismiss for kind "step": Skip. True = the card folds.
static func dismiss(m: Object, c: Dictionary, now_ms: int) -> bool:
	match String(c["kind"]):
		"step":
			return m._do("teach_practice_skip", {}, "", now_ms)
	return true


## One tap of this face's ids; `v` is the view of the current state.
static func tap(m: Object, a: Dictionary, v: Dictionary, now_ms: int) -> Dictionary:
	match String(a.get("do", "")):
		"teach_cell":
			tap_cell(m, a, v, now_ms)
		"teach_close":
			m.set_meta("teach_open", "")
		"teach_skill_run":
			run_skill(m, String(a.get("id", "")), String(a.get("how", "try")), now_ms)
		"skill":
			var row: Dictionary = a.get("row", {})
			# Re-read availability; a stale hit must not bypass a revoked grant.
			for cell in v.get("cells", []):
				if cell_key(cell) == cell_key(row):
					row = cell
					break
			if row.get("available") == false:
				# (b205b fix, A22: "cover 3: near has no skill reader" in the chat) a sense with no
				# skill reader is the build's note: the log keeps it, the chat says it in words.
				var why: String = str(row.get("why", ""))
				if why.ends_with(NO_READER):
					print("hexy teach: %s: %s" % [row.get("name", ""), why])
					why = "I cannot practise this one with you yet"
				m.say("%s: %s" % [row.get("name", ""), why], now_ms)
			else:
				m.folded.erase(3)
				m.set_meta("teach_pick", cell_key(row))
				m.set_meta("teach_pass", "")
				if row.get("offer", false):
					m._do_reason("skill_request", {"peer": row.get("peer", ""), "name": row.get("name", "")}, now_ms)
				else:
					var started: Dictionary = m.act("teach_practice_start", {"skill": String(row.get("name", ""))})
					var said: String = String(started.get("reason", "")) if String(started.get("reason", "")) != "" else "not built: teach_practice_start"
					# (t9) The once-a-day rule, said plainly in the line of the first practice ever started.
					if bool(started.get("ok", false)) and String(started.get("note", "")) != "":
						said += " · " + String(started["note"])
					m.say(said, now_ms)
		"teach_centre":
			var chosen: Dictionary = v.get("chosen", {})
			if chosen.is_empty():
				# No skill held: take in the first skill a linked Hexy offers.
				for row in v.get("cells", []):
					if row.get("offer", false) and row.get("available", false):
						m.folded.erase(3)
						m.set_meta("teach_pick", cell_key(row))
						m._do_reason("skill_request", {"peer": row.get("peer", ""), "name": row.get("name", "")}, now_ms)
						return {}
			if chosen.get("offer", false):
				m._do_reason("skill_confirm", {}, now_ms)
			else:
				m.say(String(chosen.get("name", "learn a skill on 04")), now_ms)
		"teach_pick":
			var dots: Array = v.get("dots", [])
			var i: int = int(a.get("i", -1))
			if i < 0 or i >= dots.size():
				return {}
			var dot: Dictionary = dots[i]
			if not m._dict("teach").is_empty() and String(m._dict("teach").get("skill", "")) != String(dot.get("name", "")):
				m.say("practising %s: done or skip its steps first" % String(m._dict("teach").get("skill", "")), now_ms)
			elif dot.get("available") == false:
				m.say("%s: payment is void" % String(dot.get("name", "")), now_ms)
			else:
				m.folded.erase(3)
				m.set_meta("teach_pick", "|" + String(dot.get("name", "")))
				m.set_meta("teach_pass", "")
				print("hexy proof: teach_pick %s" % String(dot.get("name", "")))
		"teach_empty":
			m.go(4, now_ms)
		"teach_allow":
			m._do_reason("allow_all", {}, now_ms)
		"teach_practice_done":
			m._do_reason("teach_practice_done", {}, now_ms)
		"teach_practice_skip":
			m._do_reason("teach_practice_skip", {}, now_ms)
		"dot":
			var i: int = int(a["i"])
			var done: int = int(v.get("done", 0))
			m.say("step %d %s" % [i + 1, "done" if i < done else ("now" if i == done else "later")], now_ms)
		"match":
			var why: Variant = v.get("why")
			m.say("match = PAM − PPL1 on the KC code; pass ≥ 0.7 for 2 s" + (" — %s" % str(why) if why != null else ""), now_ms)
		"ring":
			m.say("%s: step %d of %d" % [v.get("name", ""), int(v.get("step", 0)), int(v.get("steps", 0))], now_ms)
	return {}
