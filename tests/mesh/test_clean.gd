extends SceneTree
## Step B11, the boundary check (scripts/logic/mesh/clean.gd): nothing image- or
## audio-shaped leaves a phone by accident, in any message or journal entry,
## except the two named exceptions, each passed in as an explicit allowance.
##
## Gate held here: "the boundary check refuses an image- or audio-shaped value in
## any message or journal entry, except the two named exceptions, each with its
## own test". The song's pieces to the joined phones and the shot to the phones
## in that shot are each tried with the allowance, without it, to a phone it does
## not name, and with the other kind's parts.

const Clean := preload("res://scripts/logic/mesh/clean.gd")
const Tangle := preload("res://scripts/logic/journal/tangle.gd")
const Keys := preload("res://tests/mesh/support/keys.gd")
const SRC := "res://scripts/logic/mesh/clean.gd"

## The three originals' lists, as they stand in the first prototype (read-only
## source), so the union is proved against them and not against itself.
const BODY_LIST: Array[String] = ["image", "frame", "bytes", "pixel", "jpeg", "jpg",
	"png", "rgb", "yuv", "buffer", "photo", "landmark", "mesh_points", "thumb"]  # scripts/body/body_sense.gd 265-266
const WORLD_LIST: Array[String] = ["image", "frame", "bytes", "pixel", "jpeg", "jpg",
	"png", "rgb", "yuv", "buffer", "photo", "landmark", "thumb", "crop", "bbox"]  # scripts/brain/world_sense.gd 210-211
const VOICE_LIST: Array[String] = ["audio", "pcm", "wav", "sample", "buffer", "bytes",
	"waveform", "amplitude", "rms", "spectrum", "mfcc", "recording", "clip"]  # scripts/voice/voice_sense.gd 254-255

const A := "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
const B := "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
const C := "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"

var failures: int = 0
var checks: int = 0


func check(ok: bool, label: String) -> void:
	checks += 1
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	print("\n--- TEST CLEAN (B11, the boundary check) ---")
	_test_controls()
	_test_union()
	_test_depth()
	_test_values()
	_test_limits()
	_test_envelope()
	_test_aggregate()
	_test_allowance_shape()
	_test_song()
	_test_shot()
	_test_neither_leaks()
	_test_split()
	_test_source()
	print("--- %d checks, %d failed ---" % [checks, failures])
	quit(1 if failures > 0 else 0)


## A dictionary `n` levels deep: {"k": {"k": ... leaf}}.
func _nest(n: int, leaf: Variant) -> Variant:
	var v: Variant = leaf
	for i in n:
		v = {"k": v}
	return v


func _test_controls() -> void:
	check(not Clean.is_clean({"a": [{"b": {"frame": 1}}]}), "control: a forbidden key at depth is found")
	check(Clean.is_clean({"m": "act_start", "at": 105000, "members": ["x", "y"], "args": {"period_ms": 600}}), "control: a message of plain words and numbers is clean")
	check(Clean.is_clean({}) and Clean.is_clean([]) and Clean.is_clean(null) and Clean.is_clean("text") and Clean.is_clean(5) and Clean.is_clean(1.5) and Clean.is_clean(true),
		"control: empty, null and plain values are clean")
	var why: String = Clean.refusal({"sound": {"pcm": 1}})
	check(why.contains("pcm") and why.contains("sound.pcm") and why.contains("audio-shaped"), "the sentence names the key, where it is and what shape it is (%s)" % why)
	why = Clean.refusal([1, [2, {"frame": 3}]])
	check(why.contains("[1][1].frame") or why.contains("frame"), "the sentence names a key found inside arrays (%s)" % why)


