extends RefCounted
## VMC OUT — the solved skeleton, as OSC, on UDP 39539. Phase 18c, the last half.
##
## THE SEAM THIS FILE EXISTS TO FIT, AND IT IS SOMEBODY ELSE'S AND MUST NOT
## MOVE. `ix64-havata`'s `scripts/producers/vmc_producer.gd` already binds UDP
## 39539 and parses OSC — it was written for MeowFace, VSeeFace and XR Animator,
## it is in that repo's test battery, and it drives the avatar twin through the
## `godot_vmc_tracker` addon's bone table. Nothing in this build gets to change
## it. So the whole design ruling of this file is: BE INDISTINGUISHABLE FROM
## VSEEFACE ON THE WIRE. A drawer of phones becomes just another VMC sender, and
## the avatar does not know or care that its shoulder is a Galaxy A22 in a sock.
##
## THE FORMAT, EXACTLY, read off that parser's own `_read_string` /
## `_read_float` / `_dispatch`:
##
##   * BIG-ENDIAN. Every int32 and float32 on this wire is network order, which
##     is the opposite of everything else in this build — see [put_f32], where
##     the four bytes are reversed on the way out, once, in one place.
##   * STRINGS are null-terminated and padded with nulls to a 4-BYTE BOUNDARY.
##     A string whose length is already a multiple of four still gets four more
##     nulls, because the terminator itself must be inside the padding. Get this
##     wrong and the receiver reads the type tags out of the middle of a bone
##     name and drops the whole packet silently.
##   * A MESSAGE is: address string, then a type-tag string beginning with ','
##     then one character per argument, then the arguments back to back.
##   * A BUNDLE is: "#bundle", an 8-byte timetag, then [int32 size][element]
##     repeated. The receiver hands a whole bundle to the addon in ONE call
##     (`vmc_producer._parse_element` -> `_source._on_osc_packet(_entries)`), so
##     a frame of bones MUST arrive as one bundle or the addon will do its
##     relative-to-absolute walk seventeen times on seventeen partial bodies.
##
##   /VMC/Ext/Bone/Pos  ,sfffffff  name px py pz qx qy qz qw
##
## THE TIMETAG IS 1 — "immediately", the OSC constant, and it is what every VMC
## sender in the wild puts there. The real instant already lives in the mesh
## stream's stamps and in the clock road that placed them; putting a second,
## differently-based time in the bundle would invite a receiver to choose the
## wrong one.
##
## PURE UP TO THE SOCKET. Every encoder below is static and allocates nothing
## but its own buffer, so `tests/mocap_smoke.gd` builds a real packet and
## decodes it back to bone, position and quaternion with no network in the room.
## The socket is the last twenty lines and does nothing but `put_packet`.

const PORT := 39539
const ADDR_BONE := "/VMC/Ext/Bone/Pos"
const ADDR_OK := "/VMC/Ext/OK"
## The OSC "immediately" timetag: 63 zero bits and a one.
const TIMETAG_IMMEDIATE := 1

## THE MTU THIS MUST NOT CROSS. A 17-bone bundle is about 17 x 60 = 1020 bytes
## plus 16 of bundle header, so a whole body fits inside one datagram with room
## to spare — which is the reason the bones are sent as ONE bundle rather than
## as a burst of messages that could arrive interleaved with the next frame's.
const MAX_PACKET := 1472


## ── the primitives ───────────────────────────────────────────────────────────

## An OSC string: UTF-8, then AT LEAST one null, padded to four bytes. The
## `+ 1` before the rounding is the whole subtlety — a 4-character name gets 4
## nulls, not 0, because the terminator may not be optimised away.
static func put_string(buf: PackedByteArray, s: String) -> void:
	var raw := s.to_utf8_buffer()
	buf.append_array(raw)
	var pad := 4 - (raw.size() % 4)
	for _i in pad:
		buf.append(0)


## int32, big-endian.
static func put_i32(buf: PackedByteArray, v: int) -> void:
	buf.append((v >> 24) & 0xFF)
	buf.append((v >> 16) & 0xFF)
	buf.append((v >> 8) & 0xFF)
	buf.append(v & 0xFF)


## float32, big-endian. Godot encodes little-endian and there is no flag to ask
## it otherwise, so the four bytes are written and then reversed — here, once,
## rather than at seven call sites per bone.
static func put_f32(buf: PackedByteArray, v: float) -> void:
	var tmp := PackedByteArray()
	tmp.resize(4)
	tmp.encode_float(0, v)
	buf.append(tmp[3])
	buf.append(tmp[2])
	buf.append(tmp[1])
	buf.append(tmp[0])


