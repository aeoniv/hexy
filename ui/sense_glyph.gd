extends RefCounted
const Style = preload("res://ui/style.gd")
const Spine = preload("res://scripts/logic/floor/spine.gd")
## (gd6, build 152, owner: "recover the standard icons, the design has to be coherent") ONE GLYPH
## PER SENSE for the whole app: the Learn cells and the sense card's title draw the same mark
## through this one file. Line marks only (a face's line / circle / arc / poly), ink given.
##   motion  a phone with two motion strokes      light   a sun: disc and six rays
##   mic     three bars of rising height           tilt    a tilted bar over a level line
##   baro    two floors and an up-down arrow       loc     a place pin
##   near    a hand over a dot                      steps   two footprints
##   peer    two linked hexagons                    clock   a dial with two hands
##   camera  a lens in a body                       words   three text lines
##   body    a head over shoulders                  sight   an eye

const WORDS: Dictionary = {"motion": "motion", "light": "light", "mic": Spine.SENSE_SOUND, "tilt": "tilt", "baro": "floors",
	"loc": Spine.SENSE_PLACE, "near": "near", "steps": "steps", "peer": "Hexys", "clock": "time", "camera": "camera",
	"words": "words", Spine.SENSE_BODY: Spine.SENSE_BODY, Spine.SENSE_SIGHT: Spine.SENSE_SIGHT}


static func word(id: String) -> String:
	return String(WORDS.get(id, id))


static func draw(f: Object, id: String, at: Vector2, g: float, ink: Color, wd: float) -> void:
	match id:
		"motion":
			f.poly(PackedVector2Array([at + Vector2(-g * 0.35, -g * 0.7), at + Vector2(g * 0.35, -g * 0.7),
				at + Vector2(g * 0.35, g * 0.7), at + Vector2(-g * 0.35, g * 0.7)]), Style.NONE, ink, wd)
			f.arc(at, g * 0.85, -PI * 0.2, PI * 0.2, ink, wd)
			f.arc(at, g * 0.85, PI * 0.8, PI * 1.2, ink, wd)
		"light":
			f.circle(at, g * 0.35, ink, false, wd)
			for k in range(6):
				var d: Vector2 = Vector2.from_angle(TAU * float(k) / 6.0)
				f.line(at + d * g * 0.55, at + d * g * 0.9, ink, wd)
		"mic":
			for k in range(3):
				var h: float = g * (0.35 + 0.3 * float(k))
				var x: float = (float(k) - 1.0) * g * 0.45
				f.line(at + Vector2(x, h), at + Vector2(x, -h), ink, wd)
		"tilt":
			f.line(at + Vector2(-g, g * 0.5), at + Vector2(g, g * 0.5), ink, wd)
			f.line(at + Vector2(-g * 0.8, g * 0.2), at + Vector2(g * 0.8, -g * 0.6), ink, wd)
		"baro":
			f.line(at + Vector2(-g, -g * 0.7), at + Vector2(g * 0.2, -g * 0.7), ink, wd)
			f.line(at + Vector2(-g, g * 0.7), at + Vector2(g * 0.2, g * 0.7), ink, wd)
			f.line(at + Vector2(g * 0.6, -g * 0.8), at + Vector2(g * 0.6, g * 0.8), ink, wd)
			f.polyline(PackedVector2Array([at + Vector2(g * 0.35, -g * 0.5), at + Vector2(g * 0.6, -g * 0.8), at + Vector2(g * 0.85, -g * 0.5)]), ink, wd)
			f.polyline(PackedVector2Array([at + Vector2(g * 0.35, g * 0.5), at + Vector2(g * 0.6, g * 0.8), at + Vector2(g * 0.85, g * 0.5)]), ink, wd)
		"loc":
			f.circle(at + Vector2(0, -g * 0.3), g * 0.4, ink, false, wd)
			f.polyline(PackedVector2Array([at + Vector2(-g * 0.35, -g * 0.1), at + Vector2(0, g * 0.9), at + Vector2(g * 0.35, -g * 0.1)]), ink, wd)
		"near":
			f.arc(at + Vector2(0, -g * 0.1), g * 0.7, PI * 1.1, PI * 1.9, ink, wd)
			f.circle(at + Vector2(0, g * 0.55), g * 0.18, ink, true)
		"steps":
			f.circle(at + Vector2(-g * 0.35, g * 0.3), g * 0.25, ink, false, wd)
			f.circle(at + Vector2(g * 0.35, -g * 0.3), g * 0.25, ink, false, wd)
		"peer":
			for x in [-0.45, 0.45]:
				var pts := PackedVector2Array()
				for k in range(7):
					pts.append(at + Vector2(g * float(x), 0) + Vector2.from_angle(deg_to_rad(60.0 * k + 30.0)) * g * 0.45)
				f.polyline(pts, ink, wd)
		"clock":
			f.circle(at, g * 0.8, ink, false, wd)
			f.line(at, at + Vector2(0, -g * 0.55), ink, wd)
			f.line(at, at + Vector2(g * 0.4, 0), ink, wd)
		"camera":
			f.poly(PackedVector2Array([at + Vector2(-g * 0.9, -g * 0.5), at + Vector2(g * 0.9, -g * 0.5),
				at + Vector2(g * 0.9, g * 0.6), at + Vector2(-g * 0.9, g * 0.6)]), Style.NONE, ink, wd)
			f.circle(at + Vector2(0, g * 0.05), g * 0.32, ink, false, wd)
		"words":
			for k in range(3):
				var y: float = (float(k) - 1.0) * g * 0.5
				f.line(at + Vector2(-g * 0.8, y), at + Vector2(g * (0.8 if k < 2 else 0.3), y), ink, wd)
		"body":
			f.circle(at + Vector2(0, -g * 0.5), g * 0.3, ink, false, wd)
			f.arc(at + Vector2(0, g * 0.6), g * 0.65, PI, TAU, ink, wd)
		"sight":
			f.arc(at + Vector2(0, g * 0.5), g, PI * 1.2, PI * 1.8, ink, wd)
			f.arc(at + Vector2(0, -g * 0.5), g, PI * 0.2, PI * 0.8, ink, wd)
			f.circle(at, g * 0.22, ink, true)
