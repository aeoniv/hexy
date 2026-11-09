extends RefCounted
## THE ROOM FILE, READ — `docs/room-file.md` v1, and nothing else.
##
## WHAT THIS IS. A room a person walked, as points and colours, in metres. This
## file opens bytes and either hands back a room or says, in words, why it will
## not. It has never heard of a trainer, a service or a company: hexy depends on
## FORMATS, never on providers, and the whole reason that law is keepable is
## that this reader cannot tell one producer from another.
##
## EVERY REFUSAL IS A SENTENCE. Not a bool, not an error code, not an empty
## array standing in for a failure — an empty room and a refused file are
## different claims, exactly as `LensSense.pose()` answers null rather than an
## identity transform. The sentence is what the Time Window's entry puts on the
## glass, so it is written for a person holding a phone and not for a log.
##
## EVERY CHECK IS ON THE HEADER, BEFORE A SINGLE VERTEX IS READ. A reader that
## discovers it is out of memory after allocating is not a reader with a cap; it
## is a reader with a crash. The count is checked against [MAX_POINTS] off the
## `element vertex` line, and a body that turns out shorter than its own promise
## is refused rather than truncated — half a room is a room with a wall missing
## and no way to tell which one.
##
## AND METRES ARE NOT A FIELD. There is no unit in this format and no scale
## comment, because a scale a file can declare is a scale a file can declare
## wrongly. That single decision is what lets `room_anchor.gd` write `scale = 1`
## in a comment and mean it.

## The one line that makes a PLY a room file. Every PLY on earth would otherwise
## be a candidate, and the first one that was not would be read as a room with
## its colours in its normals.
const V1 := "comment hexy-room v1"

## `docs/room-file.md`. Refused on the header's declared count.
const MAX_POINTS := 2000000

## Three float32 and three uchar. A reader that must guess at a stride is a
## reader that will one day guess wrong and hand a room back rotated.
const STRIDE := 15

## The vertex properties, in order, and there are no others.
const PROPS := ["x", "y", "z", "red", "green", "blue"]


## THE WHOLE FORMAT, OUT OF A BUFFER. Static and pure so the suite can build
## golden bytes in-test and assert every refusal without a file on disk.
##
## Returns a dictionary, always:
##   ok      — whether there is a room in it
##   why     — the sentence, when there is not; "" when there is
##   points  — PackedVector3Array, metres
##   colors  — PackedColorArray, the same length
##   origin  — the free tag the producer wrote
##   source  — the take id, or "unknown"
##   count   — the header's declared count, which equals points.size() on ok
static func parse(raw: PackedByteArray) -> Dictionary:
	var out := {
		"ok": false, "why": "", "points": PackedVector3Array(),
		"colors": PackedColorArray(), "origin": "", "source": "", "count": 0,
	}
	if raw.size() < 4 or raw.slice(0, 3).get_string_from_ascii() != "ply":
		out.why = "that file does not begin with \"ply\""
		return out

	# THE HEADER IS ASCII AND THE BODY IS NOT, so the split is on the one token
	# the format guarantees: `end_header\n`. Searching the whole buffer for it
	# would find a byte pattern inside a float; searching only the first 4 KB
	# would refuse a file with many comments. So it walks lines.
	var end := _end_of_header(raw)
	if end < 0:
		out.why = "the header never ended - no \"end_header\" line"
		return out
	var head := raw.slice(0, end).get_string_from_ascii()
	var lines := head.split("\n", false)

	var fmt := ""
	var count := -1
	var props: Array[String] = []
	var in_vertex := false
	var has_v1 := false
	var origin := ""
	var source := ""
	for line_raw: String in lines:
		var line := line_raw.strip_edges()
		if line == V1:
			has_v1 = true
			continue
		if line.begins_with("comment origin "):
			origin = line.substr(15).strip_edges()
			continue
		if line.begins_with("comment source "):
			source = line.substr(15).strip_edges()
			continue
		var bits := line.split(" ", false)
		if bits.size() == 0:
			continue
		if bits[0] == "format" and bits.size() > 1:
			fmt = bits[1]
		elif bits[0] == "element":
			in_vertex = bits.size() > 1 and bits[1] == "vertex"
			if in_vertex and bits.size() > 2:
				count = int(bits[2])
		elif bits[0] == "property" and in_vertex and bits.size() > 2:
			props.append(bits[2])

	# THE VERSION HANDSHAKE FIRST, because every other complaint below would be
	# a complaint about a file that was never claiming to be a room.
	if not has_v1:
		out.why = "this is a PLY, but not a room file - no \"hexy-room v1\" " \
			+ "line in its header"
		return out
	if fmt != "binary_little_endian":
		out.why = "a room file is binary little-endian; this one says \"%s\"" \
			% (fmt if fmt != "" else "nothing")
		return out
	if origin == "":
		out.why = "this room file does not say where its origin came from"
		return out
	if source == "":
		out.why = "this room file does not say which take it came from"
		return out
	if count < 0:
		out.why = "this room file has no vertex element"
		return out

	# THE PROPERTIES, EXACTLY AND IN ORDER. Missing ones are named, because
	# "malformed" is not something a person can act on and "no red" is.
	var missing: Array[String] = []
	for want: String in PROPS:
		if not props.has(want):
			missing.append(want)
	if not missing.is_empty():
		out.why = "a room file needs x, y, z and red, green, blue - this one " \
			+ "is missing: %s" % ", ".join(missing)
		return out
	if props.size() != PROPS.size() or Array(props) != Array(PROPS):
		out.why = "a room file's vertices are x, y, z, red, green, blue and " \
			+ "nothing else"
		return out

	if count == 0:
		out.why = "this room file is empty"
		return out
	if count > MAX_POINTS:
		out.why = "this room file has %d points; the cap is %d" % [
			count, MAX_POINTS]
		return out

	var body := raw.size() - end
	if body < count * STRIDE:
		out.why = "this room file promised %d points and carries only %d" % [
			count, int(body / STRIDE)]
		return out

	out.count = count
	out.origin = origin
	out.source = source
	var pts := PackedVector3Array()
	var cols := PackedColorArray()
	pts.resize(count)
	cols.resize(count)
	for i in count:
		var at := end + i * STRIDE
		pts[i] = Vector3(
			raw.decode_float(at), raw.decode_float(at + 4),
			raw.decode_float(at + 8))
		cols[i] = Color8(raw[at + 12], raw[at + 13], raw[at + 14])
	out.points = pts
	out.colors = cols
	out.ok = true
	return out


