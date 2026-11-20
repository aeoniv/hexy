extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
## THE BOUNDARY CHECK (step B11, the gate "the boundary check refuses an image-
## or audio-shaped value in any message or journal entry, except the two named
## exceptions"). Before any message or journal entry leaves the phone, this
## walks it, at any depth, and says what is image- or audio-shaped in it.
##
## PURE: a value in, a sentence out ("" when the value is clean). No radio, no
## file, no clock.
##
## PORT OF event_is_clean, THE UNION OF THE THREE. The first prototype kept the
## rule three times, once per sense, each with its own list of key names:
##   scripts/body/body_sense.gd   lines 265-266 (the list), 316-338 (the walk)
##   scripts/brain/world_sense.gd lines 210-211 (the list), 240-262 (the walk)
##   scripts/voice/voice_sense.gd lines 254-255 (the list), 285-307 (the walk)
## The three walks are the same; the three lists differ, and a value that one
## sense would let through (a body event named "audio", a voice event named
## "frame") was a hole, so here the lists are one: KEY_PARTS. A KEY is refused
## when its lower-cased name holds any of the parts (so "face_image" and
## "raw_bytes" are caught as surely as "image" and "bytes"); a VALUE is refused
## when it is a packed array of bytes, floats, ints, vectors or colours, or an
## object, whatever it is called (a frame smuggled in under the name "detail"
## is still a frame).
##
## WHAT IS ADDED to the port, each in one line: a depth cap (a value nested
## deeper than MAX_DEPTH is refused: a dictionary that holds itself would
## otherwise never end); the two packed arrays the originals do not list and
## that are as image-shaped as the ones they do (PackedColorArray,
## PackedVector4Array); and, because the originals' comments say "a float/int
## array" is refused while their code refuses only the packed ones (a plain Array
## of floats, a list of pixel triples or a base64 text all passed), two limits
## the coordinator set, below.
## THE TWO LIMITS (the coordinator's numbers: no message of an act holds more; a
## song's piece and a shot's clip go only under their allowance):
##   MAX_NUMBERS  a list (an Array, at any depth) that holds more than 12
##                numbers, counted through its nested lists and dictionaries, is
##                refused: [[0,255,0], ...] is as many numbers as it has. A
##                packed array of numbers is refused at any length, as in the
##                originals.
##   MAX_TEXT     a text (a value or a key) of more than 256 characters is
##                refused.
## THE SIGNED ENVELOPE. The port's signing (journal/tangle.gd: RSA-2048, SHA-256)
## puts two fields in every signed thing (a wallet entry, a match wish, an act's
## message): "pk", the public key as base64 of its 294 bytes (392 characters),
## and "sg", the signature as base64 of its 256 bytes (344 characters). They are
## longer than MAX_TEXT, so they are judged as what they are: under the exact
## field names "pk" and "sg" (at any depth: a wallet entry sits in a list), a
## text passes only when it is the canonical base64 of exactly that many bytes
## (the length and the alphabet the signing gives), and a "pk" also only when it
## parses as a public key. Anything else of that length, under those names or any
## other, is refused as before. So a signed message can be checked whole. The
## signature's BYTES are shape-checked only (canonical base64 of 256 bytes): the
## signature is verified by the session that owns the message, not here.
## ONE AGGREGATE BOUND. Besides the per-value limits, without an allowance a
## value is refused when its text, as the exchanges serialize it (JSON.stringify,
## UTF-8 bytes) with the envelope fields "pk" and "sg" taken out, is longer than
## MAX_BYTES (1536): many short values cannot add up to a picture or a sound.
##
## THE TWO NAMED EXCEPTIONS are never guessed from a value. The caller passes
## an allowance, built with allowance(): its kind ("song" or "shot") and the ids
## of the phones it may go to. The song's pieces go to the joined phones: audio-
## shaped parts are let through to them. The shot goes to the phones in that
## shot: image-shaped parts are let through to them. A part that is both
## (bytes, buffer, clip), a long text and a long list of numbers (a piece, a
## clip) is let through by either. Nothing else is: not the other kind, not an
## object, not a phone outside the list, and never a journal entry (it has no
## destination). A malformed allowance is no allowance. WHO MAY HOLD AN
## ALLOWANCE (that a song piece is a song's, a clip a shot's) is the caller's:
## this file only keeps what is not allowed from leaving.

const Tangle := preload("res://scripts/logic/journal/tangle.gd")

const IMAGE := "image"
const AUDIO := "audio"
## A part that a picture, a sound or a clip may all be called.
const EITHER := "either"

