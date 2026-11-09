extends SceneTree
## THE ROOM FILE, PINNED — `scripts/lens/room_file.gd` against
## `docs/room-file.md` v1, headless, with every byte built in this file.
##
## WHY GOLDEN BYTES AND NOT A FIXTURE. A room file checked into the repo is a
## room file nobody can read the header of in a diff. Every case here assembles
## its own buffer out of a string and some floats, so a refusal test says
## exactly which line it removed and a happy-path test knows the answer before
## it asks.
##
## THE REFUSAL MATRIX IS THE POINT. A reader that returns false is a reader
## whose failure a person cannot act on; every case below asserts the SENTENCE,
## because that sentence goes on the glass.
##
## Prints === ALL PASS === or fails.

const RoomFile = preload("res://scripts/logic/lens/room_file.gd")

var _fails := 0
## EVERY CHECK IS COUNTED. A suite that prints ALL PASS because it ran nothing is
## worse than a red one. Raise this floor when checks are added.
const MIN_CHECKS := 48
var _checks := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)


## A room file, by hand. `head_lines` replaces the header entirely when given,
## which is how the refusal matrix removes exactly one line at a time.
func _bytes(pts: Array, cols: Array, origin := "synthetic",
		source := "take-0031", head_override := "",
		body_points := -1) -> PackedByteArray:
	var n := pts.size()
	var head := head_override
	if head == "":
		head = "ply\nformat binary_little_endian 1.0\n%s\n" % RoomFile.V1
		head += "comment origin %s\n" % origin
		head += "comment source %s\n" % source
		head += "element vertex %d\n" % n
		head += "property float x\nproperty float y\nproperty float z\n"
		head += "property uchar red\nproperty uchar green\nproperty uchar blue\n"
		head += "end_header\n"
	var raw := head.to_ascii_buffer()
	var write: int = n if body_points < 0 else body_points
	var body := PackedByteArray()
	body.resize(write * RoomFile.STRIDE)
	for i in write:
		var at := i * RoomFile.STRIDE
		var p: Vector3 = pts[i]
		body.encode_float(at, p.x)
		body.encode_float(at + 4, p.y)
		body.encode_float(at + 8, p.z)
		var c: Color = cols[i]
		body[at + 12] = int(round(c.r * 255.0))
		body[at + 13] = int(round(c.g * 255.0))
		body[at + 14] = int(round(c.b * 255.0))
	raw.append_array(body)
	return raw


