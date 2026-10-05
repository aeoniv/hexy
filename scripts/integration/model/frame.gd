extends RefCounted
## THE FRAME (face-f): what every face shares, as plain data from the tick --
## the rings of 6, 8 and 12, the eight seats and their twelve links, which
## rings show on which state, and the cube's running orientation. Static, no
## state of its own: every function takes the host model `m` (the screen
## model, which alone loads this file) and reads what it holds; the model keeps
## the variables (the orientation, the turn, the pulses, the flashes).
## Not a face: it has no TAPS; the model's tap_seat / tap_link answer touches.
##
## THE VIEW (frame_view): the dictionary ui/frame_rings.gd draws, less the
## layout, the centre and the unit (the scene host adds them):
##   show    {needs, parts, hours}: 01..06 all three; 07 and 08 none (07's
##           plate carries its own seats and periods; 08 is the settings panel)
##   needs   ring of 6, line 1 first: {level 0..1 | null, open true | false |
##           null, flash 0..1, day bool}. level from tick.levels (else
##           tick.needs); open from tick.open; null = absent (the track only).
##           flash: a line fed on a recent tick (tick.last_feeds gained a row
##           for it) lights for FLASH_MS; day: the line was fed in the last 24 h
##           (tick.me_today, the journal's today_figure)
##   lowest  0..5: the app's lowest line (tick.lowest_line, its own tie rule);
##           -1 when no line reads or all six are open (nothing to ask)
##   hours   ring of 12, period 0 (23:00) first: "lived" (a period of today
##           Hexy lived: tick.periods.lived[k] has a figure), "present", "future";
##           without tick.periods only the present period (from the tick's own
##           clock frame, else the one clock) and the rest "" (the track)
##   seats   ring of 8 by seat index 0..7: {state present | dim | absent,
##           alpha, pulse, part, reason}: what the app really holds of the part
##           (part_states); alpha 1 on 01, on 02..07 1 for the face's four
##           parts and FAINT for the others; pulse 0..1 while the part's own
##           source brought something new (PULSE_MS), else -1
##   plain   true on 01: the seats drawn as plain circles
##   links   the twelve links in frame_geometry.seat_links() order (pairs
##           ascending): {on: both parts on the face (02..07), shine: both ends
##           pulsed, or a touched link's flash}
##   votes   {human, hexy}: the two elections from tick.seats when present,
##           each {seat, margin, score, fed}; null when absent (no mark)
##
## THE ORIENTATION (TS ring.ts:28-69): a 3 x 3 rotation of exact quarter
## turns, row-major Array[int], view frame x right, y up, z toward the eye.
## The position it maps to +z is the face in front; a push brings in the face
## on the side it names (pushed left: the face on the right; pushed down: the
## face above) and turns the whole by a quarter; the incoming face is placed
## upright on its side first, so every face arrives upright; four pushes the
## same way come back.

const Geo = preload("res://ui/frame_geometry.gd")

## The cube positions' normals in the cube's own frame (y up), in the order of
## the model's POSITIONS (top front left back right bottom).
const NORMALS: Array = [[0, 1, 0], [0, 0, 1], [-1, 0, 0], [0, 0, -1], [1, 0, 0], [0, -1, 0]]
const I3: Array[int] = [1, 0, 0, 0, 1, 0, 0, 0, 1]
## The view side a push brings in.
const SIDE: Dictionary = {"left": [1, 0, 0], "right": [-1, 0, 0], "down": [0, 1, 0], "up": [0, -1, 0]}
## The axis and sense of a push's turn.
const TURN: Dictionary = {"left": ["y", -1], "right": ["y", 1], "down": ["x", 1], "up": ["x", -1]}
const DIRS: PackedStringArray = ["left", "right", "up", "down"]

## A fed line's flash, a part's pulse, a touched link's flash (ms).
const FLASH_MS: int = 1000
const PULSE_MS: int = 900
## The parts by seat index (bits bottom line first: seat = sum bit_i << i),
## the record's part keys (interface.json nodes[].part).
const PARTS: PackedStringArray = ["q6", "mesh", "journal", "language", "clock", "brain", "memory", "senses"]
const FAINT: float = 0.3


# --- the orientation -------------------------------------------------------------------

static func mul(a: Array, b: Array) -> Array[int]:
	var out: Array[int] = []
	for r in range(3):
		for c in range(3):
			out.append(int(a[r * 3]) * int(b[c]) + int(a[r * 3 + 1]) * int(b[3 + c]) + int(a[r * 3 + 2]) * int(b[6 + c]))
	return out


static func apply(m: Array, v: Array) -> Array[int]:
	var out: Array[int] = []
	for r in range(3):
		out.append(int(m[r * 3]) * int(v[0]) + int(m[r * 3 + 1]) * int(v[1]) + int(m[r * 3 + 2]) * int(v[2]))
	return out