const KIND_SONG := Spine.RADIO.song
const KIND_SHOT := Spine.RADIO.shot
## (ad2) An add-on's file in pieces, to the linked Hexy that asked for it: only
## the parts a file's piece is (a long text, bytes), never a picture or a sound.
const KIND_ADDON := Spine.RADIO.addon
## (mc1) A chat line between two Hexys linked directly: text only. Under this
## allowance a value passes only when it is exactly {"text": a text of 1 to
## CHAT_MAX_CHARS characters} or {"op": one of CHAT_OPS}; nothing else, no
## other key, no number, no list. Longer than MAX_TEXT (256) is let through up
## to 280 because a line of 280 is still a line, never a picture or a sound.
const KIND_CHAT := Spine.RADIO.chat
const RemoteCmdScript = preload("res://scripts/logic/body/remote_cmd.gd")
const CHAT_MAX_CHARS := 280
const CHAT_OPS: PackedStringArray = ["open", "leave"]

## A value nested deeper than this is refused (added; see above).
const MAX_DEPTH := 32
## A list that holds more numbers than this, at any depth, is refused (the
## coordinator's number; see above).
const MAX_NUMBERS := 12
## A text longer than this many characters is refused (the coordinator's number;
## see above).
const MAX_TEXT := 256
## The aggregate bound, in bytes of the serialized value without its envelope
## fields (chosen here, sa1d-fix.md section 4): six times MAX_TEXT, over what any
## act message, wallet entry or match wish holds.
const MAX_BYTES := 1536
## The signed envelope's fields (see above): "pk" is 294 bytes, 392 characters of
## base64; "sg" is Tangle.SIG_BYTES (256) bytes, 344 characters.
const FIELD_PK := "pk"
const FIELD_SG := "sg"
const PK_BYTES := 294
const PK_CHARS := 392
const SG_CHARS := 344

## Public keys already seen to parse (a cache: the answer is the same every time).
static var _keys_ok: Dictionary = {}
## The base64 alphabet and its padding, and the first four bytes of a 2048-bit
## RSA public key in DER (SEQUENCE, 0x122 long): checked before anything is
## decoded or parsed, so a text that is not a key is refused quietly.
static var _base64: RegEx = null
const DER_HEAD: PackedByteArray = [0x30, 0x82, 0x01, 0x22]

## The key names (parts of a key, lower case) and what each one is.
const KEY_PARTS: Dictionary = {
	# body_sense.gd 265 and world_sense.gd 210: the picture's honest names.
	"image": IMAGE, "frame": IMAGE, "pixel": IMAGE, "jpeg": IMAGE, "jpg": IMAGE,
	"png": IMAGE, "rgb": IMAGE, "yuv": IMAGE, "photo": IMAGE, "landmark": IMAGE,
	"thumb": IMAGE,
	# body_sense.gd 266 only.
	"mesh_points": IMAGE,
	# world_sense.gd 211 only.
	"crop": IMAGE, "bbox": IMAGE,
	# voice_sense.gd 254-255: the sound's honest names.
	"audio": AUDIO, "pcm": AUDIO, "wav": AUDIO, "sample": AUDIO, "waveform": AUDIO,
	"amplitude": AUDIO, "rms": AUDIO, "spectrum": AUDIO, "mfcc": AUDIO,
	"recording": AUDIO,
	# in two of the lists (bytes, buffer) or a name for either (clip, in the
	# voice list: a recorded clip, and a shot is a clip too).
	"bytes": EITHER, "buffer": EITHER, "clip": EITHER,
}


## The allowance for one of the two exceptions: {"kind", "to"}; {} (none) when
## the kind is not "song" or "shot". `to` are the ids of the phones it may go to.
static func allowance(kind: String, to: Array) -> Dictionary:
	if kind != KIND_SONG and kind != KIND_SHOT and kind != KIND_ADDON and kind != KIND_CHAT:
		return {}
	var ids: Array = []
	for v: Variant in to:
		if v is String and String(v) != "" and not ids.has(String(v)):
			ids.append(String(v))
	ids.sort()
	return {"kind": kind, "to": ids}


## What the allowance lets through to `dest`: the classes of part. [] when the
## allowance is none, malformed, or does not name `dest`.
static func _permit(dest: String, allow: Variant) -> Array:
	if dest == "" or not allow is Dictionary:
		return []
	var a: Dictionary = allow
	var to: Variant = a.get("to", null)
	if not to is Array or not (to as Array).has(dest):
		return []
	var kind: Variant = a.get("kind", null)
	if kind is String:
		match String(kind):
			KIND_SONG:
				return [AUDIO, EITHER]
			KIND_SHOT:
				return [IMAGE, EITHER]
			KIND_ADDON:
				return [EITHER]
	return []