func _test_union() -> void:
	var all: Dictionary = {}
	for list: Array in [BODY_LIST, WORLD_LIST, VOICE_LIST]:
		for part: String in list:
			all[part] = true
	var missing: Array = []
	for part: String in all:
		if not Clean.KEY_PARTS.has(part):
			missing.append(part)
	check(missing.is_empty(), "the union holds every part of the three originals' lists (%d parts; missing %s)" % [all.size(), str(missing)])
	check(Clean.KEY_PARTS.size() == all.size(), "and nothing else (%d == %d)" % [Clean.KEY_PARTS.size(), all.size()])
	var refused: int = 0
	for part: String in all:
		if not Clean.is_clean({"x": {"a_%s_b" % part: 1}}):
			refused += 1
	check(refused == all.size(), "each of the %d parts refuses a key that holds it, at depth" % all.size())
	# the three, each sense's own word, now caught by every sense's rule
	check(not Clean.is_clean({"audio": 1}) and not Clean.is_clean({"frame": 1}) and not Clean.is_clean({"bbox": 1}) and not Clean.is_clean({"mesh_points": 1}),
		"a body event named for the voice list, a voice event named for the world list: all refused (the three lists are one)")
	check(not Clean.is_clean({"Frame": 1}) and not Clean.is_clean({"IMAGE": 1}) and not Clean.is_clean({"Raw_PCM": 1}), "the key is read in lower case")
	check(not Clean.is_clean({"face_image": 1}) and not Clean.is_clean({"raw_bytes": 1}) and not Clean.is_clean({"thumbnail": 1}) and not Clean.is_clean({"audio_clip": 1}),
		"a part is found inside a longer name (face_image, raw_bytes, thumbnail)")
	check(not Clean.is_clean({5: {"frame": 1}}) and Clean.is_clean({5: "x"}), "a key that is not a string is read as its text")
	check(Clean.is_clean({"state": "walking", "conf": 0.5, "at": 12, "dur_ms": 3000, "backend": "mock"}), "a body event of the first prototype (state, conf, at, dur_ms, backend) is clean")
	# classes
	var cls: Dictionary = {}
	for part: String in Clean.KEY_PARTS:
		cls[String(Clean.KEY_PARTS[part])] = true
	check(cls.has(Clean.IMAGE) and cls.has(Clean.AUDIO) and cls.has(Clean.EITHER) and cls.size() == 3, "every part is an image part, an audio part or either")
	check(Clean.KEY_PARTS["bytes"] == Clean.EITHER and Clean.KEY_PARTS["buffer"] == Clean.EITHER and Clean.KEY_PARTS["clip"] == Clean.EITHER
		and Clean.KEY_PARTS["frame"] == Clean.IMAGE and Clean.KEY_PARTS["pcm"] == Clean.AUDIO, "bytes, buffer and clip are either; frame is a picture; pcm is a sound")


func _test_depth() -> void:
	check(Clean.is_clean(_nest(Clean.MAX_DEPTH, 1)), "a value nested %d deep is checked and clean" % Clean.MAX_DEPTH)
	var deep: String = Clean.refusal(_nest(Clean.MAX_DEPTH + 1, 1))
	check(deep != "" and deep.contains("deeper"), "a value nested deeper than %d is refused (%s)" % [Clean.MAX_DEPTH, deep])
	check(not Clean.is_clean(_nest(20, {"pixel": 1})), "a forbidden key 20 levels down is found")
	check(not Clean.is_clean({"a": [[[[{"b": [{"c": {"yuv": 0}}]}]]]]}), "a forbidden key down dictionaries and arrays alternately is found")
	var loop: Dictionary = {"x": 1}
	loop["me"] = loop
	check(Clean.refusal(loop).contains("deeper"), "a dictionary that holds itself is refused, not followed for ever")
	loop.clear()
	check(Clean.is_clean([[[[[[[[[[1]]]]]]]]]]), "ten arrays down, plain numbers: clean")


func _test_values() -> void:
	var cases: Array = [
		["PackedByteArray", PackedByteArray([1, 2, 3])],
		["PackedFloat32Array", PackedFloat32Array([0.1, 0.2])],
		["PackedFloat64Array", PackedFloat64Array([0.1])],
		["PackedInt32Array", PackedInt32Array([1, 2])],
		["PackedInt64Array", PackedInt64Array([1])],
		["PackedVector2Array", PackedVector2Array([Vector2(1, 2)])],
		["PackedVector3Array", PackedVector3Array([Vector3(1, 2, 3)])],
		["PackedVector4Array", PackedVector4Array([Vector4(1, 2, 3, 4)])],
		["PackedColorArray", PackedColorArray([Color(1, 0, 0)])],
	]
	for item: Array in cases:
		var v: Variant = item[1]
		check(not Clean.is_clean({"detail": v}) and not Clean.is_clean([v]) and not Clean.is_clean(v) and not Clean.is_clean({"a": {"b": [v]}}),
			"%s is refused under any name, at the top, in an array and at depth" % String(item[0]))
	var img: Image = Image.create(2, 2, false, Image.FORMAT_RGB8)
	check(not Clean.is_clean({"detail": img}) and not Clean.is_clean({"detail": RefCounted.new()}) and not Clean.is_clean([RefCounted.new()]),
		"an object (an Image, any RefCounted) is refused: it could hold a picture or a sound")
	check(Clean.is_clean({"s": PackedStringArray(["a", "b"])}), "a packed array of strings is clean")
	check(Clean.is_clean({"a": [0.1, 0.2, 0.3, 0.4]}) and Clean.is_clean({"data": "AAECAwQFBgc=", "n": 8}), "a short list of numbers and a short text are clean")