static func transpose(m: Array) -> Array[int]:
	return [int(m[0]), int(m[3]), int(m[6]), int(m[1]), int(m[4]), int(m[7]), int(m[2]), int(m[5]), int(m[8])]


## The turn of a push after `frac` of a quarter (0..1), as floats (the drawing
## of a turn on its way); row-major, view frame.
static func turn_of(dir: String, frac: float) -> PackedFloat32Array:
	var t: Array = TURN.get(dir, ["y", 0])
	var a: float = deg_to_rad(float(t[1]) * 90.0 * frac)
	var c: float = cos(a)
	var s: float = sin(a)
	if String(t[0]) == "x":
		return PackedFloat32Array([1, 0, 0, 0, c, -s, 0, s, c])
	return PackedFloat32Array([c, 0, s, 0, 1, 0, -s, 0, c])


## The quarter turn of a push, exact.
static func quarter_of(dir: String) -> Array[int]:
	var f: PackedFloat32Array = turn_of(dir, 1.0)
	var out: Array[int] = []
	for v in f:
		out.append(int(roundf(v)))
	return out


## Where the incoming face sits before the turn: upright on the side the push
## brings in (the inverse quarter turn).
static func place_incoming(dir: String) -> Array[int]:
	return transpose(quarter_of(dir))


## The cube position (0..5) the orientation shows on a view side ([0, 0, 1] = the front).
static func face_at(r: Array, side: Array) -> int:
	for p in range(6):
		if apply(r, NORMALS[p]) == side:
			return p
	return 0


## The pushes that bring position p to the front: none, one, or two the same way.
static func pushes_to(r: Array, p: int) -> PackedStringArray:
	var v: Array[int] = apply(r, NORMALS[clampi(p, 0, 5)])
	if v[2] == 1:
		return PackedStringArray()
	if v[2] == -1:
		return PackedStringArray(["left", "left"])
	if v[0] == 1:
		return PackedStringArray(["left"])
	if v[0] == -1:
		return PackedStringArray(["right"])
	return PackedStringArray(["down"]) if v[1] == 1 else PackedStringArray(["up"])


# --- which rings on which state -----------------------------------------------------------

static func shows(state: int) -> Dictionary:
	var on: bool = state >= 1 and state <= 6
	return {"needs": on, "parts": on, "hours": on}


# --- the view ---------------------------------------------------------------------------

static func view(m: Object, now_ms: int) -> Dictionary:
	var st: int = int(m.state)
	var seats: Array = seats_view(m, now_ms)
	return {"show": shows(st), "needs": needs_view(m, now_ms), "lowest": lowest(m), "hours": hours_view(m),
		"seats": seats, "plain": st == 1, "links": links_view(m, seats, now_ms), "votes": votes(m)}


## The six levels (null = absent): tick.levels, else tick.needs.
static func levels(m: Object) -> Array:
	for k in ["levels", "needs"]:
		var v: Variant = m.tick.get(k)
		if v is Array and (v as Array).size() == 6:
			return v
	return [null, null, null, null, null, null]


static func needs_view(m: Object, now_ms: int) -> Array:
	var lv: Array = levels(m)
	var op: Variant = m.tick.get("open")
	var today: Variant = m.tick.get("me_today")
	var out: Array = []
	for i in range(6):
		var level: Variant = lv[i]
		if level != null:
			level = clampf(float(level), 0.0, 1.0)
		var o: Variant = (op as Array)[i] if op is Array and (op as Array).size() == 6 else null
		var t0: int = int(m._flash_at[i])
		var flash: float = 0.0
		if t0 >= 0 and now_ms >= t0 and now_ms < t0 + FLASH_MS:
			flash = 1.0 - float(now_ms - t0) / float(FLASH_MS)
		var day: bool = (today is int or today is float) and ((int(today) >> i) & 1) == 1
		out.append({"level": level, "open": o, "flash": flash, "day": day})
	return out


## 0..5, or -1 (no line reads, or all six open: nothing to ask).
static func lowest(m: Object) -> int:
	var op: Variant = m.tick.get("open")
	if op is Array and (op as Array).size() == 6 and (op as Array).all(func(x: Variant) -> bool: return x == true):
		return -1
	var low: Variant = m.tick.get("lowest_line")
	if low is int or low is float:
		var i: int = int(low) - 1
		return i if i >= 0 and i < 6 else -1
	return -1


