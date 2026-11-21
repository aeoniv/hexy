extends RefCounted
## THE FULL HUMAN DESIGN PROFILE, COMPUTED ON THE PHONE (b184 c). Pure. From the stamped birth's
## figure (birth_figure.gd: Sun, Earth, Moon at birth and at the design moment) and the other
## bodies (hd_bodies.gd), 26 activations -> gates -> channels -> defined centres -> type,
## strategy, authority; the profile is the figure's (birth Sun line / design Sun line).
## Havata's HD module (apps/havata scripts/hd/, f91404a) asks a cloud service for the chart;
## Hexy keeps the birth on the phone and derives it here instead. The plain words follow
## Havata's hd_profile.gd names (types, authorities, centre ids).

const BirthFigure := preload("res://scripts/logic/q6/birth_figure.gd")
const Bodies := preload("res://scripts/logic/q6/hd_bodies.gd")

const CENTRES: Dictionary = {
	"head": [64, 61, 63],
	"ajna": [47, 24, 4, 17, 43, 11],
	"throat": [62, 23, 56, 35, 12, 45, 33, 8, 31, 20, 16],
	"g": [7, 1, 13, 25, 46, 2, 15, 10],
	"heart": [21, 40, 26, 51],
	"sacral": [5, 14, 29, 59, 9, 3, 42, 27, 34],
	"solar_plexus": [6, 37, 22, 36, 30, 55, 49],
	"spleen": [48, 57, 44, 50, 32, 28, 18],
	"root": [53, 60, 52, 19, 39, 41, 58, 38, 54],
}
const CHANNELS: Array = [[1, 8], [2, 14], [3, 60], [4, 63], [5, 15], [6, 59], [7, 31], [9, 52], [10, 20], [10, 34], [10, 57],
	[11, 56], [12, 22], [13, 33], [16, 48], [17, 62], [18, 58], [19, 49], [20, 34], [20, 57], [21, 45], [23, 43], [24, 61],
	[25, 51], [26, 44], [27, 50], [28, 38], [29, 46], [30, 41], [32, 54], [34, 57], [35, 36], [37, 40], [39, 55], [42, 53],
	[47, 64]]
const MOTORS: Array[String] = ["sacral", "solar_plexus", "heart", "root"]
const STRATEGY: Dictionary = {"generator": "wait to respond", "manifesting_generator": "wait to respond, then inform",
	"manifestor": "inform before you act", "projector": "wait for the invitation", "reflector": "wait a lunar cycle"}
const TYPE_WORDS: Dictionary = {"generator": "Generator", "manifesting_generator": "Manifesting Generator",
	"manifestor": "Manifestor", "projector": "Projector", "reflector": "Reflector"}
const AUTH_WORDS: Dictionary = {"emotional": "emotional (solar plexus)", "sacral": "sacral", "splenic": "splenic",
	"ego": "ego (heart)", "self": "self-projected (G)", "mental": "mental (environment)", "lunar": "lunar"}


static func centre_of(gate: int) -> String:
	for c in CENTRES:
		if (CENTRES[c] as Array).has(gate):
			return c
	return ""


## The 26 activations: {personality: {body: activation}, design: {...}}.
static func activations(fig: Dictionary) -> Dictionary:
	var anchor: float = float(fig.anchor)
	var out: Dictionary = {}
	for side in ["personality", "design"]:
		var jd: float = float(fig.birth_jd) if side == "personality" else float(fig.design.jd)
		var src: Dictionary = fig[side]
		var a: Dictionary = {"sun": src.sun, "earth": src.earth}
		if src.has("moon"):
			a["moon"] = src.moon
		var lons: Dictionary = Bodies.longitudes(jd)
		for b in lons:
			a[b] = BirthFigure.activation(float(lons[b]), anchor)
		out[side] = a
	return out


static func chart_of_gates(gates: Array) -> Dictionary:
	var gset: Dictionary = {}
	for g in gates:
		gset[int(g)] = true
	var chans: Array = []
	var defined: Dictionary = {}
	var adj: Dictionary = {}
	for ch in CHANNELS:
		if gset.has(int(ch[0])) and gset.has(int(ch[1])):
			chans.append("%d-%d" % [ch[0], ch[1]])
			var a: String = centre_of(int(ch[0]))
			var b: String = centre_of(int(ch[1]))
			defined[a] = true
			defined[b] = true
			adj[a] = (adj.get(a, []) as Array) + [b]
			adj[b] = (adj.get(b, []) as Array) + [a]
	var reach_throat: Callable = func(start: String) -> bool:
		var seen: Dictionary = {start: true}
		var q: Array = [start]
		while not q.is_empty():
			var c: String = q.pop_front()
			if c == "throat":
				return true
			for n in adj.get(c, []):
				if not seen.has(n):
					seen[n] = true
					q.append(n)
		return false
	var motor_throat: bool = false
	for mc in MOTORS:
		if defined.has(mc) and reach_throat.call(mc):
			motor_throat = true
	var type: String = "reflector"
	if defined.has("sacral"):
		type = "manifesting_generator" if motor_throat else "generator"
	elif not defined.is_empty():
		type = "manifestor" if motor_throat else "projector"
	var auth: String = "lunar"
	if defined.has("solar_plexus"):
		auth = "emotional"
	elif defined.has("sacral"):
		auth = "sacral"
	elif defined.has("spleen"):
		auth = "splenic"
	elif defined.has("heart"):
		auth = "ego"
	elif defined.has("g"):
		auth = "self"
	elif type == "projector":
		auth = "mental"
	var centres: Array = []
	for c in CENTRES:
		if defined.has(c):
			centres.append(c)
	return {"type": type, "strategy": STRATEGY[type], "authority": auth, "centres": centres, "channels": chans}


## The whole profile of a birth figure (birth_figure.gd of_utc / of_local).
static func chart(fig: Dictionary) -> Dictionary:
	var act: Dictionary = activations(fig)
	var gates: Array = []
	for side in act:
		for b in act[side]:
			var g: int = int(act[side][b].king_wen)
			if not gates.has(g):
				gates.append(g)
	gates.sort()
	var c: Dictionary = chart_of_gates(gates)
	c["gates"] = gates
	c["profile"] = String(fig.get("profile", ""))
	c["cross"] = [int(act.personality.sun.king_wen), int(act.personality.earth.king_wen), int(act.design.sun.king_wen), int(act.design.earth.king_wen)]
	c["activations"] = act
	return c


## Plain lines for the chat.
static func lines(c: Dictionary) -> Array[String]:
	var cen: PackedStringArray = []
	for x in c.centres:
		cen.append(String(x).replace("_", " "))
	return [
		"%s, profile %s. Strategy: %s." % [TYPE_WORDS[c.type], String(c.profile), String(c.strategy)],
		"Authority: %s." % AUTH_WORDS[c.authority],
		"Defined centres: %s." % (", ".join(cen) if not cen.is_empty() else "none"),
		"Channels: %s." % (", ".join(PackedStringArray(c.channels)) if not (c.channels as Array).is_empty() else "none"),
		"Cross gates: %d/%d | %d/%d." % [c.cross[0], c.cross[1], c.cross[2], c.cross[3]],
		"Gates: %s." % ", ".join(PackedStringArray((c.gates as Array).map(func(g): return str(g)))),
	]