## What a value's type is, as a class of part; "" when it is no such part.
## An object is "object": no allowance lets one through.
static func _value_class(t: int) -> String:
	match t:
		TYPE_PACKED_BYTE_ARRAY:
			return EITHER
		TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, \
		TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY:
			return AUDIO
		TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, \
		TYPE_PACKED_VECTOR4_ARRAY, TYPE_PACKED_COLOR_ARRAY:
			return IMAGE
		TYPE_OBJECT:
			return "object"
	return ""


## (mc1) "" when `value` is one chat message (see KIND_CHAT); else why not.
static func chat_refusal(value: Variant) -> String:
	if not value is Dictionary:
		return "a chat message is a dictionary"
	var d: Dictionary = value
	# (gd6) the body remote's command rides the same direct link; its exact shape is
	# scripts/logic/body/remote_cmd.gd (op, action on the allow-list, from, seq).
	if d.get("op") is String and String(d["op"]) == RemoteCmdScript.OP:
		return RemoteCmdScript.shape_refusal(d)
	if d.size() != 1:
		return "a chat message holds one field"
	if d.has("op"):
		return "" if d["op"] is String and CHAT_OPS.has(String(d["op"])) else "a chat op is open or leave"
	if not d.has("text") or not d["text"] is String:
		return "a chat message is text only"
	var n: int = String(d["text"]).length()
	if n < 1 or n > CHAT_MAX_CHARS:
		return "a chat line is 1 to %d characters, not %d" % [CHAT_MAX_CHARS, n]
	return ""


## "" when `value` is clean to go to `dest` under `allow`; else one sentence
## naming the first image- or audio-shaped part found and where. `dest` is the
## id of the phone it goes to ("" for a journal entry, or when there is none).
## `allow` is allowance()'s answer ({} for none).
static func refusal(value: Variant, dest: String = "", allow: Variant = {}) -> String:
	if allow is Dictionary and (allow as Dictionary).get("kind") is String and String((allow as Dictionary)["kind"]) == KIND_CHAT:
		# (mc1) The chat's own shape, and only to the phones it names.
		var to: Variant = (allow as Dictionary).get("to")
		if dest == "" or not to is Array or not (to as Array).has(dest):
			return "a chat line goes only to the Hexy it names"
		return chat_refusal(value)
	var permit: Array = _permit(dest, allow)
	var why: String = _walk(value, "", 0, permit)
	if why != "" or not permit.is_empty():
		return why
	var size: int = JSON.stringify(_bare(value, 0)).to_utf8_buffer().size()
	if size > MAX_BYTES:
		return "the value is %d bytes serialized without its envelope, more than %d" % [size, MAX_BYTES]
	return ""


## `value` with the envelope fields "pk" and "sg" that are what they claim to be
## taken out, at any depth (a copy; the walk has judged every other part).
static func _bare(value: Variant, depth: int) -> Variant:
	if depth > MAX_DEPTH:
		return null
	if value is Dictionary:
		var out: Dictionary = {}
		for k: Variant in (value as Dictionary):
			var v: Variant = (value as Dictionary)[k]
			if k is String and (String(k) == FIELD_PK or String(k) == FIELD_SG) and _envelope_ok(String(k), v):
				continue
			out[k] = _bare(v, depth + 1)
		return out
	if value is Array:
		var a: Array = []
		for v: Variant in (value as Array):
			a.append(_bare(v, depth + 1))
		return a
	return value


static func is_clean(value: Variant, dest: String = "", allow: Variant = {}) -> bool:
	return refusal(value, dest, allow) == ""


## One message to several phones: {"clean": [ids it may go to, in the order
## given], "refused": {id: sentence}}. Each destination is judged on its own,
## so the allowance applies only to the phones it names.
static func split(value: Variant, to: Array, allow: Variant = {}) -> Dictionary:
	var clean: Array = []
	var refused: Dictionary = {}
	for v: Variant in to:
		var id: String = str(v)
		var why: String = refusal(value, id, allow)
		if why == "":
			clean.append(id)
		else:
			refused[id] = why
	return {"clean": clean, "refused": refused}