## The present period (0..11), or -1: tick.periods.present, else the tick's
## clock frame (local_hour), else the one clock.
static func present_period(m: Object) -> int:
	var per: Variant = m.tick.get("periods")
	if per is Dictionary and ((per as Dictionary).get("present") is int or (per as Dictionary).get("present") is float):
		return int((per as Dictionary)["present"])
	var fr: Variant = m.tick.get("frame")
	if fr is Dictionary and (fr as Dictionary).get("time") is Dictionary:
		var h: Variant = ((fr as Dictionary)["time"] as Dictionary).get("local_hour")
		if h is float or h is int:
			return Geo.hour_period(float(h) * 3600.0)
	return Geo.hour_period(float(Clock.the().local_seconds_of_day()))


static func hours_view(m: Object) -> Variant:
	var now: int = present_period(m)
	if now < 0:
		return null
	var per: Variant = m.tick.get("periods")
	var lived: Variant = (per as Dictionary).get("lived") if per is Dictionary else null
	var out: Array = []
	for k in range(12):
		if k == now:
			out.append("present")
		elif not (lived is Array) or (lived as Array).size() != 12:
			out.append("")
		elif k > now:
			out.append("future")
		else:
			var row: Variant = (lived as Array)[k]
			out.append("lived" if row is Dictionary and (row as Dictionary).get("figure") != null else "")
	return out


# --- the eight parts ------------------------------------------------------------------------

## The model's NODES key of a seat ("time.reach.giving" bits, bottom line first).
static func bits_of(seat: int) -> String:
	return "%d%d%d" % [seat & 1, (seat >> 1) & 1, (seat >> 2) & 1]


static func seat_of(bits: String) -> int:
	var s: int = 0
	for i in range(mini(3, bits.length())):
		if bits[i] == "1":
			s |= 1 << i
	return s


## What the app really holds of each part, by seat index: {part, state, reason, sig}.
## present: its own source exists now; dim: the source exists but is refused
## (a sense asked and denied, with no reading); absent: no source, with why.
static func part_states(m: Object) -> Array:
	var human: bool = m.human_here()
	var hexy: bool = m.hexy_here()
	var peers: Array = m._list("peers")
	var skills: int = m._list("skills").size() + m._list("records").size()
	var rc: Variant = m.tick.get("receipts_count")
	var receipts: int = int(rc) if rc is int or rc is float else 0
	var events: int = m._list("events").size()
	var denied: PackedStringArray = PackedStringArray()
	var perms: Variant = m.tick.get("permissions")
	if perms is Dictionary:
		for k in perms:
			if str((perms as Dictionary)[k]) == "denied":
				denied.append(String(k))
	var tm: Variant = m.tick.get("time_ms")
	# A sig changes only when the part's reading changes (a line flips, a peer
	# comes or goes), never with a value's drift: no pulse on an idle tick.
	var hl: Variant = m.tick.get("human_lines")
	var sig_senses: String = str(hl) if hl is Array else str(m.tick.get("H"))
	var hd: Variant = m.tick.get("heading")
	var wedge: String = str(int(floorf(fposmod(float(hd) + 22.5, 360.0) / 45.0))) if hd is float or hd is int else ""
	var peer_sig: PackedStringArray = PackedStringArray()
	for p in peers:
		if p is Dictionary:
			peer_sig.append("%s:%s" % [String((p as Dictionary).get("name", "")), String((p as Dictionary).get("ring", ""))])
	var out: Array = []
	out.resize(8)
	out[7] = _state("senses", human, "no sense granted yet" if m.allow_due() else "no sense reading yet", sig_senses,
		(", ".join(denied) + " " + m.DENIED) if not denied.is_empty() else "")
	out[5] = _state("brain", m.has_brain(), "no brain pack", "%s|%s" % [str(m.tick.get("X")), wedge])
	out[1] = _state("mesh", not peers.is_empty(), "no Hexy near", ",".join(peer_sig))
	out[0] = _state("q6", human and hexy, "needs human and hexy", "%s|%s" % [str(m.tick.get("H")), str(m.tick.get("X"))] if human and hexy else "")
	out[4] = _state("clock", (tm is int or tm is float) and int(tm) > 0, "no tick yet", str(present_period(m)))
	out[6] = _state("memory", skills > 0, "nothing taught yet", str(skills))
	out[2] = _state("journal", receipts + events > 0, "journal empty", "%d|%d" % [receipts, events])
	out[3] = _state("language", m.has_voice(), m.NO_VOICE_TEXT, str(m.has_voice()))
	return out


static func _state(part: String, present: bool, reason: String, sig: String, dim: String = "") -> Dictionary:
	var st: String = "present" if present else ("dim" if dim != "" else "absent")
	return {"part": part, "state": st, "reason": "" if present else (dim if dim != "" else reason), "sig": sig}


## The face key the frame lights on 02..07 ("" on 01 and 08).
static func face_key(m: Object) -> String:
	var st: int = int(m.state)
	return String(m.POS_KEY[st - 2]) if st >= 2 and st <= 7 else ""