## The two limits, each at its edge: a list of more than 12 numbers and a text
## of more than 256 characters are refused without an allowance, whatever they
## are called and at any depth; 12 and 256 pass.
func _test_limits() -> void:
	check(Clean.MAX_NUMBERS == 12 and Clean.MAX_TEXT == 256, "limits: the coordinator's numbers, 12 numbers and 256 characters, are the constants at the top")
	var twelve: Array = []
	for i in 12:
		twelve.append(i)
	var thirteen: Array = twelve.duplicate()
	thirteen.append(12)
	check(Clean.is_clean({"detail": twelve}) and not Clean.is_clean({"detail": thirteen}), "limits: a list of 12 numbers passes, 13 is refused (%s)" % Clean.refusal({"detail": thirteen}))
	check(Clean.is_clean(twelve) and not Clean.is_clean(thirteen) and not Clean.is_clean({"a": {"b": [thirteen]}}) and not Clean.is_clean([[thirteen]]), "limits: at the top, in a list and at depth")
	var floats: Array = []
	for i in 13:
		floats.append(float(i) * 0.5)
	check(not Clean.is_clean({"samples_of_nothing": floats}) and not Clean.is_clean({"x": floats}), "limits: floats count as numbers, whatever the list is called")
	var texts: Array = []
	for i in 13:
		texts.append("t%d" % i)
	check(Clean.is_clean({"x": texts}), "limits: a list of 13 texts is not a list of numbers")
	var mixed: Array = twelve.duplicate()
	mixed.append("a text")
	mixed.append(true)
	mixed.append(null)
	check(Clean.is_clean({"x": mixed}), "limits: 12 numbers among other things pass; a bool and null are not numbers")
	# an image as pixel triples, an image as points: as many numbers as it has
	var triples: Array = []
	for i in 5:
		triples.append([i, 255, 0])
	check(not Clean.is_clean({"detail": triples}), "limits: [[0,255,0], ...] of 5 pixels (15 numbers) is refused: lists are counted through their lists")
	var points: Array = []
	for i in 7:
		points.append({"x": i, "y": i})
	check(not Clean.is_clean({"detail": points}) and Clean.is_clean({"detail": points.slice(0, 6)}), "limits: 7 points of two numbers (14) are refused, 6 (12) pass")
	var plain: Dictionary = {}
	for i in 40:
		plain["k%d" % i] = i
	check(Clean.is_clean(plain), "limits: a dictionary of many named numbers is not a list")
	var t256: String = "a".repeat(256)
	var t257: String = "a".repeat(257)
	check(Clean.is_clean({"data": t256}) and not Clean.is_clean({"data": t257}), "limits: a text of 256 characters passes, 257 is refused (%s)" % Clean.refusal({"data": t257}))
	check(Clean.is_clean(t256) and not Clean.is_clean(t257) and not Clean.is_clean([t257]) and not Clean.is_clean({"a": {"b": [t257]}}), "limits: at the top, in a list and at depth")
	check(not Clean.is_clean({"data": "AAECAwQFBgc=".repeat(30)}), "limits: a base64 text under any name is refused when it is long")
	check(Clean.is_clean({t256: 1}) and not Clean.is_clean({t257: 1}), "limits: a key is a text too: 256 passes, 257 is refused")
	check(Clean.is_clean({"s": PackedStringArray([t256])}) and not Clean.is_clean({"s": PackedStringArray(["a", t257])}), "limits: a packed array of texts is looked into")
	check(not Clean.is_clean({"s": StringName(t257)}), "limits: a StringName is a text")
	var packed_small: PackedFloat32Array = PackedFloat32Array([1.0, 2.0])
	check(not Clean.is_clean({"p": packed_small}), "limits: a packed array of numbers is refused at any length (two numbers)")
	# the same through an allowance: a piece and a clip
	var allow_song: Dictionary = Clean.allowance("song", [A])
	var allow_shot: Dictionary = Clean.allowance("shot", [A])
	var piece_ok: Dictionary = {"m": "song_piece", "data": "A".repeat(1024), "part": thirteen}
	check(not Clean.is_clean(piece_ok) and not Clean.is_clean(piece_ok, A), "limits: a piece with a long text and a long list is refused without an allowance")
	check(Clean.is_clean(piece_ok, A, allow_song) and not Clean.is_clean(piece_ok, B, allow_song) and not Clean.is_clean(piece_ok, "", allow_song), "limits: the song's allowance lets a long text and a long list through to a phone it names, and to no other, and never to a journal entry")
	check(Clean.is_clean(piece_ok, A, allow_shot) and not Clean.is_clean(piece_ok, B, allow_shot), "limits: the shot's allowance does the same for the phones in the shot")


