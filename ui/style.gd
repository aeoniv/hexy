extends RefCounted
## (cl1, owner 2026-10-08 "this interface is dirty") THE ONE STYLE. Every face
## and the shell draw only through these constants (tests/ui/test_style_audit.gd
## fails on a Color literal, a numeric stroke width or a font size literal in
## any ui file but this one).
##   colour  one family, the port's blue (hue 199), three stops: DIM, LINE,
##           BRIGHT; AMBER only for the moving line; GROUND under everything
##   weight  HAIR 0.5, LINE_W 1.0, STRUT 2.0 dp (times u, the dp unit)
##   disc    the field's inscribed radius less DISC_MARGIN (16 dp): the one
##           circle every face draws inside
##   type    SMALL 12, BODY 14 dp

const DIM := Color("#2a6f93")
const LINE := Color("#38bdf8")
const BRIGHT := Color("#d7f3ff")
const AMBER := Color("#f59e0b")
const GROUND := Color("#02050b")
## No colour (a fill or a stroke left out) and the identity modulate of a texture.
const NONE := Color(0, 0, 0, 0)
const TINT := Color(1, 1, 1, 1)

const HAIR: float = 0.5
const LINE_W: float = 1.0
const STRUT: float = 2.0
## (gd6 B) a habit's edge on the sense comb: a strut and most of another (3.6 dp).
const HABIT_W: float = 3.6

const DISC_MARGIN: float = 16.0

const SMALL: int = 12
const BODY: int = 14
const TINY: int = 10

## (gd6) the strokes the faces draw besides the three weights: fine 0.6, light 1.6, mid 2.5, a
## bar's 2.6 and heavy 3.0 dp (times u).
const W_FINE: float = 0.6
const W_LIGHT: float = 1.6
const W_MID: float = 2.5
const W_BAR: float = 2.6
const W_HEAVY: float = 3.0

## (gd6) a check's pass and fail marks (the Teach health dot, the practice ring).
const PASS := Color("#22c55e")
const FAIL := Color("#ef4444")

## (gd6) the ask sheet's own greens: its panel, edge, text, dim text, and its buttons at rest / pressed.
const ASK_BG := Color(0.06, 0.09, 0.11, 1.0)
const ASK_EDGE := Color(0.30, 0.52, 0.48, 0.55)
const ASK_TEXT := Color(0.86, 0.93, 0.90)
const ASK_DIM := Color(0.62, 0.70, 0.68)
const ASK_BTN := Color(0.10, 0.15, 0.17, 0.95)
const ASK_BTN_DOWN := Color(0.14, 0.22, 0.24, 0.98)
## its field type 18 and button type 17 px (a sheet over the whole screen: not scaled by u).
const ASK_FIELD_PX: int = 18
const ASK_BTN_PX: int = 17


## One of the three stops at opacity `a`.
static func a(c: Color, alpha: float) -> Color:
	return Color(c, c.a * alpha)


## The disc's radius in px for a field of `field` px at `u` px per dp.
static func disc_radius(field: Vector2, u: float) -> float:
	return maxf(0.0, minf(field.x, field.y) / 2.0 - DISC_MARGIN * u)


## A type size in px.
static func type_px(size_dp: int, u: float) -> int:
	return maxi(1, int(round(float(size_dp) * u)))


## A face label's smaller size: four fifths of `fs`, never under 8 px.
static func fine_px(fs: float) -> int:
	return maxi(8, int(fs * 0.8))
