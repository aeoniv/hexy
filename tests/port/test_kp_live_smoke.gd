extends SceneTree
## THE LIVE LABELS, WRITTEN AND READ BACK OFF THE DISK — no camera, no plugin,
## no socket. Every frame goes in through `feed()` and every instant is a number
## this file wrote: the shape of an output can be green for a year while the
## thing that fills it is wrong, so this parses the `.kp` back byte for byte.
##
## What is asserted, in order:
##   1. THE HEADER — "HXKP", v1, reserved 0, first/last/frames, 28 bytes,
##   2. THE STRIDE — 537 bytes a record, frame N at 28 + 537*N,
##   3. THE LAW — at_ns == 0 is counted `unstamped` and written NOWHERE,
##   4. THE TRIM — before the arm and after the stop are dropped,
##   5. THE NaN RULE — an absent norm is 132 NaN, never 132 zeroes,
##   6. TWO SPACES, TWO FILES — same frames, different numbers,
##   7. THE SIDECAR — kp_pass's own field list, read out of kp_pass.py,
##   8. THE SOURCE — learned from the take directory, or left empty.
## Prints === ALL PASS === or fails.

const KpLive = preload("res://scripts/logic/body/kp_live.gd")
const Pose = preload("res://scripts/logic/body/pose_sense.gd")

var _fails := 0
const MIN_CHECKS := 25
var _checks := 0

## The rig's clock, faked: the host stamps its own
## nanoseconds and the seam moves them by a fixed distance.
const HOST_BASE := 1_500_000_000_000_000
const SHARED_BASE := 1_700_000_000_000_000_000
const SKEW := SHARED_BASE - HOST_BASE

var _dir := ""


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)


func _host(ms: int) -> int:
	return HOST_BASE + ms * 1_000_000


func _shared(ms: int) -> int:
	return SHARED_BASE + ms * 1_000_000


func _new_session() -> RefCounted:
	var k := KpLive.new()
	k.host_ns_to_shared_ns = func(host_ns: int) -> int:
		return host_ns + SKEW
	return k


func _init() -> void:
	_dir = OS.get_user_data_dir().path_join("kp_live_smoke")
	DirAccess.make_dir_recursive_absolute(_dir)
	for name: String in (DirAccess.open(_dir).get_files() if DirAccess.open(_dir) != null else []):
		DirAccess.remove_absolute(_dir.path_join(name))

	_the_take()
	_the_binary()
	_the_sidecar()
	_the_law_alone()

	print("checks: ", _checks)
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL floor: ", _checks, " checks, want ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	else:
		printerr("=== ", _fails, " FAILED ===")
	quit(1 if _fails > 0 else 0)


# ── the take ─────────────────────────────────────────────────────────────────

var _said: Array = []
var _k: RefCounted = null


func _the_take() -> void:
	var k := _new_session()
	_k = k
	k.noted.connect(func(line: String): _said.append(line))
	_check(not k.recording(), "a fresh session is not recording")
	_check(k.feed(_host(10), Pose.mock_pose(1.0)) == false,
		"a frame fed before the arm is not kept - there is no take to keep it in")

	var armed: bool = k.arm("sid-kp", 3, _shared(100), _dir, "sid-kp", "dev7",
		"front")
	_check(armed, "the shutter opened")
	_check(k.arm("sid-kp", 3, _shared(100), _dir, "sid-kp", "dev7") == false,
		"and a second arm on an armed session is refused")

	# BEFORE THE SHUTTER. Trimmed exactly as a clip is.
	_check(k.feed(_host(50), Pose.mock_pose(0.0), Pose.mock_pose(0.0)) == false,
		"THE TRIM - a body from before the arm is dropped")

	# THE LAW. An unstamped body is counted and goes nowhere.
	_check(k.feed(0, Pose.mock_pose(9.0), Pose.mock_pose(9.0)) == false,
		"THE LAW - at_ns 0 is not a time, and the frame is not written")
	_check(k.unstamped() == 1, "and it is counted as unstamped")
	_check(k.feed(-5, Pose.mock_pose(9.0)) == false,
		"a negative stamp is not a time either")
	_check(k.unstamped() == 2, "and it is counted too")

	# FOUR GOOD FRAMES, one of them with no normalized reading at all.
	for i in 4:
		var ms := 200 + i * 100
		var norm := Pose.mock_pose(float(i) + 0.5)
		if i == 2:
			norm = PackedFloat32Array()
		_check(k.feed(_host(ms), Pose.mock_pose(float(i)), norm),
			"a stamped body inside the window is kept (frame %d)" % i)

	# A malformed body is not stored short.
	var half := PackedFloat32Array()
	half.resize(60)
	_check(k.feed(_host(250), half) == false,
		"a half body is refused rather than written as a whole one")

	# AFTER THE STOP. The stop instant trims the tail; a frame past it that
	# arrives before stop() is called is dropped at stop().
	_check(k.feed(_host(900), Pose.mock_pose(7.0), Pose.mock_pose(7.0)),
		"a body past the eventual stop is taken in...")

	var files: Array = k.stop(_shared(800))
	_check(files.size() == 2, "TWO SPACES, TWO FILES - one pair each")
	_check(k.kept() == 4, "...and trimmed off at the stop, leaving four")
	_check(not k.recording(), "the shutter closed")

	var summary := ""
	for line: String in _said:
		if line.begins_with("live labels:"):
			summary = line
	_check(summary.contains("4 kept") and summary.contains("2 unstamped"),
		"the stop line says fed, kept and unstamped, so a take that wrote "
		+ "nothing names which silence it was (%s)" % summary)


