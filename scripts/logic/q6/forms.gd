extends RefCounted
## BODY FORMS (game step 3, owner GO 2026-11-21). The six lines are the body, feet to head, and
## they are Havata's six joint lines (scripts/logic/body/havata_sign.gd, bottom up: ankle, knee,
## hip, shoulder, elbow, wrist; yang = the joint extended, yin = folded). So a hexagram IS a
## pose, and a FORM (a kung fu routine) is a short walk on the board: each next pose changes one
## line, one joint. A form quest walks the shortest Q6 path from your hexagram now toward a
## target (the cast's next hexagram, or your goal), 3 to 6 poses; the pose camera checks each one
## as it is held. A user's own form is a list of learned poses (their Havata signs), named.
## Pure: no camera, no file (FormStore below takes a path).

const Q6Graph := preload("res://scripts/logic/q6/graph.gd")

const MIN_POSES: int = 3
const MAX_POSES: int = 6
## Seconds a pose must be held (the camera reads the same sign) to count.
const HOLD_S: float = 2.0
## Body level of each line, feet (line 1) to head (line 6).
const LEVEL: Array[String] = ["feet", "knees", "hips", "shoulders", "elbows", "hands"]
const JOINT: Array[String] = ["ankles", "knees", "hips", "arms", "elbows", "wrists"]
const OPEN: Array[String] = ["rise onto your toes", "straighten your knees", "stand up straight at the hips",
	"lift your arms out to the sides", "straighten your elbows", "straighten your wrists"]
const CLOSE: Array[String] = ["sink onto your heels", "bend your knees", "fold forward at the hips",
	"lower your arms to your sides", "bend your elbows", "bend your wrists"]


## The shortest walk from `from` to `to`, one line per step, bottom line first (a geodesic on Q6).
static func path(from: int, to: int) -> Array[int]:
	return Q6Graph.path(from & 63, (from ^ to) & 63)


## A form of MIN_POSES..MAX_POSES poses from `from` toward `to`. Too short (0 or 1 line apart):
## a detour out and back on the lowest line the two share, so it still moves the body.
static func form(from: int, to: int) -> Array[int]:
	from &= 63
	to &= 63
	var p: Array[int] = path(from, to)
	if p.size() >= MIN_POSES:
		return p.slice(0, MAX_POSES)
	var same: int = ~(from ^ to) & 63
	var e: int = 0
	while e < 6 and ((same >> e) & 1) == 0:
		e += 1
	var out: Array[int] = [from, from ^ (1 << e)]
	for b in path(from ^ (1 << e), to ^ (1 << e)).slice(1):
		out.append(b)
	out.append(to)
	return out


## The words for one pose step: which joint to open or close (from the pose before it).
static func cue(prev: int, sign: int) -> String:
	var d: int = (prev ^ sign) & 63
	if d == 0:
		return "Hold this pose."
	var parts: PackedStringArray = []
	for i in range(6):
		if (d >> i) & 1 == 1:
			parts.append(OPEN[i] if (sign >> i) & 1 == 1 else CLOSE[i])
	var s: String = " and ".join(parts)
	return s.left(1).to_upper() + s.substr(1) + "."


## The whole pose in words, feet to head (the first pose of a form).
static func describe(sign: int) -> String:
	var parts: PackedStringArray = []
	for i in range(6):
		parts.append(("%s open" if (sign >> i) & 1 == 1 else "%s folded") % JOINT[i])
	return ", ".join(parts).left(1).to_upper() + ", ".join(parts).substr(1) + "."


## The form quest (Quest.pick's shape): lens "form", check "pose".
static func quest(from: int, to: int, name: String = "") -> Dictionary:
	var poses: Array[int] = form(from, to)
	return quest_of(poses, from, to, name)


static func quest_of(poses: Array, from: int, to: int, name: String = "") -> Dictionary:
	var ps: Array[int] = []
	for p in poses:
		ps.append(int(p) & 63)
	var title: String = ("Form %s" % name) if name != "" else "A form of %d poses" % ps.size()
	return {"lens": "form", "check": "pose", "hex": from & 63, "to": to & 63, "poses": ps, "at": 0, "name": name,
		"text": "%s, feet to hands. First: %s Hold each pose %d s." % [title, describe(ps[0]), int(HOLD_S)]}


## One frame of the camera: `held` the sign read now (-1 none), `held_s` how long it has been
## that sign. Returns the quest advanced: "at" moves on when the pose was held HOLD_S.
static func step(q: Dictionary, held: int, held_s: float) -> Dictionary:
	var ps: Array = q.get("poses", [])
	var at: int = int(q.get("at", 0))
	if at < ps.size() and held == int(ps[at]) and held_s >= HOLD_S:
		q["at"] = at + 1
	return q


static func done(q: Dictionary) -> bool:
	return int(q.get("at", 0)) >= (q.get("poses", []) as Array).size() and not (q.get("poses", []) as Array).is_empty()


## The next cue in chat ("" when the form is done).
static func next_cue(q: Dictionary) -> String:
	var ps: Array = q.get("poses", [])
	var at: int = int(q.get("at", 0))
	if at >= ps.size() or at == 0:
		return ""
	return "Pose %d of %d: %s" % [at + 1, ps.size(), cue(int(ps[at - 1]), int(ps[at]))]


## A user's own form from learned pose names: {name -> sign} from RemoteMap's poses.
## {ok, poses, why}. Unknown names and poses with no sign are refused.
static func from_names(names: Array, signs: Dictionary) -> Dictionary:
	var ps: Array[int] = []
	for n in names:
		var k: String = String(n).strip_edges().to_lower()
		if k == "":
			continue
		if not signs.has(k):
			return {"ok": false, "poses": ps, "why": "I do not know the pose \"%s\" yet. Teach it in Learn, body." % k}
		ps.append(int(signs[k]) & 63)
	if ps.size() < 2 or ps.size() > MAX_POSES:
		return {"ok": false, "poses": ps, "why": "A form is 2 to %d poses." % MAX_POSES}
	return {"ok": true, "poses": ps, "why": ""}


## The saved forms: {name: [signs]} in one JSON file (a test hands its own path).
class FormStore extends RefCounted:
	var path: String = "user://journal/forms.json"

	func _init(p_path: String = "user://journal/forms.json") -> void:
		path = p_path

	func all() -> Dictionary:
		if not FileAccess.file_exists(path):
			return {}
		var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		return v if v is Dictionary else {}

	func save(name: String, poses: Array) -> bool:
		var d: Dictionary = all()
		d[name.strip_edges().to_lower().left(20)] = poses.duplicate()
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
		if f == null:
			return false
		f.store_string(JSON.stringify(d))
		f.close()
		return true