## The signed envelope: "pk" (the public key, base64 of 294 bytes: 392
## characters) and "sg" (the signature, base64 of 256 bytes: 344 characters) are
## longer than 256 characters and pass only as exactly that, under exactly those
## names; the same text under any other name, or the names with anything else,
## is refused as before.
func _test_envelope() -> void:
	var key: CryptoKey = Keys.key(0)
	var pk: String = Tangle.public_of(key)
	var sig: PackedByteArray = Crypto.new().sign(HashingContext.HASH_SHA256, Tangle.sha256_hex("x").hex_decode(), key)
	var sg: String = Marshalls.raw_to_base64(sig)
	check(pk.length() == Clean.PK_CHARS and Marshalls.base64_to_raw(pk).size() == Clean.PK_BYTES and sg.length() == Clean.SG_CHARS and sig.size() == Tangle.SIG_BYTES, "envelope: a real key is %d characters (%d bytes) and a real signature %d (%d bytes)" % [pk.length(), Clean.PK_BYTES, sg.length(), Tangle.SIG_BYTES])
	check(Clean.FIELD_PK == "pk" and Clean.FIELD_SG == "sg", "envelope: the field names are pk and sg")
	var entry: Dictionary = {"v": 1, "kind": "pay", "by": A, "pk": pk, "sg": sg}
	check(Clean.is_clean(entry) and Clean.is_clean({"m": "give", "entries": [entry, entry]}) and Clean.is_clean({"a": {"b": [{"x": entry}]}}), "envelope: a signed entry passes whole, alone, in a list and at depth")
	check(Clean.is_clean(entry, A, Clean.allowance("song", [A])) and Clean.is_clean(entry, "", {}), "envelope: with an allowance or without a destination too")
	# anything else of that length is refused
	check(not Clean.is_clean({"data": pk}) and not Clean.is_clean({"data": sg}) and not Clean.is_clean({"PK": pk}) and not Clean.is_clean({"pk_": pk}) and not Clean.is_clean({"sig": sg}) and not Clean.is_clean({"key": pk}),
		"envelope: the same texts under any other name are refused (data, PK, pk_, sig, key)")
	check(not Clean.is_clean({"pk": sg}) and not Clean.is_clean({"sg": pk}), "envelope: a key is not a signature and a signature is not a key: each only under its own name")
	check(not Clean.is_clean({"pk": pk + "A"}) and not Clean.is_clean({"pk": pk.substr(0, pk.length() - 4)}) and not Clean.is_clean({"sg": sg + "A"}) and not Clean.is_clean({"sg": sg.substr(0, sg.length() - 4)}),
		"envelope: a length that is not exactly 392 or 344 is refused")
	var bad_char: String = pk.substr(0, 10) + "-" + pk.substr(11)
	var bad_sg: String = sg.substr(0, 10) + "*" + sg.substr(11)
	check(not Clean.is_clean({"pk": bad_char}) and not Clean.is_clean({"sg": bad_sg}), "envelope: a character outside the base64 alphabet is refused")
	check(not Clean.is_clean({"pk": "A".repeat(Clean.PK_CHARS)}), "envelope: 392 characters of the alphabet that do not parse as a public key are refused under pk")
	var raw: PackedByteArray = PackedByteArray()
	raw.resize(Tangle.SIG_BYTES)
	for i in raw.size():
		raw[i] = (i * 37 + 11) % 256
	check(Clean.is_clean({"sg": Marshalls.raw_to_base64(raw)}), "envelope: any 256 bytes in canonical base64 pass under sg (the signature is checked by whoever verifies it)")
	var plus: String = sg.replace("=", "")
	check(plus.length() < sg.length() and not Clean.is_clean({"sg": plus}), "envelope: a signature without its padding is refused")
	check(Clean.is_clean({"pk": 5}) and Clean.is_clean({"sg": true}), "envelope: a number or a bool under pk or sg is a number or a bool (no envelope, no text)")
	var mixed: Dictionary = {"pk": pk, "sg": sg, "note": "a".repeat(257)}
	check(not Clean.is_clean(mixed), "envelope: the envelope does not excuse anything beside it")
	var smuggle: Dictionary = {"pk": pk, "sg": sg, "list": [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13]}
	check(not Clean.is_clean(smuggle), "envelope: nor a list of 13 numbers beside it")


