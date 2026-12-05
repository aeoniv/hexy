extends RefCounted
## THE HIT TABLE (build f1, debug builds only): one log line per handle a
## finger can hit on the screen now, so the phone harness taps real handles
## instead of guessing pixels:
##   hexy hit: <face> <handle> <fx> <fy>
## face    live, connect, teach, learn, share, reflect (the face in front; 01
##         is Connect's radar), out (08), or "any" for a handle on every face
##         (the chat field and its send mark, a chat chip by its word, the gear)
## handle  a stable id: face (cr1: the face in front, its disc's centre, where a
##         swipe turns the cube: every face has it, so a harness sees Live with no
##         dial and Reflect at once), blip_<peer8>, card_<act> (the touched Hexy's cells),
##         chip_<word> (together, install, ...), chat_field, chat_send, gear,
##         dial_<i>, door_<i>, rf_cast ...
## fx, fy  the handle's centre as a fraction of the viewport (3 decimals)
## ui/screen.gd prints the table only when it changes (a hash of its lines),
## never per frame. This file only reads what the screen already holds (the
## face's hits, the chat band's field and chips); it draws and decides nothing.

const FrameGeometry = preload("res://ui/frame_geometry.gd")
const PREFIX: String = "hexy hit: "
## A peer id is shown by its first 8 characters, as in the proof lines.
const PEER_CHARS: int = 8
const ANY: String = "any"


## A handle id is words, digits and underscores only (one token in the line).
static func token(s: String) -> String:
	var out: String = ""
	for i in range(s.length()):
		var c: String = s[i]
		var code: int = c.unicode_at(0)
		var word: bool = (code >= 48 and code <= 57) or (code >= 65 and code <= 90) or (code >= 97 and code <= 122) or code == 95
		out += c if word else "_"
	return out if out != "" else "x"


## The stable id of a face action (the {do, ...} the face hands the model).
static func handle_id(a: Dictionary) -> String:
	var d: String = String(a.get("do", ""))
	match d:
		"peer":
			return "blip_" + token(String(a.get("id", "")).substr(0, PEER_CHARS))
		"peer_act":
			return "card_" + token(String(a.get("act", "")))
		"peer_close":
			return "card_close"
		"ring_cell":
			return "ring_" + String(a.get("id", "")).replace(" ", "_")
		"rf_read":
			var tail: String = str(a.get("marker", a.get("i", "")))
			return "rf_" + token(String(a.get("kind", "")) + ("_" + tail if tail != "" else ""))
		"to":
			return "to_" + token(String(a.get("id", "")).substr(0, PEER_CHARS))
		"activity_door":
			return "door_" + token(String(a.get("act", "")))
		"pay_skill":
			return "skill_" + token(str(a.get("i", a.get("name", ""))))
		"join_offer":
			return "join_offer"
		"addon":
			return d + "_" + token(String(a.get("name", a.get("id", ""))))
	for k in ["i", "n", "k", "kind", "act", "key", "sense", "row", "id", "name"]:
		if a.has(k) and not (a[k] is Dictionary) and not (a[k] is Array):
			return token(d) + "_" + token(str(a[k]).substr(0, PEER_CHARS if k == "id" else 24))
	return token(d)


## One line of the table; fx, fy are fractions of the viewport.
static func line(face: String, handle: String, fx: float, fy: float) -> String:
	return PREFIX + "%s %s %.3f %.3f" % [face, handle, fx, fy]


## The entries ({face, handle, at: Vector2 in screen px}) as lines, `view` the
## viewport's size in px; a repeated handle id gets _2, _3 ... (the first keeps its name).
static func lines_of(entries: Array, view: Vector2) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	if view.x < 1.0 or view.y < 1.0:
		return out
	var seen: Dictionary = {}
	for e: Dictionary in entries:
		var key: String = String(e.face) + " " + String(e.handle)
		var n: int = int(seen.get(key, 0)) + 1
		seen[key] = n
		var h: String = String(e.handle) if n == 1 else String(e.handle) + "_" + str(n)
		var at: Vector2 = e.at
		out.append(line(String(e.face), h, at.x / view.x, at.y / view.y))
	return out


