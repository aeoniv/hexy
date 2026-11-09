extends RefCounted
## TWO TAPS, AND A ROOM LANDS ON A ROOM — the alignment between a room file's
## own frame and the live ARCore session's. `docs/room-file.md`, `docs/ar-lens.md`.
##
## WHAT THE PROBLEM IS NOT. It is not a registration problem. There is no ICP
## here, no feature matching, no point cloud to align against a point cloud —
## ARCore hands out a pose and a floor, not a scan, and a phone has no business
## running a solver at the moment somebody is standing in their kitchen wanting
## to see it as it was.
##
## WHAT IT IS. Two named taps, in a fixed order, each pinning ONE known place:
##
##   1. "centre"           — aim at the ring centre and tap
##   2. "facing the wall"  — face the marked wall and tap
##
## Two correspondences is exactly enough, because of what the format already
## ruled away:
##
## ── SCALE IS 1, AND THAT IS THE FORMAT'S DOING ───────────────────────────────
##
## A general 3D alignment is SEVEN degrees of freedom: rotation (3), translation
## (3) and scale (1). Here it is FOUR. `docs/room-file.md` rules that a room file
## is METRIC — metres, always, with no unit field and no scale comment, because a
## scale a file can declare is a scale a file can declare wrongly. ARCore's
## session frame is metric too. So the scale between them is 1, it is not solved
## for, it is not estimated, and it cannot drift: two metres in the file is two
## metres in the room, and if it is not then the file is wrong and no tap can fix
## that.
##
## And two of the three rotations go the same way. Both frames have Y up along
## gravity — ARCore measures it, and a room file that is lying on its side reads
## as a room lying on its side, which the spec says plainly. So the only rotation
## left is YAW: one angle about the up axis, which is the one thing a person
## standing in a room genuinely cannot be expected to know.
##
## FOUR NUMBERS, TWO TAPS, AND EVERY ONE OF THEM MEASURED. Nothing here is
## fitted, averaged or regularised.
##
## ── THE DEGENERATE CASE, AND WHY IT IS A REFUSAL ─────────────────────────────
##
## Two taps at the same place give a direction of zero length, and a yaw off a
## zero-length direction is a NaN — or worse, a plausible-looking angle out of
## floating point noise. A room aligned to noise is a room drawn confidently in
## the wrong place, which is the one failure this whole feature is judged on. So
## taps closer than [MIN_SEP_M] are refused IN WORDS and the ritual sends the
## person back for a second tap somewhere else.
##
## ── AND IT IS PERSISTED PER SOURCE TAG ───────────────────────────────────────
##
## `user://room_anchors.json`, keyed by the room file's own `origin` comment. A
## room re-opened tomorrow is RE-AIMED rather than re-taught — but a saved
## alignment is a coordinate in an ARCore origin that no longer exists, so what
## is stored is the map from the ROOM's frame to a frame the taps described, and
## the ritual is offered again whenever the person wants it. See [Store].

## The shortest honest baseline between two taps, in metres. Half a metre of
## separation across a room-sized rotation is about a degree of yaw error per
## centimetre of tap error; below 30 cm the arithmetic stops being about the room
## and starts being about the thumb.
const MIN_SEP_M := 0.30

## The two named intents, in the order the ritual asks for them. The NAMES are
## the contract with `window_tenant.gd`: a step is identified by what a person
## was told to do, never by an index.
const TAP_CENTRE := "centre"
const TAP_WALL := "facing the wall"
const TAPS := [TAP_CENTRE, TAP_WALL]

## What a person is told, per tap. Here rather than in the tenant because the
## words and the arithmetic they produce belong to the same file — an
## instruction that drifted from what the maths expects is a room aligned to a
## sentence nobody said.
const WORDS := {
	TAP_CENTRE: "aim at the ring centre and tap",
	TAP_WALL: "face the marked wall and tap",
}

const STORE_PATH := "user://room_anchors.json"