# ── the binary ───────────────────────────────────────────────────────────────

func _the_binary() -> void:
	for space: String in ["norm", "world"]:
		var p := _dir.path_join("sid-kp_kp-%s-dev7.kp" % space)
		var f := FileAccess.open(p, FileAccess.READ)
		_check(f != null, "%s.kp landed in the take" % space)
		if f == null:
			continue
		f.big_endian = false
		_check(f.get_buffer(4).get_string_from_ascii() == "HXKP",
			"%s: it starts with HXKP" % space)
		_check(f.get_16() == 1, "%s: version 1" % space)
		_check(f.get_16() == 0, "%s: reserved 0" % space)
		var first := f.get_64()
		var last := f.get_64()
		var frames := f.get_32()
		_check(f.get_position() == KpLive.HEADER_SIZE,
			"%s: the header is 28 bytes" % space)
		_check(frames == 4, "%s: four frames" % space)
		_check(first == _shared(200) and last == _shared(500),
			"%s: first and last are the frames' own instants" % space)
		_check(f.get_length() == KpLive.HEADER_SIZE + 537 * frames,
			"THE STRIDE - %s is 28 + 537*4 bytes and not one more" % space)

		# FRAME 2 IN O(1), which is the whole reason the stride is fixed.
		f.seek(KpLive.HEADER_SIZE + 537 * 2)
		var t := f.get_64()
		var present := f.get_8()
		var vals: Array = []
		for _i in 132:
			vals.append(f.get_float())
		_check(t == _shared(400), "%s: frame 2 is where the stride says it is" % space)
		if space == "norm":
			# THE NaN RULE. The frame happened; the norm file says so with a hole.
			_check(present == 0,
				"norm: the frame with no normalized reading is present=0")
			var all_nan := true
			var any_zero := false
			for v: float in vals:
				if not is_nan(v):
					all_nan = false
				if v == 0.0:
					any_zero = true
			_check(all_nan and not any_zero,
				"THE NaN RULE - an absent body is 132 NaN, never a landmark at "
				+ "the origin")
		else:
			_check(present == 1,
				"world: the SAME frame is present in the world file - one signal, "
				+ "two spaces, and only one of them had a hole")
			var expect := Pose.mock_pose(2.0)
			_check(abs(float(vals[0]) - expect[0]) < 1e-6
					and abs(float(vals[131]) - expect[131]) < 1e-6,
				"world: and the floats are the body that went in")
		f.close()


# ── the sidecar ──────────────────────────────────────────────────────────────

## kp_pass.py's field list, READ OUT OF kp_pass.py rather than retyped. The two
## writers describing the same file must describe it in the same words, and a
## list copied by hand into a test drifts the first time either side moves.
func _kp_pass_keys() -> Array:
	var src := FileAccess.get_file_as_string("res://tools/kp_pass.py")
	var out: Array = []
	var body := src.get_slice("def sidecar_dict(", 1)
	body = body.get_slice("# ------", 0)
	# Every `"key":` and `"key",` at the head of a dict entry in that function.
	var i := 0
	while true:
		var a := body.find("\"", i)
		if a < 0:
			break
		var b := body.find("\"", a + 1)
		if b < 0:
			break
		var word := body.substr(a + 1, b - a - 1)
		var after := body.substr(b + 1, 1)
		if after == ":" and not out.has(word):
			out.append(word)
		i = b + 1
	# `gen` is written by kp_pass through `d["gen"] = ...` rather than in the
	# dict literal - it is absent from a video sidecar whose cam sidecar carried
	# none. The live lane always knows its generation, so it is always there.
	if not out.has("gen"):
		out.append("gen")
	return out


