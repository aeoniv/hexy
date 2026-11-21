extends RefCounted
## (b176, owner: "Share look and share don't work") THE CAMERA, PHONE TO PHONE. Share's two
## camera acts, end to end over the mesh's own fabric events (P2P Nearby, never a router):
##   share (the "live" cell)  this phone's camera picture, shrunk to a small JPEG, is sent to
##                            the Hexys near about PEEK_MS apart (KIND_FRAME), while it is on
##   look                     shows the newest picture a near Hexy shares; turning it on asks
##                            the near Hexys to share (KIND_ASK: their Share says so; the
##                            camera never opens without its owner's tap)
## Pure: no node, no camera, no clock (every call takes now_ms); the shell sends what
## `frame_body` returns through the fabric and hands back what arrives through `on_event`.
##   hexy proof: peek_send seq=<n> bytes=<b>        (every 10th frame)
##   hexy proof: peek_seen src=<id8> seq=<n> bytes=<b>  (every 10th frame)

const KIND_FRAME: String = "peek"
const KIND_ASK: String = "peek_ask"
const PEEK_MS: int = 600
## A picture is at most this wide and this many bytes (one Nearby message holds 32 KB).
const MAX_W: int = 192
const MAX_BYTES: int = 18000
## A share not heard from for this long is gone.
const STALE_MS: int = 4000

var sending: bool = false
var watching: bool = false
var sent: int = 0
var _sent_ms: int = -1000000
## src -> {jpg: PackedByteArray, seq, ms}
var frames: Dictionary = {}
## The last Hexy that asked to look, and when ("" none).
var asked_by: String = ""
var asked_ms: int = -1000000


static func shrink(jpeg: PackedByteArray) -> PackedByteArray:
	var img := Image.new()
	if jpeg.is_empty() or img.load_jpg_from_buffer(jpeg) != OK:
		return PackedByteArray()
	if img.get_width() > MAX_W:
		img.resize(MAX_W, maxi(1, int(round(float(img.get_height()) * float(MAX_W) / float(img.get_width())))), Image.INTERPOLATE_BILINEAR)
	for q: float in [0.6, 0.4, 0.25]:
		var out: PackedByteArray = img.save_jpg_to_buffer(q)
		if out.size() <= MAX_BYTES:
			return out
	return PackedByteArray()


## Whether a frame is due now (sharing, PEEK_MS since the last).
func due(now_ms: int) -> bool:
	return sending and now_ms - _sent_ms >= PEEK_MS


## The fabric body of this phone's next frame ({} when the picture will not go).
func frame_body(id: String, jpeg: PackedByteArray, now_ms: int) -> Dictionary:
	var small: PackedByteArray = shrink(jpeg)
	if small.is_empty():
		return {}
	_sent_ms = now_ms
	sent += 1
	if sent % 10 == 1:
		print("hexy proof: peek_send seq=%d bytes=%d" % [sent, small.size()])
	return {"id": id, "seq": sent, "jpg": Marshalls.raw_to_base64(small)}


static func ask_body(id: String) -> Dictionary:
	return {"id": id}


## A fabric event: true when it was a peek kind (handled).
func on_event(src: String, kind: String, body: Dictionary, now_ms: int) -> bool:
	if kind == KIND_ASK:
		asked_by = src
		asked_ms = now_ms
		print("hexy proof: peek_asked src=%s" % src.left(8))
		return true
	if kind != KIND_FRAME:
		return false
	var b64: Variant = body.get("jpg")
	if not (b64 is String):
		return true
	var jpg: PackedByteArray = Marshalls.base64_to_raw(String(b64))
	if jpg.is_empty() or jpg.size() > MAX_BYTES:
		return true
	var seq: int = int(body.get("seq", 0))
	frames[src] = {"jpg": jpg, "seq": seq, "ms": now_ms}
	if seq % 10 == 1:
		print("hexy proof: peek_seen src=%s seq=%d bytes=%d" % [src.left(8), seq, jpg.size()])
	return true


## The newest live picture from a near Hexy: {src, jpg, seq, ms} or {}.
func newest(now_ms: int) -> Dictionary:
	var best: Dictionary = {}
	for src: String in frames:
		var f: Dictionary = frames[src]
		if now_ms - int(f.ms) > STALE_MS:
			continue
		if best.is_empty() or int(f.ms) > int(best.ms):
			best = f.duplicate()
			best["src"] = src
	return best