## THE SOLVE. Two correspondences in, one Transform3D out — the map that takes a
## point in the ROOM FILE's frame to a point in the ARCore SESSION's frame.
##
## Static and pure, so the suite pins every number with no lens, no camera and
## no scene.
##
## Returns:
##   ok      — whether there is an alignment
##   why     — the sentence, when there is not
##   xform   — Transform3D: room frame -> session frame
##   yaw_deg — the one rotation, about gravity, for the panel
##   lever_m — how far apart the two taps were, which is the number that says
##             how much to trust the yaw
static func solve(room_a: Vector3, world_a: Vector3,
		room_b: Vector3, world_b: Vector3) -> Dictionary:
	var out := {
		"ok": false, "why": "", "xform": Transform3D(), "yaw_deg": 0.0,
		"lever_m": 0.0,
	}
	# FLAT, BOTH SIDES. Only the ground-plane direction carries yaw; the height
	# difference between two taps is a fact about a thumb, not about a room.
	var ra := Vector2(room_b.x - room_a.x, room_b.z - room_a.z)
	var wa := Vector2(world_b.x - world_a.x, world_b.z - world_a.z)
	out.lever_m = min(ra.length(), wa.length())
	if ra.length() < MIN_SEP_M or wa.length() < MIN_SEP_M:
		out.why = "those two taps are %.2f m apart - stand somewhere else " \
			% out.lever_m + "and tap again, at least %.2f m from the first" \
			% MIN_SEP_M
		return out

	# THE ANGLE BETWEEN TWO DIRECTIONS ON THE GROUND. atan2 of each, differenced
	# — not acos of a dot, which loses the sign and would align half the rooms
	# mirror-imaged.
	var yaw := atan2(wa.y, wa.x) - atan2(ra.y, ra.x)
	# NOTE ON THE SIGN. Vector2(x, z) puts WORLD Z into the vector's y, so this
	# angle is measured in the x-z plane with z as the "up" of the 2D frame. A
	# rotation of `-yaw` about Godot's +Y axis is the same turn, because +Y
	# rotation carries +Z toward +X. Getting this backwards mirrors the room,
	# which looks almost right until you walk into a wall that is not there.
	var basis := Basis(Vector3.UP, -yaw)
	# THE PIVOT IS THE FIRST TAP, deliberately. It is the "centre" tap, the one
	# a person aimed at a marked place rather than merely faced; pinning the
	# transform there means the error from the second tap shows up as yaw
	# (which the lever length quantifies) rather than as an offset nobody can
	# see the cause of.
	var origin := world_a - basis * room_a
	out.xform = Transform3D(basis, origin)
	out.yaw_deg = rad_to_deg(wrapf(-yaw, -PI, PI))
	out.ok = true
	return out


## A point in the room file's frame, in the session's frame. One function so no
## caller multiplies a matrix by hand and gets the order wrong.
static func to_session(xform: Transform3D, at: Vector3) -> Vector3:
	return xform * at


## And back, for the one thing that needs it: turning a live tap into "where in
## the room file am I standing".
static func to_room(xform: Transform3D, at: Vector3) -> Vector3:
	return xform.affine_inverse() * at


## THE SCALE, SAID ONCE, WHERE A DOUBTER WILL LOOK. Both frames are metric by
## rule (`docs/room-file.md`), so this is 1 and is not solved for. It is a
## function rather than a constant because a reader asking "is there really no
## scale here" deserves to find the answer at the top of a definition rather
## than in a comment they might not scroll to.
static func scale() -> float:
	return 1.0


## How far the two taps were apart, which is the honesty number. A yaw solved on
## a 30 cm lever with a 2 cm thumb is good to about four degrees; on a 3 m lever
## it is good to under half of one. The panel prints it beside the angle so a
## crooked room has a visible cause.
static func trust_line(lever_m: float, yaw_deg: float) -> String:
	if lever_m <= 0.0:
		return "not aligned"
	return "%+.1f° yaw on a %.2f m lever" % [yaw_deg, lever_m]


