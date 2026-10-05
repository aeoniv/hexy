extends RefCounted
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
##                refused. NOTE for the wiring lane: a signature envelope
##                (public key about 392 characters, signature 344) is longer
##                than that, so the signed envelope is not checked here as a
##                text: act_session.gd checks the body of a message, that is,
##                without its "pk" and "sg", and a wallet entry or a match
##                wish, which carry the same two, must be checked the same way.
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

const IMAGE := "image"
const AUDIO := "audio"
## A part that a picture, a sound or a clip may all be called.
const EITHER := "either"

const KIND_SONG := "song"
const KIND_SHOT := "shot"

## A value nested deeper than this is refused (added; see above).
const MAX_DEPTH := 32
## A list that holds more numbers than this, at any depth, is refused (the
## coordinator's number; see above).
const MAX_NUMBERS := 12
## A text longer than this many characters is refused (the coordinator's number;
## see above).
const MAX_TEXT := 256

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
	if kind != KIND_SONG and kind != KIND_SHOT:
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


## "" when `value` is clean to go to `dest` under `allow`; else one sentence
## naming the first image- or audio-shaped part found and where. `dest` is the
## id of the phone it goes to ("" for a journal entry, or when there is none).
## `allow` is allowance()'s answer ({} for none).
static func refusal(value: Variant, dest: String = "", allow: Variant = {}) -> String:
	return _walk(value, "", 0, _permit(dest, allow))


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