## The byte just past `end_header\n`, or -1. Walks lines rather than searching
## the whole buffer: `end_header` as a byte pattern can and does occur inside
## float data, and a reader that found one there would cut a room in half.
static func _end_of_header(raw: PackedByteArray) -> int:
	var at := 0
	var n := raw.size()
	while at < n:
		var nl := -1
		var scan := at
		# A header line is short. This bound is what stops the walk turning into
		# a scan of a hundred megabytes of body when the terminator is absent.
		var limit: int = min(n, at + 512)
		while scan < limit:
			if raw[scan] == 10:
				nl = scan
				break
			scan += 1
		if nl < 0:
			return -1
		var line := raw.slice(at, nl).get_string_from_ascii().strip_edges()
		if line == "end_header":
			return nl + 1
		at = nl + 1
	return -1


## THE SAME THING, OFF DISK. A path that will not open is refused in words like
## everything else — a missing room file is the ordinary case on a phone nobody
## has put one on yet, and the Time Window's entry says exactly that.
static func read(path: String) -> Dictionary:
	if path == "":
		return _no("no room file has been named")
	if not FileAccess.file_exists(path):
		return _no("there is no room file at %s" % path)
	var fh := FileAccess.open(path, FileAccess.READ)
	if fh == null:
		return _no("that room file will not open (%d)" % FileAccess.get_open_error())
	var raw := fh.get_buffer(fh.get_length())
	fh.close()
	return parse(raw)


static func _no(why: String) -> Dictionary:
	return {
		"ok": false, "why": why, "points": PackedVector3Array(),
		"colors": PackedColorArray(), "origin": "", "source": "", "count": 0,
	}


## ONE ROOM FILE, WRITTEN — the producer half, and it exists for exactly two
## callers: the suite, which needs golden bytes it did not hand-assemble, and a
## phone that one day writes its own room out of an ARCore point cloud. It is
## the same header `tools/room_decimate.py` writes, and the two are pinned
## against each other by the spec rather than by each other.
static func compose(points: PackedVector3Array, colors: PackedColorArray,
		origin: String, source: String) -> PackedByteArray:
	var n := points.size()
	var head := "ply\nformat binary_little_endian 1.0\n%s\n" % V1
	head += "comment origin %s\n" % (origin if origin != "" else "unknown")
	head += "comment source %s\n" % (source if source != "" else "unknown")
	head += "element vertex %d\n" % n
	head += "property float x\nproperty float y\nproperty float z\n"
	head += "property uchar red\nproperty uchar green\nproperty uchar blue\n"
	head += "end_header\n"
	var raw := head.to_ascii_buffer()
	var body := PackedByteArray()
	body.resize(n * STRIDE)
	for i in n:
		var at := i * STRIDE
		var p := points[i]
		body.encode_float(at, p.x)
		body.encode_float(at + 4, p.y)
		body.encode_float(at + 8, p.z)
		var c: Color = colors[i] if i < colors.size() else Color.WHITE
		body[at + 12] = clampi(int(round(c.r * 255.0)), 0, 255)
		body[at + 13] = clampi(int(round(c.g * 255.0)), 0, 255)
		body[at + 14] = clampi(int(round(c.b * 255.0)), 0, 255)
	raw.append_array(body)
	return raw


## One line for the instrument panel and for the Time Window's own entry.
static func line(got: Dictionary) -> String:
	if not bool(got.get("ok", false)):
		var why := String(got.get("why", ""))
		return "room    -  %s" % (why if why != "" else "nothing read")
	return "room    %d points  ·  origin %s  ·  source %s" % [
		int(got.get("count", 0)), String(got.get("origin", "?")),
		String(got.get("source", "?"))]