## The one aggregate bound: without an allowance, a value whose text as the
## exchanges serialize it (JSON, UTF-8 bytes), the envelope fields "pk" and "sg"
## taken out, is longer than 1536 bytes is refused, however short each part is.
func _test_aggregate() -> void:
	check(Clean.MAX_BYTES == 1536, "aggregate: the bound is 1536 bytes")
	# a list of short texts, each well under 256 characters and no number among them
	var texts: Array = []
	while JSON.stringify(texts).to_utf8_buffer().size() < 1400:
		texts.append("w".repeat(40))
	var pad: int = Clean.MAX_BYTES - JSON.stringify(texts).to_utf8_buffer().size() - 3
	var at_bound: Array = texts.duplicate()
	at_bound.append("p".repeat(pad))
	check(JSON.stringify(at_bound).to_utf8_buffer().size() == Clean.MAX_BYTES and Clean.is_clean({"m": "x", "list": []}) and Clean.is_clean(at_bound), "aggregate: a value of exactly 1536 bytes passes (%d)" % JSON.stringify(at_bound).to_utf8_buffer().size())
	var over: Array = texts.duplicate()
	over.append("p".repeat(pad + 1))
	check(JSON.stringify(over).to_utf8_buffer().size() == Clean.MAX_BYTES + 1 and not Clean.is_clean(over) and Clean.refusal(over).contains("1536"), "aggregate: one byte more is refused, with the number in the sentence (%s)" % Clean.refusal(over))
	var many: Dictionary = {}
	for i in 160:
		many["k%03d" % i] = "v"
	check(not Clean.is_clean(many), "aggregate: so many short fields add up to a refusal too")
	check(not Clean.is_clean({"deep": [over]}) and not Clean.is_clean(over, "", {}), "aggregate: at depth and with an empty allowance as well")
	# an allowance lets the song's pieces and the shot's clips through, as before
	check(Clean.is_clean(over, A, Clean.allowance("song", [A])) and Clean.is_clean(over, A, Clean.allowance("shot", [A])) and not Clean.is_clean(over, B, Clean.allowance("song", [A])),
		"aggregate: with an allowance, to the phones it names, the bound does not apply; to another it does")
	# the envelope is taken out of the count
	var key: CryptoKey = Keys.key(0)
	var pk: String = Tangle.public_of(key)
	var sig: PackedByteArray = Crypto.new().sign(HashingContext.HASH_SHA256, Tangle.sha256_hex("x").hex_decode(), key)
	var sg: String = Marshalls.raw_to_base64(sig)
	var signed: Dictionary = {"m": "x", "body": texts, "pk": pk, "sg": sg}
	check(JSON.stringify(signed).to_utf8_buffer().size() > Clean.MAX_BYTES + 500 and Clean.is_clean({"body": texts, "pk": pk, "sg": sg}), "aggregate: a signed value is counted without its pk and sg (it is %d bytes whole and passes)" % JSON.stringify(signed).to_utf8_buffer().size())
	check(not Clean.is_clean({"body": over, "pk": pk, "sg": sg}), "aggregate: and the envelope does not excuse the rest")