## ── THE STORE ───────────────────────────────────────────────────────────────
##
## A thin book of alignments, keyed by the room file's own `origin` comment.
## Deliberately thin: it reads a JSON file, it writes a JSON file, and it holds
## no opinion about when either should happen.
##
## WHAT IS STORED AND WHY IT IS NOT A LIE. An ARCore session mints a new origin
## every time it opens — `lens_sense.gd` forgets every anchor on stop for exactly
## that reason, and a transform saved into last session's origin would be a
## coordinate in a frame that no longer exists. What is saved here is the same
## thing on purpose, and the honesty is in the WORDS: a stored alignment is
## offered as a STARTING GUESS for a room a person has aligned before, never as
## an alignment that is still true. The ritual is one tap-tap away and always
## offered.
class Store extends RefCounted:
	var _book := {}
	var _path := STORE_PATH
	var _why := ""

	func _init(path: String = STORE_PATH) -> void:
		_path = path
		load_book()

	## Every alignment on disk. A missing file is the ordinary case and not a
	## fault: a phone nobody has aligned a room on has no book.
	func load_book() -> bool:
		_book = {}
		_why = ""
		if not FileAccess.file_exists(_path):
			return false
		var fh := FileAccess.open(_path, FileAccess.READ)
		if fh == null:
			_why = "the book of alignments will not open"
			return false
		var text := fh.get_as_text()
		fh.close()
		var got: Variant = JSON.parse_string(text)
		if typeof(got) != TYPE_DICTIONARY:
			_why = "the book of alignments is not readable - starting a new one"
			return false
		_book = got
		return true

	## REMEMBER ONE, under the room file's origin tag. Stores the four numbers
	## the solve produced rather than a sixteen-float matrix: a yaw and a
	## translation are a thing a person could check by hand, and a matrix is a
	## thing nobody ever has.
	func remember(origin: String, got: Dictionary) -> bool:
		if origin == "" or not bool(got.get("ok", false)):
			return false
		var xf: Transform3D = got.get("xform", Transform3D())
		_book[origin] = {
			"yaw_deg": float(got.get("yaw_deg", 0.0)),
			"at": [xf.origin.x, xf.origin.y, xf.origin.z],
			"lever_m": float(got.get("lever_m", 0.0)),
			"when": int(Time.get_unix_time_from_system()),
		}
		return save_book()

	func save_book() -> bool:
		var fh := FileAccess.open(_path, FileAccess.WRITE)
		if fh == null:
			_why = "the book of alignments will not save"
			return false
		fh.store_string(JSON.stringify(_book, "\t"))
		fh.close()
		return true

	## The last alignment for a tag, rebuilt into a Transform3D — or an empty
	## dictionary, which is a room nobody has aligned yet and not an error.
	func recall(origin: String) -> Dictionary:
		var row: Variant = _book.get(origin, null)
		if typeof(row) != TYPE_DICTIONARY:
			return {}
		var at: Array = row.get("at", [0.0, 0.0, 0.0])
		if at.size() != 3:
			return {}
		var yaw := float(row.get("yaw_deg", 0.0))
		var basis := Basis(Vector3.UP, deg_to_rad(yaw))
		return {
			"xform": Transform3D(basis,
				Vector3(float(at[0]), float(at[1]), float(at[2]))),
			"yaw_deg": yaw,
			"lever_m": float(row.get("lever_m", 0.0)),
			"when": int(row.get("when", 0)),
		}

	func has(origin: String) -> bool:
		return _book.has(origin)

	func forget(origin: String) -> bool:
		if not _book.has(origin):
			return false
		_book.erase(origin)
		return save_book()

	func tags() -> Array:
		return _book.keys()

	func why() -> String:
		return _why

	func line() -> String:
		if _book.is_empty():
			return "anchors none"
		return "anchors %s" % ", ".join(PackedStringArray(_book.keys()))
