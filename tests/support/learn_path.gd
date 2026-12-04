extends RefCounted
## (b205b, mock v7) THE NEW SCREENS' ROADS for the tests: Learn's "+" cell on the ring asks what
## to teach; "sense" asks which; the sense's chip opens its slot; "rules" opens its card. Teach's
## ring cells pick the practice. Each step is a tap the person makes (ring cell or chat chip).


## Learn: "+" -> sense -> `sense` -> rules: the sense card open, as the old sense cell opened it.
static func open_card(m: Object, sense: String, t: int) -> void:
	open_slot(m, sense, t)
	m.face_tap({"do": "learn_run", "id": sense, "how": "rules"}, t)


## Learn: "+" -> sense -> `sense`: the sense's slot open (its chips teach / rules / practise).
static func open_slot(m: Object, sense: String, t: int) -> void:
	m.face_tap({"do": "ring_cell", "id": "+"}, t)
	m.face_tap({"do": "practice_ask", "v": "sense"}, t)
	m.face_tap({"do": "learn_slot", "id": sense}, t)


## Learn: "+" -> move (or pose): a new gesture's rounds begin.
static func new_move(m: Object, t: int, pose: bool = false) -> void:
	m.face_tap({"do": "ring_cell", "id": "+"}, t)
	m.face_tap({"do": "practice_ask", "v": "pose" if pose else "move"}, t)


## Teach: the ring cell of `id` tapped (a vision skill, a recorded skill "skill:<peer>|<name>").
static func teach_cell(m: Object, id: String, t: int) -> Dictionary:
	return m.face_tap({"do": "ring_cell", "id": id}, t)


## The ids of the ring's cells now.
static func ring_ids(m: Object) -> Array:
	return (m.call("ring_cells") as Array).map(func(c): return String(c.id))