func _test_allowance_shape() -> void:
	var song: Dictionary = Clean.allowance("song", [A, B, A, "", 5])
	check(song == {"kind": "song", "to": [A, B]}, "allowance: the kind and the ids it may go to, sorted, no repeat, no empty or non-text id (%s)" % str(song))
	check(Clean.allowance("shot", [C]) == {"kind": "shot", "to": [C]}, "allowance: a shot's")
	check(Clean.allowance("karaoke", [A]).is_empty() and Clean.allowance("", [A]).is_empty() and Clean.allowance("images", [A]).is_empty(), "allowance: no other kind is one")
	var msg: Dictionary = {"pcm": PackedByteArray([1])}
	var broken: Array = [null, 5, "song", [], {}, {"kind": "song"}, {"to": [A]}, {"kind": "song", "to": A}, {"kind": "song", "to": "a"}, {"kind": "all", "to": [A]},
		{"kind": 5, "to": [A]}, {"kind": "song", "to": []}, {"kind": "Song", "to": [A]}]
	var let_through: int = 0
	for allow: Variant in broken:
		if Clean.is_clean(msg, A, allow):
			let_through += 1
	check(let_through == 0, "a malformed allowance is no allowance (%d of %d let the part through)" % [let_through, broken.size()])
	check(Clean.is_clean(msg, A, Clean.allowance("song", [A])), "control: a well-formed song allowance lets the same part through to the phone it names")


## The song's pieces to the joined phones: audio parts go to them and only them.
func _test_song() -> void:
	var piece: Dictionary = {"m": "song_piece", "tx": "t", "part": 3, "bytes": PackedByteArray([1, 2, 3, 4]), "audio": {"pcm": PackedFloat32Array([0.5])}, "clip": "x"}
	var allow: Dictionary = Clean.allowance("song", [A, B])
	check(not Clean.is_clean(piece), "song: without the allowance a piece is refused")
	check(not Clean.is_clean(piece, A), "song: a destination alone is no allowance")
	check(Clean.is_clean(piece, A, allow) and Clean.is_clean(piece, B, allow), "song: with the allowance, to the joined phones it names, a piece is clean")
	check(not Clean.is_clean(piece, C, allow), "song: to a phone the allowance does not name, it is refused (%s)" % Clean.refusal(piece, C, allow))
	check(not Clean.is_clean(piece, "", allow), "song: a journal entry (no destination) is never let through")
	check(not Clean.is_clean(piece, "x" + A, allow), "song: nor a destination that only looks like one named")
	var with_image: Dictionary = piece.duplicate(true)
	with_image["frame"] = 1
	check(not Clean.is_clean(with_image, A, allow) and Clean.refusal(with_image, A, allow).contains("frame"), "song: an image-shaped part is still refused to the joined phones (%s)" % Clean.refusal(with_image, A, allow))
	var with_picture: Dictionary = {"audio": PackedByteArray([1]), "shot": PackedVector2Array([Vector2.ONE])}
	check(not Clean.is_clean(with_picture, A, allow), "song: an image-shaped value (a vector array) is refused too")
	check(not Clean.is_clean({"audio": RefCounted.new()}, A, allow), "song: an object is refused even to a joined phone")
	check(not Clean.is_clean({"deep": [{"x": {"thumb": 1}}]}, A, allow), "song: an image part at depth is refused")
	check(Clean.is_clean({"deep": [{"x": {"wav": PackedFloat64Array([0.1])}}]}, A, allow), "song: an audio part at depth is let through to a joined phone")
	check(not Clean.is_clean({"deep": [{"x": {"wav": PackedFloat64Array([0.1])}}]}, C, allow), "song: and refused at depth to the phone it does not name")


