extends Node
## (port batch 5) 07 REFLECT: THE ORACLE — the 64 figures as a group (Q6: a line flipped is one
## generator; the cast's moving lines are the group element that takes "now" to "becomes").
##
## Glue only: every piece it holds is ix64-hexy's, copied verbatim, and wired here the way
## ix64-hexy wires them (scripts/shell/oracle_wiring.gd setup_surface / tick / _on_cast_throw /
## _on_cast_done / _cast_now, verbatim where marked):
##
##   surface   scripts/integration/oracle_surface.gd (with mandala.gd, mandala_words.gd): the
##             original's oracle glass — `now` (the figure thrown, its moving lines marked),
##             the mandala round the creature, `becomes` (the same cast with its moving lines
##             turned over, or `holds`). Up while Reflect is the face in front, laid out on
##             Reflect's disc square (the original laid it out on the safe glass).
##   cast      scripts/integration/oracle_cast.gd: six taps on the creature's disc, three
##             coins each (6/7/8/9), seeded by the synced ms + caster + index, signed with the
##             install's one key (cast_ledger.gd: ledger.gd's signing, verbatim), kept in
##             user://cast.cfg and shown again at the next launch.
##   cards     a tap on `now` / `becomes` opens the original reading card (number, pinyin,
##             name, moving lines); a tap on a need arc / driver dot opens its card.
##
## Input: the original stage ate the whole glass. Here the stage takes no touch of its own;
## a press or release that lands on an oracle target (creature disc, need, driver, a figure,
## an open card) is handed to the original's _stage_input and kept from the cube — unless the
## port's plate has one of its own handles there (rf_cast, rf_pair, rf_today), which keep it.
## Every other touch (the cube's turns, the plate's wheel, the chat) is the port's, as before.
##
## Not carried (oracle_wiring.gd needs the original shell): the floating bar, the inside
## dashboard, the agent's answer seam, the classic/oracle switch (here Reflect is the switch),
## the creature re-centre, and inside_snapshot's six organs — the mandala's arcs are fed the
## port's six need levels (the tick's `needs`, the same six labels); its driver dots read
## hollow. cast.where (no geo organ in the port) is null and clock_offset_ms is 0 (the room
## offset is the chirp clock's, not wired here). The tangle append is not carried: the port's
## tangle is the wallet and keeps entries, not receipts; the cast is still signed and kept.
##
## Proof lines (logcat):
##   hexy proof: oracle_cast throws=<6 values> lines=<6 bits, line 1 first> hexagram=<n>
##               changing=<lines|none> result=<n> signed=<receipt head|unsigned>
##   hexy proof: oracle_reading now=<label> becomes=<label>        (the two slots, after a cast)
##   hexy proof: oracle_card kind=<reading|need|driver> title=<title> note=<note>
##   hexy proof: oracle_pair <peer8> mine=<n pinyin · name> changing=<lines> result=<n pinyin · name>
##               (model/reflect.gd, a pair dial tap: the two phones' figures read by hexagram.gd)

const OracleSurfaceScript = preload("res://scripts/integration/oracle_surface.gd")
const CastScript = preload("res://scripts/integration/oracle_cast.gd")
const CastLedgerScript = preload("res://scripts/integration/cast_ledger.gd")
const IdentityScript = preload("res://scripts/logic/mesh/identity.gd")
const MandalaScript = preload("res://scripts/integration/mandala.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")

const REFLECT_STATE: int = 7
## The port plate's own handles: a touch on one of these stays the plate's.
const PLATE_KEEPS: PackedStringArray = ["rf_cast", "rf_pair", "rf_today"]

## Callables the view hands in: the model, the screen (each may be null).
var model_of: Callable = Callable()
var screen_of: Callable = Callable()

var surface = null
var ledger: Node = null
var _caster := ""
var _fed_at_ms := -1
var _card_seen := {}


func _ready() -> void:
	ledger = CastLedgerScript.new()
	ledger.name = "CastLedger"
	add_child(ledger)
	setup_surface()


## oracle_wiring.setup_surface, verbatim but for the shell's members (m.ledger -> the cast
## ledger, m.tangle -> not carried, m.add_child -> this node) and the bar / dashboard / switch.
func setup_surface() -> void:
	surface = OracleSurfaceScript.new()
	surface.cast.attach(ledger, null)
	surface.cast.throw_made.connect(_on_cast_throw)
	surface.cast.cast_done.connect(_on_cast_done)
	surface.cast.cast_cancelled.connect(func(): print("cast: cancelled"))
	add_child(surface)
	# The stage takes no touch of its own here: _input hands it the ones that are its.
	surface._stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if surface.cast.load_state():
		surface.show_cast(surface.cast.last())
		print("cast: remembered ", CastScript.number_of(surface.cast.last()))
	else:
		surface.show_cast({})


## Reflect is the face in front.
func shown() -> bool:
	var m: Object = model_of.call() if model_of.is_valid() else null
	return m != null and int(m.get("state")) == REFLECT_STATE


func _cube() -> Control:
	var s: Object = screen_of.call() if screen_of.is_valid() else null
	if s == null:
		return null
	var cube: Variant = s.get("cube")
	return cube as Control if cube is Control and (cube as Control).has_method("face_square") else null


## Reflect's disc square in viewport px, or an empty rect when the cube is not up.
func glass_rect() -> Rect2:
	var cube := _cube()
	if cube == null:
		return Rect2()
	var sq: Rect2 = cube.call("face_square", REFLECT_STATE)
	return Rect2(cube.get_global_rect().position + sq.position, sq.size)