## True when the part of `seat` belongs to face `key` (interface.nodes[].faces).
static func on_face(m: Object, seat: int, key: String) -> bool:
	var node: Dictionary = m.NODES.get(bits_of(seat), {})
	return key != "" and (node.get("faces", []) as Array).has(key)


static func seats_view(m: Object, now_ms: int) -> Array:
	var states: Array = part_states(m)
	var key: String = face_key(m)
	var out: Array = []
	for seat in range(8):
		var s: Dictionary = (states[seat] as Dictionary).duplicate()
		s.erase("sig")
		s["alpha"] = 1.0 if key == "" or on_face(m, seat, key) else FAINT
		s["pulse"] = _pulse(int(m._pulse_at[seat]), now_ms)
		out.append(s)
	return out


static func _pulse(t0: int, now_ms: int) -> float:
	if t0 < 0 or now_ms < t0 or now_ms >= t0 + PULSE_MS:
		return -1.0
	return float(now_ms - t0) / float(PULSE_MS)


## The twelve links, in frame_geometry.seat_links() order.
static func links_view(m: Object, seats: Array, now_ms: int) -> Array:
	var key: String = face_key(m)
	var out: Array = []
	var i: int = 0
	for l in Geo.seat_links():
		var a: int = int(l["a"])
		var b: int = int(l["b"])
		var both: bool = float((seats[a] as Dictionary)["pulse"]) >= 0.0 and float((seats[b] as Dictionary)["pulse"]) >= 0.0
		var touched: bool = i == int(m.flash_link) and now_ms < int(m.flash_until_ms)
		out.append({"a": a, "b": b, "on": on_face(m, a, key) and on_face(m, b, key), "shine": both or touched})
		i += 1
	return out


## The two elections (tick.seats, when present): a vote counts only while its
## sense is present (the logic pushes a seat only for a present sense with a
## score above zero, so score here is that positive gate, not a reading).
static func votes(m: Object) -> Variant:
	var s: Variant = m.tick.get("seats")
	if not (s is Dictionary):
		return null
	var out: Dictionary = {}
	for side in ["human", "hexy"]:
		var v: Variant = (s as Dictionary).get(side)
		if v is Dictionary and (v as Dictionary).get("seat") != null and bool((v as Dictionary).get("present", false)):
			out[side] = {"seat": int((v as Dictionary)["seat"]), "margin": float((v as Dictionary).get("margin", 0.0)),
				"score": 1.0, "fed": true}
		else:
			out[side] = null
	return out


## The part pair of a link (seat indices) -> the record's edge between them
## (interface.edges: the two faces both parts share).
static func edge_doc(m: Object, a: int, b: int) -> Dictionary:
	var fa: Array = (m.NODES.get(bits_of(a), {}) as Dictionary).get("faces", [])
	var fb: Array = (m.NODES.get(bits_of(b), {}) as Dictionary).get("faces", [])
	var common: Array = fa.filter(func(k: Variant) -> bool: return fb.has(k))
	for e in m.EDGES:
		var f: Array = (e as Dictionary)["faces"]
		if common.size() == 2 and f.has(common[0]) and f.has(common[1]):
			return e
	return {"faces": common, "tap": ""}


# --- what moved since the last tick -----------------------------------------------------------

## Called by the model's update: a part whose own source changed pulses; a
## line that gained a feed row flashes. The first tick only records.
static func note_tick(m: Object, now_ms: int) -> void:
	var states: Array = part_states(m)
	var first: bool = (m._sig as Array).is_empty()
	var sig: Array = []
	for seat in range(8):
		var s: String = String((states[seat] as Dictionary)["sig"])
		sig.append(s)
		if not first and s != String(m._sig[seat]):
			m._pulse_at[seat] = now_ms
	m._sig = sig
	var seen: Dictionary = m._feed_seen
	var known: bool = bool(m._feeds_known)
	for row in m._list("last_feeds"):
		if not (row is Dictionary):
			continue
		var line: Variant = (row as Dictionary).get("line")
		var t: Variant = (row as Dictionary).get("time_ms")
		if not (line is int or line is float) or not (t is int or t is float) or int(line) < 1 or int(line) > 6:
			continue
		var k: int = int(line)
		if not seen.has(k) or int(t) > int(seen[k]):
			if known and seen.get(k, -1) != int(t):
				m._flash_at[k - 1] = now_ms
			seen[k] = int(t)
	m._feeds_known = true


## Until when something of the frame moves (a pulse, a flash).
static func busy_until(m: Object) -> int:
	var t: int = 0
	for v in m._pulse_at:
		if int(v) >= 0:
			t = maxi(t, int(v) + PULSE_MS)
	for v in m._flash_at:
		if int(v) >= 0:
			t = maxi(t, int(v) + FLASH_MS)
	return t