## The shot to the phones in that shot: picture parts go to them and only them.
func _test_shot() -> void:
	var clip: Dictionary = {"m": "shot_clip", "frame": 12, "thumb": "x", "clip": PackedByteArray([9, 9]), "pixels": PackedColorArray([Color.RED]), "bytes": PackedByteArray([1])}
	var allow: Dictionary = Clean.allowance("shot", [A, C])
	check(not Clean.is_clean(clip) and not Clean.is_clean(clip, A), "shot: without the allowance a clip is refused")
	check(Clean.is_clean(clip, A, allow) and Clean.is_clean(clip, C, allow), "shot: with the allowance, to the phones in that shot, a clip is clean")
	check(not Clean.is_clean(clip, B, allow), "shot: to a phone not in that shot it is refused (%s)" % Clean.refusal(clip, B, allow))
	check(not Clean.is_clean(clip, "", allow), "shot: a journal entry is never let through")
	var with_sound: Dictionary = clip.duplicate(true)
	with_sound["pcm"] = 1
	check(not Clean.is_clean(with_sound, A, allow) and Clean.refusal(with_sound, A, allow).contains("pcm"), "shot: an audio-shaped part is still refused to the phones in the shot (%s)" % Clean.refusal(with_sound, A, allow))
	check(not Clean.is_clean({"frame": PackedFloat32Array([1.0])}, A, allow), "shot: a sound-shaped value (a float array) is refused")
	check(not Clean.is_clean({"frame": RefCounted.new()}, A, allow), "shot: an object is refused even to a phone in the shot")
	check(Clean.is_clean({"a": [{"b": {"jpeg": PackedByteArray([1])}}]}, A, allow), "shot: a picture part at depth is let through to a phone in the shot")
	check(not Clean.is_clean({"a": [{"b": {"jpeg": PackedByteArray([1])}}]}, B, allow), "shot: and refused at depth to the phone not in it")


## The two exceptions are two: neither passes for the other.
func _test_neither_leaks() -> void:
	var song_allow: Dictionary = Clean.allowance("song", [A])
	var shot_allow: Dictionary = Clean.allowance("shot", [A])
	check(Clean.is_clean({"audio": 1}, A, song_allow) and not Clean.is_clean({"audio": 1}, A, shot_allow), "an audio part: the song's exception, not the shot's")
	check(Clean.is_clean({"frame": 1}, A, shot_allow) and not Clean.is_clean({"frame": 1}, A, song_allow), "an image part: the shot's exception, not the song's")
	check(Clean.is_clean({"bytes": PackedByteArray([1])}, A, song_allow) and Clean.is_clean({"bytes": PackedByteArray([1])}, A, shot_allow), "bytes, which a song and a clip both are: either exception lets them through")
	check(not Clean.is_clean({"bytes": PackedByteArray([1])}, A) and not Clean.is_clean({"bytes": PackedByteArray([1])}, A, {}), "and neither means no")
	# a message that LOOKS like a song piece or a shot is not one: nothing is guessed from the value
	check(not Clean.is_clean({"m": "song_piece", "data": PackedByteArray([1])}, A), "a message called a song piece, with no allowance, is refused: the value is never taken for the exception")
	check(not Clean.is_clean({"m": "shot", "clip": PackedByteArray([1]), "frame": 1}, A), "a message called a shot, with no allowance, is refused")


func _test_split() -> void:
	var piece: Dictionary = {"m": "song_piece", "bytes": PackedByteArray([1])}
	var r: Dictionary = Clean.split(piece, [A, B, C], Clean.allowance("song", [A, B]))
	check(r["clean"] == [A, B] and (r["refused"] as Dictionary).keys() == [C] and String(r["refused"][C]).contains("bytes"),
		"split: the phones the allowance names get it, the other is refused with the sentence (%s)" % str(r))
	var all_no: Dictionary = Clean.split(piece, [A, B])
	check((all_no["clean"] as Array).is_empty() and (all_no["refused"] as Dictionary).size() == 2, "split: with no allowance nobody gets it")
	var plain: Dictionary = Clean.split({"m": "hello"}, [A, B])
	check(plain["clean"] == [A, B] and (plain["refused"] as Dictionary).is_empty(), "split: a clean message goes to all")
	check((Clean.split(piece, []) as Dictionary)["clean"] == [], "split: to nobody is nobody")


func _test_source() -> void:
	var text: String = FileAccess.get_file_as_string(SRC)
	check(text != "" and not text.contains("res://scripts/logic/q6") and not text.contains("res://scripts/integration") and not text.contains("res://ui"),
		"source: the file loads nothing from the q6 folder, the shell or the ui")
	var clean: bool = true
	for call: String in ["Time.", "OS.", "Clock", "randi", "randf", "FileAccess", "DirAccess", "await", "Timer", "Engine."]:
		if text.contains(call):
			clean = false
	check(clean, "source: no system time, no clock, no file, no timer, no randomness")