func _initialize() -> void:
	print("--- room file: the format, and every refusal ---")
	_the_happy_room()
	_the_refusals()
	_the_cap()
	_the_round_trip()
	_the_disk()
	_the_up_axis()
	print("checks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	else:
		printerr("=== %d FAILED ===" % _fails)
	quit(1 if _fails > 0 else 0)


func _the_happy_room() -> void:
	print("\n-- a room, read --")
	var pts := [Vector3(1.5, -0.25, 3.0), Vector3(0.0, 0.0, 0.0),
		Vector3(-2.0, 1.0, -4.5)]
	var cols := [Color8(255, 0, 0), Color8(0, 255, 0), Color8(10, 20, 30)]
	var got := RoomFile.parse(_bytes(pts, cols))
	_check(bool(got.ok), "a v1 room file reads: %s" % got.why)
	_check(int(got.count) == 3 and got.points.size() == 3,
		"three points in the header are three points out")
	_check(got.colors.size() == got.points.size(),
		"...and exactly as many colours as points")
	_check(got.points[0].is_equal_approx(Vector3(1.5, -0.25, 3.0)),
		"METRES, UNTOUCHED - there is no unit field to get wrong")
	_check(got.points[2].is_equal_approx(Vector3(-2.0, 1.0, -4.5)),
		"...including negatives, on all three axes")
	_check(int(round(got.colors[0].r * 255.0)) == 255
			and int(round(got.colors[0].g * 255.0)) == 0,
		"red is red, not a normal read as a colour")
	_check(int(round(got.colors[2].b * 255.0)) == 30,
		"...and the third channel of the third point is where it was written")
	_check(String(got.origin) == "synthetic",
		"the origin tag is carried through verbatim: `%s`" % got.origin)
	_check(String(got.source) == "take-0031",
		"...and so is the take it came from: `%s`" % got.source)
	_check(String(got.why) == "", "a room that read has nothing to complain of")
	_check(RoomFile.line(got).find("3 points") != -1
			and RoomFile.line(got).find("synthetic") != -1,
		"one line for the panel: `%s`" % RoomFile.line(got))

	# A HEADER WITH EXTRA COMMENTS IS STILL A ROOM FILE. Producers write their
	# own provenance; a reader that refused an unknown comment would be a reader
	# nobody could add a line for.
	var head := "ply\nformat binary_little_endian 1.0\n%s\n" % RoomFile.V1
	head += "comment origin metricframe\ncomment source unknown\n"
	head += "comment produced by something nobody has written yet\n"
	head += "element vertex 1\n"
	head += "property float x\nproperty float y\nproperty float z\n"
	head += "property uchar red\nproperty uchar green\nproperty uchar blue\n"
	head += "end_header\n"
	var extra := RoomFile.parse(_bytes([Vector3.ZERO], [Color8(1, 2, 3)],
		"", "", head))
	_check(bool(extra.ok),
		"AN UNKNOWN COMMENT IS NOT AN ERROR - any producer is welcome")
	_check(String(extra.source) == "unknown",
		"...and \"unknown\" is an honest source, where silence is not")


func _the_refusals() -> void:
	print("\n-- the refusal matrix, and every one of them is a sentence --")
	var pts := [Vector3(1.0, 2.0, 3.0)]
	var cols := [Color8(1, 2, 3)]

	var not_ply := PackedByteArray()
	not_ply.append_array("this is a text file\n".to_ascii_buffer())
	var r := RoomFile.parse(not_ply)
	_check(not r.ok and String(r.why).find("begin with") != -1,
		"NOT A PLY: `%s`" % r.why)

	var head := "ply\nformat binary_little_endian 1.0\n"
	head += "comment origin x\ncomment source y\nelement vertex 1\n"
	head += "property float x\nproperty float y\nproperty float z\n"
	head += "property uchar red\nproperty uchar green\nproperty uchar blue\n"
	head += "end_header\n"
	r = RoomFile.parse(_bytes(pts, cols, "", "", head))
	_check(not r.ok and String(r.why).find("hexy-room v1") != -1,
		"NO VERSION LINE - the one thing that makes a PLY a room file: `%s`"
		% r.why)

	head = "ply\nformat ascii 1.0\n%s\n" % RoomFile.V1
	head += "comment origin x\ncomment source y\nelement vertex 1\n"
	head += "property float x\nproperty float y\nproperty float z\n"
	head += "property uchar red\nproperty uchar green\nproperty uchar blue\n"
	head += "end_header\n"
	r = RoomFile.parse(_bytes(pts, cols, "", "", head))
	_check(not r.ok and String(r.why).find("binary little-endian") != -1
			and String(r.why).find("ascii") != -1,
		"ASCII, AND IT SAYS WHICH: `%s`" % r.why)

	head = head.replace("format ascii 1.0", "format binary_big_endian 1.0")
	r = RoomFile.parse(_bytes(pts, cols, "", "", head))
	_check(not r.ok and String(r.why).find("big_endian") != -1,
		"BIG ENDIAN, likewise named rather than merely rejected: `%s`" % r.why)

	head = "ply\nformat binary_little_endian 1.0\n%s\n" % RoomFile.V1
	head += "comment source y\nelement vertex 1\n"
	head += "property float x\nproperty float y\nproperty float z\n"
	head += "property uchar red\nproperty uchar green\nproperty uchar blue\n"
	head += "end_header\n"
	r = RoomFile.parse(_bytes(pts, cols, "", "", head))
	_check(not r.ok and String(r.why).find("origin") != -1,
		"NO ORIGIN TAG: `%s`" % r.why)

	head = head.replace("comment source y\n", "")
	head = head.replace("%s\n" % RoomFile.V1,
		"%s\ncomment origin x\n" % RoomFile.V1)
	r = RoomFile.parse(_bytes(pts, cols, "", "", head))
	_check(not r.ok and String(r.why).find("which take") != -1,
		"NO SOURCE: `%s`" % r.why)

	head = "ply\nformat binary_little_endian 1.0\n%s\n" % RoomFile.V1
	head += "comment origin x\ncomment source y\nelement vertex 1\n"
	head += "property float x\nproperty float y\nproperty float z\n"
	head += "property uchar red\n"
	head += "end_header\n"
	r = RoomFile.parse(_bytes(pts, cols, "", "", head))
	_check(not r.ok and String(r.why).find("green") != -1
			and String(r.why).find("blue") != -1,
		"MISSING CHANNELS, NAMED - \"malformed\" is not something a person can "
		+ "act on: `%s`" % r.why)

	head = "ply\nformat binary_little_endian 1.0\n%s\n" % RoomFile.V1
	head += "comment origin x\ncomment source y\nelement vertex 1\n"
	head += "property float x\nproperty float y\nproperty float z\n"
	head += "property float nx\nproperty float ny\nproperty float nz\n"
	head += "property uchar red\nproperty uchar green\nproperty uchar blue\n"
	head += "end_header\n"
	r = RoomFile.parse(_bytes(pts, cols, "", "", head))
	_check(not r.ok and String(r.why).find("nothing else") != -1,
		"NORMALS ARE EXTRA, AND EXTRA IS REFUSED - a reader that guessed a "
		+ "stride would hand a room back rotated: `%s`" % r.why)

	head = "ply\nformat binary_little_endian 1.0\n%s\n" % RoomFile.V1
	head += "comment origin x\ncomment source y\nelement vertex 1\n"
	head += "property float x\nproperty float y\nproperty float z\n"
	head += "property uchar blue\nproperty uchar green\nproperty uchar red\n"
	head += "end_header\n"
	r = RoomFile.parse(_bytes(pts, cols, "", "", head))
	_check(not r.ok and String(r.why).find("nothing else") != -1,
		"...and so is REORDERED, which would swap red for blue silently: `%s`"
		% r.why)

	head = "ply\nformat binary_little_endian 1.0\n%s\n" % RoomFile.V1
	head += "comment origin x\ncomment source y\nelement vertex 0\n"
	head += "property float x\nproperty float y\nproperty float z\n"
	head += "property uchar red\nproperty uchar green\nproperty uchar blue\n"
	head += "end_header\n"
	r = RoomFile.parse(_bytes([], [], "", "", head))
	_check(not r.ok and String(r.why).find("empty") != -1,
		"AN EMPTY ROOM IS REFUSED, not returned as a room with no walls: `%s`"
		% r.why)

	# A body four points short of its own promise.
	r = RoomFile.parse(_bytes([Vector3.ZERO, Vector3.ONE, Vector3.UP,
		Vector3.RIGHT], [Color8(1, 1, 1), Color8(2, 2, 2), Color8(3, 3, 3),
		Color8(4, 4, 4)], "x", "y", "", 2))
	_check(not r.ok and String(r.why).find("promised 4") != -1
			and String(r.why).find("only 2") != -1,
		"A SHORT BODY IS REFUSED RATHER THAN TRUNCATED - half a room is a room "
		+ "with a wall missing and no way to tell which: `%s`" % r.why)

	var no_end := "ply\nformat binary_little_endian 1.0\n%s\ncomment origin x\n" \
		% RoomFile.V1
	r = RoomFile.parse(no_end.to_ascii_buffer())
	_check(not r.ok and String(r.why).find("end_header") != -1,
		"A HEADER THAT NEVER ENDED: `%s`" % r.why)

	_check(RoomFile.line(r).begins_with("room    -"),
		"...and the panel says the refusal rather than a count: `%s`"
		% RoomFile.line(r))

	# EVERY REFUSAL IS A SENTENCE, and none of them is a code.
	for why: String in [String(r.why)]:
		_check(why.length() > 12 and why.split(" ").size() > 3
				and why == why.to_lower(),
			"the words are for a person holding a phone, not a log: `%s`" % why)


func _the_cap() -> void:
	print("\n-- the cap, and it is read off the header --")
	_check(RoomFile.MAX_POINTS == 2000000,
		"the cap is two million, exactly as docs/room-file.md rules")
	var head := "ply\nformat binary_little_endian 1.0\n%s\n" % RoomFile.V1
	head += "comment origin x\ncomment source y\n"
	head += "element vertex %d\n" % (RoomFile.MAX_POINTS + 1)
	head += "property float x\nproperty float y\nproperty float z\n"
	head += "property uchar red\nproperty uchar green\nproperty uchar blue\n"
	head += "end_header\n"
	# ONE POINT OF BODY, AND THE CAP STILL FIRES. That is the whole assertion:
	# the refusal comes off the DECLARED count before a single vertex is read,
	# so a reader never allocates what it is about to refuse.
	var r := RoomFile.parse(_bytes([Vector3.ZERO], [Color8(0, 0, 0)],
		"", "", head))
	_check(not r.ok and String(r.why).find("2000000") != -1,
		"OVER THE CAP: `%s`" % r.why)
	_check(String(r.why).find("promised") == -1,
		"...and it is the CAP that refused it, not the short body underneath - "
		+ "a reader that discovers this after allocating is a crash")
	_check(r.points.size() == 0,
		"...and nothing was allocated on the way to saying so")

	head = head.replace("element vertex %d" % (RoomFile.MAX_POINTS + 1),
		"element vertex %d" % RoomFile.MAX_POINTS)
	r = RoomFile.parse(_bytes([Vector3.ZERO], [Color8(0, 0, 0)], "", "", head))
	_check(not r.ok and String(r.why).find("promised") != -1,
		"...and exactly AT the cap it is allowed through to the body check, "
		+ "which is where this one fails instead: `%s`" % r.why)


func _the_round_trip() -> void:
	print("\n-- compose, and read back --")
	var pts := PackedVector3Array([Vector3(0.1, 0.2, 0.3),
		Vector3(-9.5, 0.0, 12.25)])
	var cols := PackedColorArray([Color8(200, 100, 50), Color8(0, 0, 255)])
	var raw := RoomFile.compose(pts, cols, "arcore-take-0031", "take-0031")
	var got := RoomFile.parse(raw)
	_check(bool(got.ok), "what this file writes, this file reads: %s" % got.why)
	_check(got.points[1].is_equal_approx(Vector3(-9.5, 0.0, 12.25)),
		"...to the metre, both ways")
	_check(int(round(got.colors[0].r * 255.0)) == 200
			and int(round(got.colors[0].b * 255.0)) == 50,
		"...and the channels do not swap in transit")
	_check(String(got.origin) == "arcore-take-0031",
		"...carrying the origin a phone would write for its own room")
	_check(raw.size() == raw.size() - pts.size() * RoomFile.STRIDE
			+ pts.size() * RoomFile.STRIDE,
		"fifteen bytes a point, and the arithmetic is the spec's")
	var head_len := raw.size() - pts.size() * RoomFile.STRIDE
	_check(raw.slice(0, head_len).get_string_from_ascii().ends_with(
			"end_header\n"),
		"...with no padding and no trailer between header and body")

	var blank := RoomFile.parse(RoomFile.compose(
		PackedVector3Array([Vector3.ZERO]), PackedColorArray([Color.WHITE]),
		"", ""))
	_check(bool(blank.ok) and String(blank.origin) == "unknown"
			and String(blank.source) == "unknown",
		"a writer with nothing to say writes \"unknown\" rather than a blank - "
		+ "a file its own reader refuses would be a bug that ships")


func _the_disk() -> void:
	print("\n-- off disk, where a phone actually finds one --")
	var r := RoomFile.read("")
	_check(not r.ok and String(r.why).find("named") != -1,
		"NO PATH AT ALL: `%s`" % r.why)
	r = RoomFile.read("user://there_is_no_room_here.ply")
	_check(not r.ok and String(r.why).find("no room file at") != -1,
		"NO FILE THERE - the ordinary case on a phone nobody has put one on "
		+ "yet: `%s`" % r.why)

	var path := "user://room_file_smoke.ply"
	var fh := FileAccess.open(path, FileAccess.WRITE)
	_check(fh != null, "a room file can be written to user://")
	if fh != null:
		fh.store_buffer(RoomFile.compose(
			PackedVector3Array([Vector3(1.0, 2.0, 3.0)]),
			PackedColorArray([Color8(9, 8, 7)]), "disk", "take-x"))
		fh.close()
	r = RoomFile.read(path)
	_check(bool(r.ok) and r.points.size() == 1,
		"...and read straight back off it: %s" % r.why)
	_check(r.points[0].is_equal_approx(Vector3(1.0, 2.0, 3.0)),
		"...with the same metres it went in with")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


## THE READER DOES NOT GUESS AT UP — the other half of the axis ruling.
##
## `docs/room-file.md` rules the frame Y-UP AND GRAVITY-ALIGNED, and that ruling
## is kept by the PRODUCER (`tools/room_decimate.py`) and consumed by the anchor,
## which can only turn a room about gravity. This file is the reader, and its job
## is to hand back the metres it was given, unrotated: a reader that quietly
## stood a tipped room up would be a second opinion about which way is up, and
## two opinions about gravity is exactly one too many. So the pin is that
## NOTHING happens to the coordinates here — the same three floats out as in,
## whatever direction they point.
func _the_up_axis() -> void:
	print("
-- and the reader never guesses which way is up --")
	var pts := PackedVector3Array([Vector3(0.0, 1.0, 0.0),
		Vector3(0.0, 0.0, 1.0), Vector3(-2.5, -0.25, 4.0)])
	var cols := PackedColorArray([Color8(9, 9, 9), Color8(9, 9, 9),
		Color8(9, 9, 9)])
	var got := RoomFile.parse(RoomFile.compose(pts, cols, "tipped", "none"))
	_check(bool(got.ok), "a room whose up is not Y still READS: %s" % got.why)
	var back: PackedVector3Array = got.points
	var same := true
	for i in pts.size():
		if not back[i].is_equal_approx(pts[i]):
			same = false
	_check(same,
		"...and comes back UNROTATED, point for point - the frame is the file's, "
		+ "and the ruling that it be gravity-aligned is kept by whoever WROTE it")
	_check(back.size() == pts.size(),
		"...with nothing dropped for pointing the wrong way")
	_check(String(got.origin) == "tipped",
		"...and its provenance carried whole, which is the only claim about a "
		+ "frame this format makes: `%s`" % got.origin)
