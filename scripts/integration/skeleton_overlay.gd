extends "res://scripts/integration/body_deck.gd"
## THE SKELETON, WITH THE ROOM LEFT IN — `body_deck.gd` minus its background.
##
## THE ONE LINE THAT CHANGED, AND WHY IT WAS THE WHOLE PROBLEM. The deck's
## `_draw` opened with `draw_rect(Rect2(Vector2.ZERO, size), BACK)` — a full-rect
## fill at (0.05, 0.06, 0.07). On a phone with the camera consent switch down
## that fill WAS the feature: a near-black rectangle over the entire glass with
## one grey HUD line on it, which is the owner's black screen, exactly. And even
## with the camera on it was still wrong, because it painted OVER the camera
## picture that the whole point of the screen was to draw a body on top of.
##
## So this subclass exists to delete one rectangle. Everything else — the 35
## bones, the visibility floor, the aspect-preserving mapping, the mirror, the
## staleness clock, the HUD sentence — is inherited unchanged from the deck,
## which is also what keeps `tests/body_deck_smoke.gd` meaningful: the brains are
## still in the file the suite asserts against.
##
## AN OVERLAY IS INPUT-TRANSPARENT. A Control defaults to MOUSE_FILTER_STOP, and
## a full-rect Control that stops input is a screen where nothing below it can be
## pressed — which is how a skeleton ends up eating the control bar's touches.
## Nothing here is pressable, so nothing here takes a press.

## (gd6) false on Live's remote: lines and joints only, no words (owner: no status text).
var hud: bool = true


func _init() -> void:
	name = "SkeletonOverlay"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## (b205a3) disc_r > 0: the body fitted and clipped to the disc (disc_fit.gd, loaded lazily).
const DISC_FIT: String = "res://scripts/integration/disc_fit.gd"
var disc_c: Vector2 = Vector2.ZERO
var disc_r: float = 0.0


func _p(j: int) -> Vector2:
	if disc_r <= 0.0:
		return super(j)
	return load(DISC_FIT).fit_norm(_pose[j * STRIDE], _pose[j * STRIDE + 1], disc_c, disc_r, mirror)


func _draw_body(is_fresh: bool) -> void:
	if disc_r <= 0.0:
		super(is_fresh)
	else:
		load(DISC_FIT).draw_body(self, is_fresh)


## No fill. The camera underneath IS the background, and the HUD line stays
## because a person looking at an empty screen is owed the reason.
func _draw() -> void:
	if _pose.size() == POSE_FLOATS:
		_draw_body(fresh())
	if hud and _font != null:
		draw_string(_font, Vector2(12, 24), hud_line(),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 16, INK)
