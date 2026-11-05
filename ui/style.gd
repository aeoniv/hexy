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


## One of the three stops at opacity `a`.
static func a(c: Color, alpha: float) -> Color:
	return Color(c, c.a * alpha)


## The disc's radius in px for a field of `field` px at `u` px per dp.
static func disc_radius(field: Vector2, u: float) -> float:
	return maxf(0.0, minf(field.x, field.y) / 2.0 - DISC_MARGIN * u)


## A type size in px.
static func type_px(size_dp: int, u: float) -> int:
	return maxi(1, int(round(float(size_dp) * u)))