func _process(_delta: float) -> void:
	if surface == null:
		return
	var r := glass_rect()
	var up := shown() and r.size.x > 0.0
	if up != surface.up():
		surface.show_surface(up)
		print("oracle: surface is ", "ORACLE" if up else "CLASSIC")
	if not up:
		return
	# oracle_wiring.tick, verbatim but for the floor (no bar on this glass: bar_h 0) and the
	# safe rect (Reflect's square).
	var view: Vector2 = get_viewport().get_visible_rect().size
	surface.fit(view, r, 0.0)
	if _caster == "":
		_caster = IdentityScript.stable_fabric_id()
	surface.cast.caster_id = _caster
	surface.cast.clock_offset_ms = 0.0
	surface.cast.where = null
	surface.cast_tick(Time.get_ticks_msec())
	_feed_the_glass()
	_proof_card()


## oracle_wiring._feed_the_glass, on the mandala's own clock; the snapshot is the port's six
## need levels by the mandala's six names (see the header).
func _feed_the_glass() -> void:
	var now := Time.get_ticks_msec()
	if _fed_at_ms >= 0 and now - _fed_at_ms < MandalaScript.REFRESH_MS:
		return
	_fed_at_ms = now
	surface.show_snapshot({"needs": _needs_now()})


func _needs_now() -> Dictionary:
	var m: Object = model_of.call() if model_of.is_valid() else null
	var out := {}
	if m == null:
		return out
	var tick: Variant = m.get("tick")
	var needs: Variant = (tick as Dictionary).get("needs") if tick is Dictionary else null
	if not (needs is Array) or (needs as Array).size() != MandalaScript.NEEDS.size():
		return out
	for i in MandalaScript.NEEDS.size():
		if needs[i] != null:
			out[String(MandalaScript.NEEDS[i])] = float(needs[i])
	return out


func _input(event: InputEvent) -> void:
	if surface == null or not surface.up():
		return
	if not (event is InputEventScreenTouch or event is InputEventMouseButton):
		return
	# The mouse Godot emulates from a touch is that touch's echo: the original drops it
	# (_touch_phase), and here the cube must not get it either when the touch was the oracle's.
	var echo: bool = event is InputEventMouseButton and Input.is_emulating_mouse_from_touch() \
		and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT
	if not echo and OracleSurfaceScript._touch_phase(event) < 0:
		return
	var at: Vector2 = OracleSurfaceScript._point_of(event)
	if surface.card().is_empty():
		var target := String(surface.hit(at)["target"])
		if not [OracleSurfaceScript.T_HEXY, OracleSurfaceScript.T_NEED,
				OracleSurfaceScript.T_DRIVER, OracleSurfaceScript.T_READING].has(target):
			return
		if PLATE_KEEPS.has(String(_plate_action(at).get("do", ""))):
			return
	if not echo:
		surface._stage_input(event)
	get_viewport().set_input_as_handled()


## What the port's Reflect plate has under `at` (viewport px), or {}.
func _plate_action(at: Vector2) -> Dictionary:
	var cube := _cube()
	if cube == null or not cube.has_method("face_action_at"):
		return {}
	return cube.call("face_action_at", at - cube.get_global_rect().position)


## oracle_wiring._on_cast_throw, verbatim.
func _on_cast_throw(index: int, value: int) -> void:
	var yang := value == CastScript.YOUNG_YANG or value == CastScript.OLD_YANG
	var moving := value == CastScript.OLD_YIN or value == CastScript.OLD_YANG
	print("cast: throw %d = %d %s%s" % [index, value, "yang" if yang else "yin",
		" moving" if moving else ""])


## oracle_wiring._on_cast_done, verbatim, and the proof lines.
func _on_cast_done(record: Dictionary, receipt: Dictionary) -> void:
	var short_id := "unsigned"
	if not receipt.is_empty():
		short_id = surface.cast.last_receipt().substr(0, 8)
	print("cast: done %d -> %d signed %s" % [CastScript.number_of(record),
		CastScript.transformed_of(record), short_id])
	surface.show_cast(record)
	ProofScript.raw(proof_cast(record, short_id))
	ProofScript.raw("oracle_reading now=%s becomes=%s" % [surface._label(OracleSurfaceScript.SLOT_NOW),
		surface._label(OracleSurfaceScript.SLOT_BECOMES)])


static func proof_cast(record: Dictionary, signed: String) -> String:
	var throws: Array = record.get("throws", [])
	var lines := ""
	for b: Variant in CastScript.lines_of(record):
		lines += "1" if bool(b) else "0"
	var changing := PackedStringArray()
	var moving: Array = CastScript.moving_of(record)
	for i in moving.size():
		if bool(moving[i]):
			changing.append(str(i + 1))
	return "oracle_cast throws=%s lines=%s hexagram=%d changing=%s result=%d signed=%s" % [
		",".join(PackedStringArray(throws.map(func(v): return str(int(v))))), lines,
		CastScript.number_of(record), ",".join(changing) if not changing.is_empty() else "none",
		CastScript.transformed_of(record), signed]


func _proof_card() -> void:
	var c: Dictionary = surface.card()
	if c == _card_seen:
		return
	_card_seen = c
	if c.is_empty():
		return
	ProofScript.raw("oracle_card kind=%s title=%s note=%s" % [c.get("kind", ""), c.get("title", ""),
		c.get("note", "")])