static func _walk(value: Variant, path: String, depth: int, permit: Array) -> String:
	var where: String = path if path != "" else "the value"
	if depth > MAX_DEPTH:
		return "%s is nested deeper than %d" % [where, MAX_DEPTH]
	match typeof(value):
		TYPE_DICTIONARY:
			var d: Dictionary = value
			for k: Variant in d:
				if k is String and (String(k) == FIELD_PK or String(k) == FIELD_SG) and _envelope_ok(String(k), d[k]):
					continue
				var name: String = str(k).to_lower()
				if name.length() > MAX_TEXT and not permit.has(EITHER):
					return "%s is a key of %d characters, more than %d" % [_join(path, name.substr(0, 16) + "..."), name.length(), MAX_TEXT]
				for part: String in KEY_PARTS:
					if name.find(part) != -1 and not permit.has(String(KEY_PARTS[part])):
						return "%s is %s (the key holds \"%s\")" % [_join(path, str(k)), _shape(String(KEY_PARTS[part])), part]
				var inner: String = _walk(d[k], str(k) if path == "" else "%s.%s" % [path, str(k)], depth + 1, permit)
				if inner != "":
					return inner
			return ""
		TYPE_ARRAY:
			var a: Array = value
			if not permit.has(EITHER) and _numbers_in(a, 0) > MAX_NUMBERS:
				return "%s holds more than %d numbers (a list of samples or pixels)" % [where, MAX_NUMBERS]
			for i in a.size():
				var inner: String = _walk(a[i], "%s[%d]" % [path, i], depth + 1, permit)
				if inner != "":
					return inner
			return ""
	if typeof(value) == TYPE_STRING or typeof(value) == TYPE_STRING_NAME:
		if str(value).length() > MAX_TEXT and not permit.has(EITHER):
			return "%s is a text of %d characters, more than %d" % [where, str(value).length(), MAX_TEXT]
		return ""
	if typeof(value) == TYPE_PACKED_STRING_ARRAY and not permit.has(EITHER):
		for s: String in (value as PackedStringArray):
			if s.length() > MAX_TEXT:
				return "%s holds a text of %d characters, more than %d" % [where, s.length(), MAX_TEXT]
		return ""
	var cls: String = _value_class(typeof(value))
	if cls != "" and not permit.has(cls):
		return "%s is %s (%s)" % [where, _shape(cls), type_string(typeof(value))]
	return ""


## Is `value` what the signed envelope's field `field` ("pk" or "sg") is: the
## canonical base64 of exactly its bytes, and a "pk" a public key that parses.
static func _envelope_ok(field: String, value: Variant) -> bool:
	if not value is String:
		return false
	var s: String = value
	var pk: bool = field == FIELD_PK
	if s.length() != (PK_CHARS if pk else SG_CHARS):
		return false
	if _base64 == null:
		_base64 = RegEx.new()
		_base64.compile("^[A-Za-z0-9+/]+={0,2}$")
	if _base64.search(s) == null:
		return false
	var raw: PackedByteArray = Marshalls.base64_to_raw(s)
	if raw.size() != (PK_BYTES if pk else Tangle.SIG_BYTES) or Marshalls.raw_to_base64(raw) != s:
		return false
	if pk and raw.slice(0, 4) != DER_HEAD:
		return false
	if pk and not _keys_ok.has(s):
		var key: CryptoKey = CryptoKey.new()
		if key.load_from_string(Tangle.to_pem(s), true) != OK:
			return false
		if _keys_ok.size() >= 64:
			_keys_ok.clear()
		_keys_ok[s] = true
	return true


## How many numbers (an int or a float, not a bool) `value` holds below it, at
## any depth, through lists and dictionaries; counting stops once it is past
## MAX_NUMBERS.
static func _numbers_in(value: Variant, depth: int) -> int:
	if depth > MAX_DEPTH:
		return 0
	var n: int = 0
	match typeof(value):
		TYPE_INT, TYPE_FLOAT:
			return 1
		TYPE_ARRAY:
			for v: Variant in (value as Array):
				n += _numbers_in(v, depth + 1)
				if n > MAX_NUMBERS:
					return n
		TYPE_DICTIONARY:
			for k: Variant in (value as Dictionary):
				n += _numbers_in((value as Dictionary)[k], depth + 1)
				if n > MAX_NUMBERS:
					return n
	return n


static func _join(path: String, key: String) -> String:
	return key if path == "" else "%s.%s" % [path, key]


static func _shape(cls: String) -> String:
	match cls:
		IMAGE:
			return "image-shaped"
		AUDIO:
			return "audio-shaped"
		EITHER:
			return "image- or audio-shaped"
	return "an object, which could hold either"
