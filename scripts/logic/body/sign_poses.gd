extends RefCounted
## THE 64 SIGN POSES, THE USER'S OWN (b184 a). Havata's 64 signs (havata_sign.gd: six joint
## lines, bottom up) are the defaults; holding your own version of a sign 3 times replaces the
## default for you: the mean of the three held skeletons is kept, with a name and the body area
## it trains. Reading a pose: the nearest of your own versions (when close enough) names the
## sign, else Havata's joint lines do. One JSON file (user://body/sign_poses.json; a test hands
## its own path). Pure apart from that file.

const HavataSign := preload("res://scripts/logic/body/havata_sign.gd")

const DEFAULT_PATH: String = "user://body/sign_poses.json"
const HOLDS: int = 3
const AREAS: PackedStringArray = ["feet", "knees", "hips", "chest", "arms", "head"]
## Mean landmark distance (normalised image units) under which a skeleton is your version.
const MATCH_DIST: float = 0.08
const N: int = 33

var path: String = DEFAULT_PATH
## {sign(str): {name, area, pose: [33*2 floats], holds}}
var own: Dictionary = {}
## {sign(str): [skeletons held so far]} (not saved until HOLDS)
var _pending: Dictionary = {}


func _init(p_path: String = DEFAULT_PATH) -> void:
	path = p_path
	if FileAccess.file_exists(path):
		var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if v is Dictionary:
			own = v


func _save() -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(own))
		f.close()


## The default area of a sign: its lowest yang line's level (all yin: the feet).
static func default_area(sign: int) -> String:
	for i in range(6):
		if (sign >> i) & 1 == 1:
			return AREAS[i]
	return AREAS[0]


## The card of one sign: {sign, name, area, own: bool, holds}.
func card(sign: int) -> Dictionary:
	sign &= 63
	var o: Dictionary = own.get(str(sign), {})
	return {"sign": sign, "name": String(o.get("name", "sign %d" % sign)), "area": String(o.get("area", default_area(sign))),
		"own": not o.is_empty() and o.has("pose"), "holds": int((_pending.get(str(sign), []) as Array).size())}


## Centre on the hips, scale by the shoulder-hip span: a skeleton comparable across distances.
static func normalise(n: PackedFloat32Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if n.size() != N * 4:
		return out
	var hip := Vector2((n[23 * 4] + n[24 * 4]) * 0.5, (n[23 * 4 + 1] + n[24 * 4 + 1]) * 0.5)
	var sh := Vector2((n[11 * 4] + n[12 * 4]) * 0.5, (n[11 * 4 + 1] + n[12 * 4 + 1]) * 0.5)
	var s: float = maxf(0.05, hip.distance_to(sh))
	for i in range(N):
		out.append((n[i * 4] - hip.x) / s)
		out.append((n[i * 4 + 1] - hip.y) / s)
	return out


static func distance(a: PackedFloat32Array, b: Array) -> float:
	if a.size() != b.size() or a.is_empty():
		return INF
	var d: float = 0.0
	for i in range(0, a.size(), 2):
		d += Vector2(a[i] - float(b[i]), a[i + 1] - float(b[i + 1])).length()
	return d / float(a.size() / 2)


## One held pose for `sign`; on the HOLDS-th the mean replaces the default. Returns the card.
func hold(sign: int, n: PackedFloat32Array) -> Dictionary:
	sign &= 63
	var z: PackedFloat32Array = normalise(n)
	if z.is_empty():
		return card(sign)
	var k: String = str(sign)
	var held: Array = _pending.get(k, [])
	held.append(z)
	_pending[k] = held
	if held.size() >= HOLDS:
		var mean: Array = []
		mean.resize(z.size())
		mean.fill(0.0)
		for h in held:
			for i in z.size():
				mean[i] = float(mean[i]) + float(h[i]) / float(held.size())
		var o: Dictionary = own.get(k, {})
		o["pose"] = mean
		o["holds"] = held.size()
		if not o.has("name"):
			o["name"] = "sign %d" % sign
		own[k] = o
		_pending.erase(k)
		_save()
	return card(sign)


func rename(sign: int, name: String) -> void:
	var k: String = str(sign & 63)
	var o: Dictionary = own.get(k, {})
	o["name"] = name.strip_edges()
	own[k] = o
	_save()


func set_area(sign: int, area: String) -> bool:
	if not AREAS.has(area):
		return false
	var k: String = str(sign & 63)
	var o: Dictionary = own.get(k, {})
	o["area"] = area
	own[k] = o
	_save()
	return true


func reset(sign: int) -> void:
	own.erase(str(sign & 63))
	_save()


## The sign a skeleton shows FOR THIS USER: the nearest own version within MATCH_DIST, else
## Havata's joint lines (-1 when too few joints are seen).
func read(n: PackedFloat32Array) -> int:
	var z: PackedFloat32Array = normalise(n)
	var best: int = -1
	var best_d: float = MATCH_DIST
	for k in own:
		var o: Dictionary = own[k]
		if o.get("pose") is Array:
			var d: float = distance(z, o.pose)
			if d < best_d:
				best_d = d
				best = int(k)
	if best >= 0:
		return best
	if n.size() != N * 4:
		return -1
	var r: Dictionary = HavataSign.lines(n)
	return int(r.mask) if int(r.seen) >= 3 else -1