## ONE MESSAGE, whole: address, type tags, arguments. `tags` is the tag string
## WITHOUT its leading comma — "sfffffff" for a bone — and `args` must match it
## one for one. A mismatch returns an empty array rather than a packet that
## would desynchronise the receiver's parser for the rest of the bundle.
static func message(address: String, tags: String, args: Array) -> PackedByteArray:
	var buf := PackedByteArray()
	if args.size() != tags.length():
		return buf
	put_string(buf, address)
	put_string(buf, "," + tags)
	for i in tags.length():
		match tags[i]:
			"f":
				put_f32(buf, float(args[i]))
			"i":
				put_i32(buf, int(args[i]))
			"s":
				put_string(buf, String(args[i]))
			_:
				return PackedByteArray()
	return buf


## ONE BUNDLE around a list of already-encoded messages.
static func bundle(messages: Array) -> PackedByteArray:
	var buf := PackedByteArray()
	put_string(buf, "#bundle")
	# The timetag is 8 bytes: the high word is zero, the low word is 1.
	put_i32(buf, 0)
	put_i32(buf, TIMETAG_IMMEDIATE)
	for m: PackedByteArray in messages:
		put_i32(buf, m.size())
		buf.append_array(m)
	return buf


## ── the frame ────────────────────────────────────────────────────────────────

## ONE BONE. The argument order is the receiver's: name, then position, then the
## quaternion as x,y,z,w — and W IS LAST, which is the convention VMC uses and
## the opposite of the order a Godot `Quaternion(x,y,z,w)` prints in some
## debuggers. It is written out longhand here so it cannot be shuffled.
static func bone_message(name: String, p: Vector3, q: Quaternion) -> PackedByteArray:
	return message(ADDR_BONE, "sfffffff",
		[name, p.x, p.y, p.z, q.x, q.y, q.z, q.w])


## THE WHOLE SOLVED BODY AS ONE DATAGRAM. `bones` is exactly what
## `suit_solver.solve()` put in its `bones` key — name -> {pos, rot}.
##
## THE ORDER IS `SuitSolver.BONES`' ORDER, NOT THE DICTIONARY'S. The receiver's
## addon walks relative bone poses into absolute ones and a child that arrived
## before its parent would be composed against a stale frame; a Dictionary's
## iteration order is an implementation detail and is not a thing to hang an
## avatar's elbow on. `order` is that topological list.
static func frame(bones: Dictionary, order: Array) -> PackedByteArray:
	var msgs: Array = []
	for name: String in order:
		var b: Variant = bones.get(name, null)
		if not (b is Dictionary):
			continue
		var d := b as Dictionary
		msgs.append(bone_message(name, d["pos"] as Vector3, d["rot"] as Quaternion))
	if msgs.is_empty():
		return PackedByteArray()
	return bundle(msgs)


## THE ALIVENESS PING. `vmc_producer._dispatch` treats bone traffic as aliveness
## too (its own "ALIVENESS AMENDMENT"), so this is not strictly needed — but a
## sender that goes quiet between takes should say it is still there, and one
## empty message a second is cheaper than a body.
static func ok_message() -> PackedByteArray:
	return message(ADDR_OK, "i", [1])


## Just the bone names, in the order [frame] wants them. Kept here so a caller
## does not have to know `SuitSolver.BONES` is a table of dictionaries.
static func order_from(bone_table: Array) -> Array:
	var out: Array = []
	for b: Dictionary in bone_table:
		out.append(String(b["name"]))
	return out


## ── the socket, and nothing else ─────────────────────────────────────────────

var _udp: PacketPeerUDP = null
var _host := "127.0.0.1"
var _port := PORT
var _sent := 0


## Point at a consumer. `host` is a loopback by default because the commonest
## rig is the avatar running on the same desk; a phone on the mesh passes the
## machine's LAN address.
func open(host: String = "127.0.0.1", port: int = PORT) -> bool:
	close()
	_host = host
	_port = port
	_udp = PacketPeerUDP.new()
	if _udp.set_dest_address(host, port) != OK:
		_udp = null
		return false
	return true


func close() -> void:
	if _udp != null:
		_udp.close()
		_udp = null


func is_open() -> bool:
	return _udp != null


func packets_sent() -> int:
	return _sent


## SEND ONE ENCODED PACKET. Refuses an empty one and refuses one past the MTU:
## a fragmented VMC frame is a frame the receiver drops whole, and half a body
## is worse than a late one.
func send(packet: PackedByteArray) -> bool:
	if _udp == null or packet.is_empty() or packet.size() > MAX_PACKET:
		return false
	if _udp.put_packet(packet) != OK:
		return false
	_sent += 1
	return true


func state() -> Dictionary:
	return {"open": is_open(), "host": _host, "port": _port, "sent": _sent}