## The handles now on `screen` (ui/screen.gd), in screen px. `face_name` is the
## key of the face in front ("" while no face is, e.g. the settings panel's own "out").
static func collect(screen: Control, face_name: String) -> Array:
	var out: Array = []
	if screen.get("model") == null or screen.size.x < 1.0 or screen.size.y < 1.0:
		return out
	var model: Object = screen.get("model")
	var st: int = int(model.get("state"))
	var cube: Control = screen.get("cube")
	var chat: Control = screen.get("chat")
	var dials: Control = screen.get("dials")
	var raised: bool = bool(screen.call("chat_open"))
	# The gear: the in / out handle, on every face.
	if dials != null and dials.visible:
		out.append({"face": ANY, "handle": "gear", "at": dials.position + Vector2(dials.call("gear_centre"))})
	# The face in front: its hits, in the face's own px, placed by the scene's content square.
	if not raised:
		if st == 8:
			var panel: Control = screen.get("out")
			if panel != null and panel.visible:
				_face_hits(out, "out", panel.get("hits"), panel.position, Vector2.ZERO)
		# Until the next refresh after a model turn the cube still holds the old
		# face: its handles are not the named face's, so none are published.
		elif cube != null and cube.visible and cube.get("face") != null and face_name != "" \
				and int(cube.get("face_state")) == int(cube.call("face_of", st)):
			var f: Control = cube.get("face")
			out.append({"face": face_name, "handle": "face", "at": cube.position + Vector2(cube.get("centre"))})
			var card: Control = cube.get("sense_card")
			if card != null and card.visible:
				# (gd2) the sense card takes every tap of the scene: its handles, and a point
				# outside its panel (sense_close: back to the honeycomb), never the cells under it
				_face_hits(out, face_name, card.get("hits"), cube.position, card.position, card)
				var pr: Rect2 = card.get("panel")
				var below: float = (Vector2(cube.get("size")).y - pr.end.y) / 2.0
				var above: float = pr.position.y / 2.0
				if maxf(below, above) > 4.0:
					var cy: float = pr.end.y + below if below >= above else above
					out.append({"face": face_name, "handle": "sense_close", "at": cube.position + card.position + Vector2(pr.get_center().x, cy)})
			else:
				_face_hits(out, face_name, f.get("hits"), cube.position, Rect2(cube.get("content")).position, f)
				# (b205b) the hex ring's cells around the disc
				for rc: Dictionary in (cube.call("ring_plan") as Dictionary).get("cells", []):
					out.append({"face": face_name, "handle": "ring_" + String(rc.get("id", "")).replace(" ", "_"), "at": cube.position + Vector2(rc.at)})
				# (gd6) Connect's rows and the touched Hexy's acts, under the disc
				var rows: Control = cube.get("connect_rows")
				if rows != null and bool(rows.get_meta("live", false)):
					_face_hits(out, face_name, rows.get("hits"), cube.position, rows.position, rows)
			if st == 7:
				_seats(out, cube)
	# The chat: the field, its send mark, and the chips on the lines.
	if chat != null and chat.visible:
		var pr: Rect2 = chat.call("prompt_rect")
		out.append({"face": ANY, "handle": "chat_field", "at": chat.position + pr.get_center()})
		var sb: Control = chat.get("send_button")
		out.append({"face": ANY, "handle": "chat_send", "at": chat.position + sb.position + sb.size / 2.0})
		var room: Control = chat.get("room")
		if room != null:
			if raised:
				var lower: Vector2 = room.call("lower_point")
				if lower.is_finite():
					out.append({"face": ANY, "handle": "chat_lower", "at": chat.position + room.position + lower})
			var clip: Rect2 = Rect2(Vector2.ZERO, room.size)
			for c: Dictionary in room.call("chips"):
				if bool(c.get("live", true)):
					var visible: Rect2 = (c.rect as Rect2).intersection(clip)
					if not visible.has_area():
						continue
					out.append({"face": ANY, "handle": "chip_" + token(String(c.get("label", c.id)).to_lower()),
						"at": chat.position + room.position + visible.get_center()})
	# A face drawn under floating chat cannot own the same tap. Use the
	# rounded point the harness receives, just as the screen routes it.
	return out.filter(func(e):
		var at: Vector2 = e.at
		var rounded: Vector2 = Vector2(snappedf(at.x / screen.size.x, 0.001), snappedf(at.y / screen.size.y, 0.001)) * screen.size
		return e.face == ANY or not screen._over_chat(rounded))


static func _face_hits(out: Array, face_name: String, hits: Variant, origin: Vector2, inner: Vector2, face: Control = null) -> void:
	if not (hits is Array):
		return
	for h: Dictionary in hits:
		var local: Vector2 = (h.c as Vector2) + Vector2(0.0, -float(h.ring)) if h.has("ring") else (h.rect as Rect2).get_center()
		if face != null and face.call("hit_at", local) != h.action:
			continue
		out.append({"face": face_name, "handle": handle_id(h.action), "at": origin + inner + local})


## Reflect resolves these by geometry, outside `hits`. Use the drawn centres
## and the same resolver as a tap; a marker covering a tick keeps its own id.
static func _reflect_hits(out: Array, face: Control, origin: Vector2) -> void:
	for spec in [[64, 149.45, "wheel"], [8, 113.0, "trigram"]]:
		for i in range(int(spec[0])):
			var at: Vector2 = face.call("point", float(spec[1]), i * 360.0 / float(spec[0]))
			var action: Dictionary = face.call("hit_at", at)
			if action.get("kind", "") == spec[2]:
				out.append({"face": "reflect", "handle": handle_id(action), "at": origin + at})


## Reflect's face ring: the eight parts as dots (seat_<n>), as cube_view.seat_at places them.
static func _seats(out: Array, cube: Control) -> void:
	var u: float = float(cube.get("u"))
	var centre: Vector2 = cube.get("centre")
	var fr: float = FrameGeometry.face_ring_radius(float(cube.get("inner")) / u)
	for seat in FrameGeometry.SEAT_ORDER:
		var at: Vector2 = centre + FrameGeometry.seat_point(seat, fr) * u
		# The face's own target wins where it covers a dot (notably the cast).
		if int(cube.call("seat_at", at)) != seat:
			continue
		out.append({"face": "reflect", "handle": "seat_" + str(seat),
			"at": cube.position + at})
