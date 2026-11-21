extends RefCounted

## HEXY THE LÓNG (owner-approved rig, assets/creature/hexy_lung.glb and
## hexy_lung_manifest.json). Pure: which parts a growth phase shows, which
## segment form each line shows, and which clip each mascot state plays.
##
## LINES: seg1 is line 1 (tail end) .. seg6 line 6 (next to the head); a yang
## line shows segN_yang, a yin line segN_yin. Hexagram bits: line i = bit i-1.
## GROWTH (manifest "growth", cumulative): 0 pearl + halo; 1 + head, face,
## seg6; 2 + seg5; 3 + seg4; 4 + seg3; 5 + seg2, seg1, tail, tail_wisp, horns,
## whiskers, the four claws.
## CLIPS (b178, authored, blended by lung_body.gd's AnimationTree): idle, active,
## finding swim (it always travels its path); resting coil; listening, thinking
## idle_hover; a tap (happy) and a friend arriving surge once, then the state's clip.

const GROWTH: Array = [
	["pearl", "pearl_halo"],
	["head", "face", "seg6"],
	["seg5"],
	["seg4"],
	["seg3"],
	["seg2", "seg1", "tail", "tail_wisp", "horns", "whiskers", "clawFL", "clawFR", "clawBL", "clawBR"],
]
const CLIPS: Dictionary = {
	"idle": "swim", "resting": "coil", "active": "swim", "finding": "swim",
	"listening": "idle_hover", "thinking": "idle_hover", "friend": "surge",
}
const ONE_SHOT: Array[String] = ["surge"]
## The older one-shot names, each now the surge.
const ONE_SHOT_OF: Dictionary = {"happy": "surge", "friend_turn": "surge"}
## Five or six lines yang: the rhythm is high, Hexy rises.
const ACTIVE_OPEN: int = 5


## Every part (segments as "segN") a phase shows.
static func parts(phase: int) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for p in range(clampi(phase, 0, 5) + 1):
		for n: String in GROWTH[p]:
			out.append(n)
	return out


## (b175, owner) HEXY ALWAYS HAS SEVEN PARTS: the head (with its face) and the six line
## segments. Growth shows only as Hexy's overall size (ui/cube_view.gd growth_scale).
const SEVEN: PackedStringArray = ["head", "face", "seg1", "seg2", "seg3", "seg4", "seg5", "seg6"]


## The node names visible for a hexagram (bits, line 1 = bit 0): always the seven parts,
## each segment in its line's form; `_phase` no longer adds or removes any.
static func visible_nodes(_phase: int, bits: int) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for n: String in SEVEN:
		if n.begins_with("seg") and n.length() == 4:
			var i: int = int(n.substr(3)) - 1
			out.append(n + ("_yang" if ((bits >> i) & 1) == 1 else "_yin"))
		else:
			out.append(n)
	return out


static func open_lines(bits: int) -> int:
	var n: int = 0
	for i in range(6):
		n += (bits >> i) & 1
	return n


## The looping clip of a mascot state; idle rises when the rhythm is high.
static func clip_for(state: String, bits: int = 0) -> String:
	if state == "idle" and open_lines(bits) >= ACTIVE_OPEN:
		return CLIPS["active"]
	if state == "friend":
		return CLIPS["idle"]
	return String(CLIPS.get(state, "swim"))
