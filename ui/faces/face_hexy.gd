extends "res://ui/face.gd"
## 01 Hexy (extras.ts FACES.core), the flat .core-wrap content over the 3D
## core: without the brain pack, .fc-empty.core-empty: "no brain yet —
## download the pack" and the Download pack button (data-do download; the
## backend says why it cannot). Under it, small, what the ring holds about
## the creature: which needs are fed (else "unfed since launch"), the acts
## the body add-on is holding toward a receipt ("walk 120s of 600 → body"),
## and the receipts so far. The tensegrity itself is drawn by
## ui/cube_view.gd in 3D. A tap elsewhere on it raises today's ask.


func build(v: Dictionary) -> void:
	if bool(v.get("absent", false)):
		missing(String(v["line"]), String(v["button"]), {"do": "download", "pack": "brain"})
	var notes: PackedStringArray = v.get("notes", PackedStringArray())
	var fs: int = fpx(9)
	var lh: float = Kit.font().get_height(fs)
	var y: float = size.y - notes.size() * lh
	for n in notes:
		text(Rect2(Vector2(0, y), Vector2(size.x, 0)), n, fs, Kit.GOLD if n.begins_with("unfed") else Kit.MUTED, true, 1)
		y += lh