func _the_sidecar() -> void:
	var want := _kp_pass_keys()
	_check(want.size() >= 15,
		"kp_pass.py's own sidecar field list was read, not retyped (%d fields)"
		% want.size())
	for space: String in ["norm", "world"]:
		var p := _dir.path_join("sid-kp_kp-%s-dev7.json" % space)
		var txt := FileAccess.get_file_as_string(p)
		var d: Variant = JSON.parse_string(txt)
		_check(d is Dictionary, "%s.json parses" % space)
		if not (d is Dictionary):
			continue
		var got: Dictionary = d
		var missing: Array = []
		for key: String in want:
			if not got.has(key):
				missing.append(key)
		_check(missing.is_empty(),
			"THE SIDECAR - %s carries every field kp_pass writes (missing %s)"
			% [space, str(missing)])
		var extra: Array = []
		for key: String in got.keys():
			if not want.has(key):
				extra.append(key)
		_check(extra == ["unstamped"],
			"and exactly one word kp_pass has no use for - the count only a "
			+ "live lane can have (%s)" % str(extra))
		_check(String(got["lane"]) == "live"
				and String(got["model"]).begins_with("holistic-live-"),
			"%s: the lane says live and the model says which live" % space)
		_check(String(got["space"])
				== ("normalized" if space == "norm" else "mediapipe-world"),
			"%s: one landmark space per file, and the field is singular" % space)
		_check(int(got["frames"]) == 4 and int(got["unstamped"]) == 2,
			"%s: frames and unstamped agree with the take" % space)
		_check(int(got["present"]) == (3 if space == "norm" else 4),
			"%s: present counts the records with a body in them" % space)
		var coco: Array = []
		for v: float in Array(got["coco17"]):
			coco.append(int(v))
		_check(coco == Array(KpLive.COCO17),
			"%s: the COCO map rides the sidecar so a trainer never hardcodes it"
			% space)
		_check(String(got["source"]) == "",
			"%s: no clip beside these labels, so source is empty rather than a "
			% space + "filename a reader would fail to open")
		_check(String(got["file"]) == "sid-kp_kp-%s-dev7.kp" % space,
			"%s: the sidecar names its own binary" % space)


# ── the law, with no clock at all ────────────────────────────────────────────

func _the_law_alone() -> void:
	# An unset seam is not a reason to guess: every frame is unstamped and
	# nothing is written, which is the honest reading of "this phone does not
	# know what time the rig thinks it is".
	var k := KpLive.new()
	k.arm("sid-x", 0, _shared(0), _dir, "take-x", "devX")
	k.feed(_host(10), Pose.mock_pose(0.0), Pose.mock_pose(0.0))
	k.feed(_host(20), Pose.mock_pose(1.0), Pose.mock_pose(1.0))
	var files: Array = k.stop(_shared(100))
	_check(files.is_empty() and k.unstamped() == 2,
		"NO SEAM, NO CLOCK, NO FRAME - two good bodies, both unstamped, "
		+ "nothing on disk")
	_check(not FileAccess.file_exists(_dir.path_join("take-x_kp-norm-devX.kp")),
		"and a `.kp` with no frames is not written empty")

	# THE SOURCE, when the clip IS there. Learned off the take directory at the
	# stop rather than at the arm.
	var mp4 := _dir.path_join("sid-src_devS.mp4")
	var mf := FileAccess.open(mp4, FileAccess.WRITE)
	mf.store_8(0)
	mf.close()
	var k2 := _new_session()
	k2.arm("sid-src", 1, _shared(0), _dir, "sid-src", "devS", "front")
	k2.feed(_host(10), Pose.mock_pose(0.0), Pose.mock_pose(0.0))
	k2.stop(_shared(100))
	var side: Variant = JSON.parse_string(FileAccess.get_file_as_string(
		_dir.path_join("sid-src_kp-world-devS.json")))
	_check(side is Dictionary and String((side as Dictionary)["source"])
			== "sid-src_devS.mp4",
		"THE SOURCE - the clip is learned off the take directory at the stop")
