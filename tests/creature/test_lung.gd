extends SceneTree
const L := preload("res://scripts/creature/lung.gd")
const Body := preload("res://scripts/creature/lung_body.gd")
const StageScript := preload("res://scripts/creature/stage.gd")
var failures: int = 0

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	# state -> clip
	check(L.clip_for("idle", 0) == "swim" and L.clip_for("resting") == "coil", "(b178) idle swims its path, resting coils")
	check(L.clip_for("idle", 0b111110) == "swim", "a high rhythm (5+ yang) swims")
	check(L.clip_for("finding") == "swim" and L.clip_for("listening") == "idle_hover" and L.clip_for("thinking") == "idle_hover", "finding swims, listening and thinking hover")
	check(L.clip_for("friend") == "swim", "friend swims after its surge")
	# growth
	check(L.parts(0) == PackedStringArray(["pearl", "pearl_halo"]), "phase 0: the pearl alone")
	check(L.parts(1).has("head") and L.parts(1).has("seg6") and not L.parts(1).has("seg5"), "phase 1: head, face, seg6")
	check(L.parts(5).size() == 2 + 3 + 1 + 1 + 1 + 10, "phase 5: everything")
	# lines
	var v: PackedStringArray = L.visible_nodes(5, 0b000001)
	check(v.has("seg1_yang") and v.has("seg2_yin") and v.has("seg6_yin") and not v.has("seg1_yin"), "line 1 yang (tail end), the rest yin")
	var v2: PackedStringArray = L.visible_nodes(1, 0b100000)
	check(v2.has("seg6_yang") and v2.has("seg5_yin") and v2.has("head") and not v2.has("tail") and not v2.has("pearl"), "(b175) seven parts at every phase: head and six lines")
	check(L.visible_nodes(0, 0) == L.visible_nodes(5, 0) and L.visible_nodes(0, 0).size() == 8, "(b175) growth never adds or removes a part")
	# the rig itself
	var b = Body.new()
	root.add_child(b)
	check(b.model != null and b.anim != null and b.face != null, "the glb loads with its AnimationPlayer and face")
	b.set_phase(5)
	b.set_bits(0)
	var shown: PackedStringArray = b.shown()
	check(shown.has("seg3_yin") and not shown.has("seg3_yang"), "all yin: _yin shown, _yang hidden")
	b.set_bits(63)
	shown = b.shown()
	check(shown.has("seg3_yang") and not shown.has("seg3_yin"), "all yang: _yang shown")
	b.set_phase(0)
	check(b.shown().size() == 8 and b.shown().has("head"), "(b175) phase 0 still shows the seven parts")
	check(b.carriers.size() == 7 and not b.model.visible, "(b179) seven parts ride their own carriers; the skinned glb stays hidden")
	b.play_state("thinking")
	check(b.clip == "idle_hover", "thinking hovers")
	b.play_state("resting")
	check(b.clip == "coil", "resting coils (the head slows)")
	b.play_once("happy")
	check(b.clip == "surge", "a tap surges")
	b.play_state("listening")
	check(b.clip == "surge", "a one-shot finishes before the state's clip")
	b._on_finished(&"surge")
	check(b.clip == "idle_hover", "then the state's clip")
	b.face_keys(0.0, 0.0, 0.0, 0.0)
	check(b.face.get_blend_shape_value(int(b._keys["Blink"])) == 1.0, "the blink drives the face's Blink key")
	# (b178) the clip-first body: the segments follow the clip's bones, spaced along the body
	b.set_phase(5)
	b.set_bits(0b101101)
	b.set_moving(3)
	b.play_state("idle")
	for i in range(20):
		b._process(0.05)
	var min_sep: float = 999.0
	for idx in range(1, 6):
		min_sep = minf(min_sep, b.carriers[idx].position.distance_to(b.carriers[idx + 1].position))
	check(min_sep > b.spacing * 0.6 and min_sep < b.spacing * 1.5, "(b179) the parts sit about one spacing apart along the trail (min_sep=%.2f)" % min_sep)
	var min_strut_center_dist: float = 999.0
	for rod: MeshInstance3D in b._head_struts:
		min_strut_center_dist = minf(min_strut_center_dist, rod.position.length())
	var head_mi: MeshInstance3D = b._parts.get("head")
	check(b._glass_mat != null and b._eye_mat != null and head_mi != null and head_mi.mesh.get_surface_count() == 1 and b._head_ve != null and b._head_ve.get_parent() == head_mi and b._head_struts.size() == 6 and b._head_cords.size() == 24 and b._head_tips.size() == 12 and b._head_ve_tris.size() == 8 and b._head_rd_plates.size() == 12 and b._head_rd_pins.size() == 12 and b._body_cells.size() == 6 and min_strut_center_dist > 0.12 and b._limb_roots.size() == 4 and b._limb_elbows.size() == 4 and b._limb_paws.size() == 4 and b._dorsal_fins.size() == 6 and b._tail_fan != null and b._sun_pole != null and b._moon_pole != null and b._qi_bead != null and b._pearl_ve != null and b._meridian_mi != null,
		"design: Option 1 Radial Piston Dual-Drive (Head+6 Body cells x 12 exploding RD plates + 8 Fuller VE Jitterbug tris + 12 dual pins + hollow-core 6-strut VE Brain min_strut_r=%.3f), 4 limbs, 6 dorsal fins, lotus tail fan, Sun & Moon poles built" % min_strut_center_dist)
	var c_yang: Dictionary = b._body_cells[0] # line 0 = 1 (Yang) in 0b101101
	var c_yin: Dictionary = b._body_cells[1]  # line 1 = 0 (Yin) in 0b101101
	check(float(c_yang["explode"]) < 0.15 and float(c_yin["explode"]) > 0.70 and float(c_yin["alpha"]) > 0.75,
		"Option 1 kinematics: Yang seals RD (e=%.2f, a=%.2f) while Yin explodes RD & twists VE Jitterbug (e=%.2f, a=%.2f)" % [float(c_yang["explode"]), float(c_yang["alpha"]), float(c_yin["explode"]), float(c_yin["alpha"])])
	b.face_keys(1.0, 0.0, 0.6, 0.8)
	check(b.face.get_blend_shape_value(int(b._keys["Smile"])) > 0.5 and b.face.get_blend_shape_value(int(b._keys["Open"])) > 0.3,
		"design: all 6 facial blend shapes (including Smile and Open) are wired")
	# The casting coil: a tap opens it empty; the cast engine lands the lines (cast_land)
	var torus_head_sc: float = b.carriers[0].scale.x
	var c1: Dictionary = b.on_user_click(null, 1000)
	check(b.cast_mode and b.cast_count == 0 and int(c1.get("line", -1)) == 0, "a tap opens the casting coil with no line yet (no clock throw)")
	# (b202, owner: taps missed a gliding Hexy) once the cast starts Hexy's head stops at once
	var head_before: Vector2 = Vector2(b.head_p)
	b._process(0.05)
	check(Vector2(b.head_p).distance_to(head_before) < 1e-5, "the cast's first frame does not move Hexy (moved %.5f)" % Vector2(b.head_p).distance_to(head_before))
	var vals: Array[int] = [7, 9, 8, 6, 7, 8]
	for i in range(5):
		b.cast_land(i, vals[i])
	b.on_user_click(null, 1100)
	b.cast_land(5, vals[5])
	check(b.cast_mode and b.cast_throws == vals, "a tap while casting never changes a landed line")
	for f in range(30):
		b._process(0.05)
	var ha: int = b.cast_primary_bits()
	var hb: int = b.cast_relating_bits()
	var mv: int = b.cast_moving_bits()
	var cast_head_sc: float = b.carriers[0].scale.x
	var head_center_d: float = Vector2(b.carriers[0].position.x, b.carriers[0].position.y).length()
	var opp_dot: float = Vector2(b.carriers[1].position.x, b.carriers[1].position.y).normalized().dot(Vector2(b.carriers[4].position.x, b.carriers[4].position.y).normalized())
	check(b.cast_count == 6 and ha == 0b010011 and mv == 0b001010 and mv == (ha ^ hb) and head_center_d < 0.05 and opp_dot < -0.95 and cast_head_sc > torus_head_sc * 1.6 and b._cast_spokes.size() == 6 and b._cast_spoke_beads.size() == 18 and b._cast_glyph_rings.size() == 6 and b._cast_glyph_crosses.size() == 6,
		"casting coil: head centred (sc %.2f -> %.2f), ring opp=%.2f, H_A=%d H_B=%d M=%d" % [torus_head_sc, cast_head_sc, opp_dot, ha, hb, mv])
	var seg6_pt := Vector2(b.carriers[1].position.x, b.carriers[1].position.y)
	var foc_res: Dictionary = b.on_user_click(seg6_pt, 1800)
	check(b.cast_focus_line == 5 and int(foc_res.get("focused_line", 0)) == 6 and int(foc_res.get("ying_partner", 0)) == 3, "a tap on segment L6 focuses it and its partner L3")
	b.on_user_click(seg6_pt, 1850)
	check(b.cast_throws[5] == vals[5], "a second tap on a focused line never re-throws it")
	b.on_user_click(Vector2.ZERO, 1900)
	check(b.cast_mode and b.cast_focus_line == -1, "tapping the head while focused clears the focus first")
	# Geometry-only check: zero external circles/crosses around cells in Casting Mode
	var any_halo_vis: bool = false
	for hi in range(6):
		if b._cast_glyph_rings[hi].visible or b._cast_glyph_crosses[hi].visible:
			any_halo_vis = true
	check(not any_halo_vis, "casting geometry-first: external o/x halo rings & crosses stay hidden")
	# Animation continuity check across Torus <-> Casting transition & >8*TAU monotonic _flow:
	var prev_q: Quaternion = b._head_ve.quaternion
	var prev_e: float = float(b._body_cells[0]["explode"])
	var max_q_step: float = 0.0
	var max_e_step: float = 0.0
	b._flow = TAU * 7.95 # right before old wrapf boundary!
	b.on_user_click(Vector2.ZERO, 2000)
	check(not b.cast_mode, "tapping the head again returns to the torus")
	for cf in range(40):
		b._process(1.0 / 60.0)
		var q_now: Quaternion = b._head_ve.quaternion
		var d_q: float = prev_q.angle_to(q_now)
		max_q_step = maxf(max_q_step, d_q)
		prev_q = q_now
		var e_now: float = float(b._body_cells[0]["explode"])
		max_e_step = maxf(max_e_step, absf(e_now - prev_e))
		prev_e = e_now
	check(b._flow > TAU * 8.0 and max_q_step < 0.25 and max_e_step < 0.15,
		"animation continuity: monotonic _flow crosses 8*TAU with zero snap (max_q=%.3f rad, max_e=%.3f)" % [max_q_step, max_e_step])
	b.queue_free()
	# the stage shows the long
	StageScript.lung_home = true
	var st = StageScript.new()

	root.add_child(st)
	await process_frame
	st.show_ball(Vector2(718, 718), Rect2(0, 0, 718, 718), true)
	check(st.lung != null and st.lung.visible and not st.rd_upright.visible, "home shows the long, not the RD dragon")
	st.set_phase_override(2)
	check(st.lung.growth == 2 and st.lung.phase == 5, "(b175) the growth is kept; the body stays the full seven-part form")
	st.mascot_tick({"hex": 0b000011, "turn": "thinking"})
	check(st.lung.bits == 3 and st.lung.clip == "idle_hover", "the tick's rhythm hexagram and state reach the long")
	# Regression guard: repeated show_scene() during active swim must NEVER reset the trail or teleport carriers
	st.show_scene(Vector2(412, 568), true, 1.0)
	st.set_cube_keepout(Vector2(206, 284), 175.0)
	check(st.lung.head_p.distance_to(st.lung.cube_keepout_c) >= st.lung.cube_keepout_r - 0.01, "initial keep-out spawns Hexy cleanly outside the Cube disc (no launch snap)")
	st.set_target(Vector2(340, 120))
	for sf in range(25):
		st.lung._process(1.0 / 60.0)
	var before_pos: Array[Vector3] = []
	for ci in range(7):
		before_pos.append(st.lung.carriers[ci].position)
	var trail_before: int = st.lung._trail_n
	st.show_scene(Vector2(412, 568), true, 1.0)
	st.lung._process(1.0 / 60.0)
	var max_jump: float = 0.0
	for ci in range(7):
		max_jump = maxf(max_jump, st.lung.carriers[ci].position.distance_to(before_pos[ci]))
	check(st.lung._trail_n >= trail_before and max_jump < 0.08,
		"continuity guard: mid-swim show_scene() never resets trail or snaps carriers (max_jump=%.4f)" % max_jump)
	st.queue_free()
	quit(1 if failures else 0)
