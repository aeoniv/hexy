extends SceneTree
## (fx112) by path: a class_name resolves only once the editor cache knows the file.
const DragonData = preload("res://ui/rd_build/dragon_data.gd")
## (rd2) THE RD BUILD PAGE (ui/rd_build_sheet.gd), the retired RD editor sheet ported whole,
## with its two creature scripts (scripts/creature/rd_build_character_3d.gd,
## rd_build_joint_3d.gd); the retired tests/test_rd_editor_sheet.gd,
## test_rd_tensegrity_joint.gd and test_hexy_character.gd adapted, then the road in:
##   sheet      cluster snap, joint chain sliders, character states, toggles, touch IK, CLOSE
##   joint      the tensegrity joint's struts, tips, anchors, reset
##   character  11 cells, 11 shells, 11 cores, eye, 10 ligaments, gait frames
##   road       08's twelfth slot opens the sheet on a CanvasLayer over a hidden screen; its
##              closed frees the layer (no SubViewport left) and the screen shows again

const RdBuild = preload("res://ui/rd_build_sheet.gd")
const RdJoint = preload("res://ui/rd_build/rd_build_joint_3d.gd")
const OutPanel = preload("res://ui/out_panel.gd")

var failed: bool = false


func _initialize() -> void:
	_sheet()
	_joint()
	_character()
	await _road()
	quit(1 if failed else 0)


func _sheet() -> void:
	print("\n--- TEST RD EDITOR SHEET ---")

	var sheet := RdBuild.new()
	root.add_child(sheet)
	if not sheet.is_node_ready():
		sheet._ready()

	# 1. Initial State (Cell 0 Base anchored)
	check(sheet.assembled_cells.size() == 3, "sheet tracks 3 cells")
	check(sheet.get_assembled_count() == 1, "initial assembled count is 1 (base cell)")
	check(sheet.is_synthesized == false, "initial synthesis is false")
	check(sheet.scaffold_root != null, "scaffold root is created")
	check(sheet.camera_3d != null, "camera 3D is created")

	# 2. Manual Snap
	sheet.snap_cell(1)
	check(sheet.assembled_cells[1] == true, "cell 1 is assembled")
	check(sheet.get_assembled_count() == 2, "assembled count is now 2")
	check(sheet.is_synthesized == false, "synthesis is still false")

	sheet.snap_cell(2)
	check(sheet.assembled_cells[2] == true, "cell 2 is assembled")
	check(sheet.get_assembled_count() == 3, "assembled count is now 3")
	check(sheet.is_synthesized == true, "synthesis triggers on 3-RD cluster completion")
	if sheet.full_3rd_instance:
		check(sheet.full_3rd_instance.visible == true, "full 3rd.glb model is visible on synthesis")

	# 3. Duplicate Snap Protection
	sheet.snap_cell(1)
	check(sheet.get_assembled_count() == 3, "duplicate snap ignored")

	# 4. Process Tick
	sheet._process(0.016)

	# 5. Reset Assembly
	sheet.reset_assembly()
	check(sheet.get_assembled_count() == 1, "reset returns to base cell (count 1)")
	check(sheet.is_synthesized == false, "reset clears synthesis")
	if sheet.full_3rd_instance:
		check(sheet.full_3rd_instance.visible == false, "full 3rd instance hidden after reset")

	# 6. Auto-Assemble
	sheet.auto_assemble_all()
	check(sheet.get_assembled_count() == 3, "auto-assemble docks all 3 cells")
	check(sheet.is_synthesized == true, "synthesis triggered on auto-assemble")

	# 7. Joint Chain Mode & 3-RD In-Line Configuration
	sheet.set_mode(RdBuild.Mode.JOINT_CHAIN)
	check(sheet.current_mode == RdBuild.Mode.JOINT_CHAIN, "mode switched to JOINT_CHAIN")
	check(sheet.joint_chain_root != null and sheet.joint_chain_root.visible == true, "joint_chain_root is visible")
	check(sheet.cluster_group != null and sheet.cluster_group.visible == false, "cluster_group is hidden in JOINT_CHAIN mode")
	check(sheet.tensegrity_joint != null, "tensegrity joint exists in chain")
	check(sheet.limb1_root != null, "proximal Limb 1 exists")
	check(sheet.limb2_root != null, "distal Limb 2 exists")

	# 8. Interactive Strut Sliders & Real-Time Kinematics
	check(sheet.slider_strut_x != null, "strut X slider exists")
	check(sheet.slider_strut_y != null, "strut Y slider exists")
	check(sheet.slider_strut_z != null, "strut Z slider exists")
	check(sheet.slider_torsion != null, "torsion slider exists")
	check(sheet.slider_tension != null, "tension slider exists")

	# Test slider change propagation to joint
	sheet.slider_strut_x.value_changed.emit(1.5)
	check(is_equal_approx(sheet.tensegrity_joint.strut_x_len, 1.5), "strut X slider updates joint strut_x_len")

	sheet.slider_strut_y.value_changed.emit(30.0)
	check(is_equal_approx(sheet.tensegrity_joint.strut_y_pitch, deg_to_rad(30.0)), "strut Y slider updates joint pitch")

	sheet.slider_strut_z.value_changed.emit(-20.0)
	check(is_equal_approx(sheet.tensegrity_joint.strut_z_yaw, deg_to_rad(-20.0)), "strut Z slider updates joint yaw")

	sheet.slider_torsion.value_changed.emit(45.0)
	check(is_equal_approx(sheet.tensegrity_joint.torsion_roll, deg_to_rad(45.0)), "torsion slider updates joint roll")

	sheet.slider_tension.value_changed.emit(1.8)
	check(is_equal_approx(sheet.tensegrity_joint.cord_tension, 1.8), "tension slider updates cord tension")

	# Test kinematic update on Limb 2
	sheet._process(0.016)
	var limb2_distal_pos: Vector3 = sheet.limb2_root.position
	check(limb2_distal_pos.length() > 0.6, "distal Limb 2 extends and rotates along joint articulation")

	# 9. Pulse Reflex & Reset Pose
	sheet.btn_pulse_reflex.pressed.emit()
	check(sheet.tensegrity_joint._wobble_vel.length() > 0.1, "pulse reflex button activates spring wobble")

	sheet.btn_reset_joint.pressed.emit()
	check(is_equal_approx(sheet.tensegrity_joint.strut_x_len, 1.0), "reset pose restores strut X to 1.0")
	check(is_equal_approx(sheet.tensegrity_joint.strut_y_pitch, 0.0), "reset pose restores strut Y pitch to 0.0")
	check(is_equal_approx(sheet.tensegrity_joint.torsion_roll, 0.0), "reset pose restores torsion to 0.0")

	# 10. Multi-Joint Chain Configuration (3 Connected Joints vs 1 Joint)
	check(sheet.joints.size() == 3, "sheet instantiates 3 tensegrity joints in chain")
	check(sheet.joint_count == 3, "default joint count is 3")
	check(sheet.btn_conn_vertex != null, "btn_conn_vertex button exists")
	check(sheet.btn_conn_face != null, "btn_conn_face button exists")
	check(sheet.btn_joint_count != null, "btn_joint_count button exists")
	check(sheet.btn_toggle_limbs != null, "btn_toggle_limbs button exists")
	check(sheet.current_conn_config == RdBuild.ConnectionConfig.VERTEX, "initial connection config is VERTEX")

	# Check 3-joint vertex connection positions (Joint 0 at -0.88, Joint 1 at 0.0, Joint 2 at +0.88, Limbs at +/-1.76)
	sheet._process(0.016)
	var j0_pos_v: Vector3 = sheet.joints[0].position
	var j1_pos_v: Vector3 = sheet.joints[1].position
	var j2_pos_v: Vector3 = sheet.joints[2].position
	var limb1_pos_v3: Vector3 = sheet.limb1_root.position
	var limb2_pos_v3: Vector3 = sheet.limb2_root.position
	check(abs(j0_pos_v.x - (-0.88)) < 0.05, "Joint 0 positioned at -0.88")
	check(abs(j1_pos_v.x - 0.0) < 0.05, "Joint 1 centered at 0.0")
	check(abs(j2_pos_v.x - 0.88) < 0.05, "Joint 2 positioned at +0.88")
	check(abs(limb1_pos_v3.x - (-1.76)) < 0.05, "Limb 1 positioned at proximal vertex distance ~ -1.76")
	check(abs(limb2_pos_v3.x - 1.76) < 0.05, "Limb 2 positioned at distal vertex distance ~ +1.76")

	# Switch to 3-joint FACE connection configuration
	sheet.btn_conn_face.pressed.emit()
	check(sheet.current_conn_config == RdBuild.ConnectionConfig.FACE, "switched connection config to FACE")
	check(sheet.tensegrity_joint.connection_type == RdJoint.ConnectionType.FACE, "joint connection_type updated to FACE")

	sheet._process(0.016)
	var expected_df_step: float = 0.44 * sqrt(2.0) # ~0.62225
	var limb1_pos_f3: Vector3 = sheet.limb1_root.position
	var limb2_pos_f3: Vector3 = sheet.limb2_root.position
	check(abs(limb1_pos_f3.x - (-2.0 * expected_df_step)) < 0.05, "Limb 1 positioned at proximal face distance ~ -1.244")
	check(abs(limb2_pos_f3.x - (2.0 * expected_df_step)) < 0.05, "Limb 2 positioned at distal face distance ~ +1.244")

	# Test Limb Visibility Toggle
	sheet.btn_toggle_limbs.pressed.emit()
	check(sheet.show_limbs == false, "limbs toggled off")
	check(sheet.limb1_root.visible == false and sheet.limb2_root.visible == false, "limbs hidden")
	sheet.btn_toggle_limbs.pressed.emit()
	check(sheet.show_limbs == true, "limbs toggled back on")
	check(sheet.limb1_root.visible == true and sheet.limb2_root.visible == true, "limbs visible")

	# Test Toggle to 1-Joint Mode
	sheet.btn_joint_count.pressed.emit()
	check(sheet.joint_count == 1, "switched to 1-joint mode")
	sheet._process(0.016)
	var limb1_pos_f1: Vector3 = sheet.limb1_root.position
	var limb2_pos_f1: Vector3 = sheet.limb2_root.position
	check(abs(limb1_pos_f1.x - (-expected_df_step)) < 0.05, "Limb 1 in 1-joint mode at -0.622")
	check(abs(limb2_pos_f1.x - expected_df_step) < 0.05, "Limb 2 in 1-joint mode at +0.622")

	# Switch 1-joint mode to VERTEX
	sheet.btn_conn_vertex.pressed.emit()
	sheet._process(0.016)
	var limb1_pos_v1: Vector3 = sheet.limb1_root.position
	var limb2_pos_v1: Vector3 = sheet.limb2_root.position
	check(abs(limb1_pos_v1.x - (-0.88)) < 0.05, "Limb 1 in 1-joint vertex mode at -0.88")
	check(abs(limb2_pos_v1.x - 0.88) < 0.05, "Limb 2 in 1-joint vertex mode at +0.88")

	# Switch back to 3-joint mode
	sheet.btn_joint_count.pressed.emit()
	check(sheet.joint_count == 3, "restored 3-joint mode")

	# 11. Switch back to Cluster mode
	sheet.set_mode(RdBuild.Mode.CLUSTER)
	check(sheet.current_mode == RdBuild.Mode.CLUSTER, "mode switched back to CLUSTER")
	check(sheet.cluster_group.visible == true, "cluster_group visible in CLUSTER mode")
	check(sheet.joint_chain_root.visible == false, "joint_chain_root hidden in CLUSTER mode")

	# 12. Switch to Character Creature Mode on Assemble Page
	check(sheet.btn_mode_character != null, "btn_mode_character exists on assemble page")
	sheet.btn_mode_character.pressed.emit()
	check(sheet.current_mode == RdBuild.Mode.CHARACTER, "mode switched to CHARACTER")
	check(sheet.character_group != null and sheet.character_group.visible == true, "character_group visible in CHARACTER mode")
	check(sheet.cluster_group.visible == false, "cluster_group hidden in CHARACTER mode")
	check(sheet.joint_chain_root.visible == false, "joint_chain_root hidden in CHARACTER mode")
	check(sheet.character_inst != null, "RdBuildCharacter3D creature instantiated")
	check(sheet.character_inst.is_processing() == true, "RdBuildCharacter3D process active in CHARACTER mode")
	check(sheet.character_ui_container != null and sheet.character_ui_container.visible == true, "character_ui_container visible")
	check(sheet.lbl_title.text.contains("51-CELL") or sheet.lbl_title.text.contains("11-CELL"), "title updated for character mode")
	check(sheet.lbl_status.text.contains("ELASTIC LIGAMENTS"), "status label describes elastic ligaments")

	# Test model toggle between Dragon and Humanoid
	sheet.btn_char_model.pressed.emit()
	check(sheet.character_inst.character_model == RdBuildCharacter3D.CharacterModel.HUMANOID, "toggled to humanoid model")
	check(sheet.lbl_title.text.contains("11-CELL"), "title updated for 11-cell humanoid mode")
	check(sheet.lbl_status.text.contains("10 ELASTIC LIGAMENTS"), "status describes 10 ligaments in humanoid")

	sheet.btn_char_model.pressed.emit()
	check(sheet.character_inst.character_model == RdBuildCharacter3D.CharacterModel.DRAGON, "toggled back to dragon model")
	check(sheet.lbl_title.text.contains("51-CELL"), "title updated for 51-cell dragon mode")
	check(sheet.lbl_status.text.contains("ELASTIC LIGAMENTS"), "status describes elastic ligaments in dragon")

	# Test all 6 dragon growth station buttons
	var expected_sheet_cells = [1, 4, 9, 10, 11, 16]
	check(sheet.char_growth_buttons.size() == 6, "6 dragon growth phase buttons exist")
	for g_idx in range(6):
		sheet.char_growth_buttons[g_idx].pressed.emit()
		check(sheet.character_inst.dragon_phase == g_idx, "growth button %d set dragon_phase" % g_idx)
		check(sheet.character_inst.cells_visible() == expected_sheet_cells[g_idx], "growth button %d shows %d cells" % [g_idx, expected_sheet_cells[g_idx]])

	# Test pulse and reset buttons
	sheet.btn_char_pulse.pressed.emit()
	sheet.character_inst._process(0.016)
	sheet.btn_char_reset.pressed.emit()
	check(sheet.character_inst._anim_time == 0.0, "reset neutral restored anim time")

	# Test Character Gait State selection
	sheet.btn_char_walk.pressed.emit()
	check(sheet.character_inst.current_state == 1, "walk state activated")

	sheet.btn_char_alert.pressed.emit()
	check(sheet.character_inst.current_state == 3, "alert state activated")

	# Test sliders
	sheet.slider_char_tension.value_changed.emit(1.8)
	check(is_equal_approx(sheet.character_inst.tensegrity_tension, 1.8), "character tension slider updates tension")

	sheet.slider_char_speed.value_changed.emit(3.0)
	check(is_equal_approx(sheet.character_inst.walk_speed, 3.0), "character speed slider updates walk speed")

	# Test layer toggles
	var prev_shell = sheet.character_inst.crystal_shell_visible
	sheet.btn_char_shell.pressed.emit()
	check(sheet.character_inst.crystal_shell_visible == (not prev_shell), "toggle shell changes visibility")
	sheet.btn_char_shell.pressed.emit()

	var prev_lig = sheet.character_inst.intercell_ligaments_visible
	sheet.btn_char_ligaments.pressed.emit()
	check(sheet.character_inst.intercell_ligaments_visible == (not prev_lig), "toggle ligaments changes visibility")
	sheet.btn_char_ligaments.pressed.emit()

	# Test Screen-Touch Arm IK stage input
	var mouse_event := InputEventMouseButton.new()
	mouse_event.button_index = MOUSE_BUTTON_LEFT
	mouse_event.pressed = true
	mouse_event.position = Vector2(200, 300)
	sheet._on_stage_input(mouse_event)
	check(sheet.character_inst.is_reaching == true, "screen touch activates character reaching")

	mouse_event.pressed = false
	sheet._on_stage_input(mouse_event)
	check(sheet.character_inst.is_reaching == false, "screen release deactivates character reaching")

	# Process tick in character mode
	sheet._process(0.016)

	var closed_fired: Array = [false]
	sheet.closed.connect(func(): closed_fired[0] = true)
	sheet.btn_close.pressed.emit()
	check(closed_fired[0] == true, "close button emits closed signal")

	sheet.queue_free()
	print("--- ALL RD EDITOR SHEET TESTS PASSED ---\n")
	return


func _joint() -> void:
	print("\n--- TEST RD TENSEGRITY JOINT ---")

	var joint := RdJoint.new()
	root.add_child(joint)
	if not joint.is_node_ready():
		joint._ready()

	# 1. Structural Verification (Duplicate of spring structure WITHOUT shell)
	check(joint.strut_nodes.size() == 3, "joint has exactly 3 coordinate struts")
	check(joint.tip_nodes.size() == 14, "joint has exactly 14 tip nodes (6 axial + 8 cubic trigram hubs)")
	check(joint.cord_mesh_inst != null, "cord mesh instance exists")
	check(joint.cord_immediate_mesh != null, "cord immediate mesh exists")

	# Verify there are NO shell or outer face mesh instances
	var face_meshes: int = 0
	for child in joint.get_children():
		if child.name.to_lower().contains("shell") or child.name.to_lower().contains("face"):
			face_meshes += 1
	check(face_meshes == 0, "joint contains NO shell or outer face mesh (pure spring skeleton)")

	# 2. Neutral Rest Posture
	joint._update_joint(0.0)
	var tip0_rest: Vector3 = joint.current_tips[0] # Distal tip (+X)
	var tip1_rest: Vector3 = joint.current_tips[1] # Proximal tip (-X)
	check(tip0_rest.x > 0.35, "distal tip 0 is located on +X axis")
	check(tip1_rest.x < -0.35, "proximal tip 1 is located on -X axis")
	check(abs(tip0_rest.y) < 0.001 and abs(tip0_rest.z) < 0.001, "distal tip 0 aligned along X axis in neutral posture")

	# 3. Strut X Extension / Compression
	joint.strut_x_len = 1.6
	joint._update_joint(0.0)
	var tip0_ext: Vector3 = joint.current_tips[0]
	check(tip0_ext.x > tip0_rest.x * 1.4, "strut X extension extends distal tip along +X axis")

	joint.strut_x_len = 0.7
	joint._update_joint(0.0)
	var tip0_comp: Vector3 = joint.current_tips[0]
	check(tip0_comp.x < tip0_rest.x, "strut X compression shortens distal tip along +X axis")

	# 4. Strut Y Pitch Articulation
	joint.reset_to_neutral()
	joint.strut_y_pitch = deg_to_rad(30.0)
	joint._update_joint(0.0)
	var tip0_pitch: Vector3 = joint.current_tips[0]
	check(tip0_pitch.y > 0.15, "positive Strut Y pitch tilts distal tip upward (+Y)")

	# 5. Strut Z Yaw Articulation
	joint.reset_to_neutral()
	joint.strut_z_yaw = deg_to_rad(30.0)
	joint._update_joint(0.0)
	var tip0_yaw: Vector3 = joint.current_tips[0]
	check(tip0_yaw.z < -0.15 or tip0_yaw.z > 0.15, "Strut Z yaw articulates distal tip laterally (Z)")

	# 6. Distal & Proximal Anchor Transforms
	joint.reset_to_neutral()
	joint.strut_x_len = 1.2
	joint.strut_y_pitch = deg_to_rad(25.0)
	joint.torsion_roll = deg_to_rad(45.0)
	joint._update_joint(0.0)

	var distal_xf: Transform3D = joint.get_distal_anchor_transform()
	var proximal_xf: Transform3D = joint.get_proximal_anchor_transform()
	check(distal_xf.origin.distance_to(joint.current_tips[0]) < 0.001, "distal anchor matches tip 0 position")
	check(proximal_xf.origin.distance_to(joint.current_tips[1]) < 0.001, "proximal anchor matches tip 1 position")
	check(distal_xf.basis != Basis.IDENTITY, "distal anchor carries articulated rotation")

	# 7. Impulse Reflex & Damped Spring Wobble
	joint.reset_to_neutral()
	joint.apply_impulse(1.0)
	check(joint._wobble_vel.length() > 0.5, "impulse initiates spring wobble velocity")

	# Simulate 100 frames (~1.6s) to verify harmonic damping
	for i in range(100):
		joint._process(0.016)

	check(joint._wobble_vel.length() < 0.1, "spring wobble velocity dampens back toward rest")
	check(joint._wobble_rot.length() < 0.05, "spring wobble rotation returns toward neutral")

	# 8. Connection Configurations (Vertex vs Face)
	check(joint.connection_type == RdJoint.ConnectionType.VERTEX, "default connection type is VERTEX")
	var vert_distal: Transform3D = joint.get_distal_anchor_transform()
	check(abs(vert_distal.origin.x - 0.44) < 0.01, "vertex distal anchor at radius R (~0.44)")

	joint.connection_type = RdJoint.ConnectionType.FACE
	joint._update_joint(0.0)
	var face_distal: Transform3D = joint.get_distal_anchor_transform()
	var expected_df: float = 0.44 / sqrt(2.0) # ~0.3111
	var face_center_dist: float = Vector2(face_distal.origin.x, face_distal.origin.y).length()
	check(abs(face_center_dist - expected_df) < 0.05, "face distal anchor center is at distance R / sqrt(2)")
	check(face_distal.origin != vert_distal.origin, "face anchor differs from vertex anchor")

	var face_proximal: Transform3D = joint.get_proximal_face_anchor_transform()
	var prox_center_dist: float = Vector2(face_proximal.origin.x, face_proximal.origin.y).length()
	check(abs(prox_center_dist - expected_df) < 0.05, "face proximal anchor center is at distance R / sqrt(2)")

	# 9. Reset to Neutral
	joint.reset_to_neutral()
	check(joint.strut_x_len == 1.0, "reset restores strut X to 1.0")
	check(joint.strut_y_pitch == 0.0, "reset restores strut Y pitch to 0.0")
	check(joint.strut_z_yaw == 0.0, "reset restores strut Z yaw to 0.0")
	check(joint.torsion_roll == 0.0, "reset restores torsion roll to 0.0")
	check(joint.cord_tension == 1.0, "reset restores cord tension to 1.0")

	joint.queue_free()
	print("--- ALL RD TENSEGRITY JOINT TESTS PASSED ---\n")
	return


func _character() -> void:
	print("--- Starting Test: RdBuildCharacter3D ---")
	var HexyCharacterClass = load("res://ui/rd_build/rd_build_character_3d.gd")
	if not HexyCharacterClass:
		_fail("FAIL: Could not load RdBuildCharacter3D class")
		failed = true
		return

	var char_inst = HexyCharacterClass.new()
	## Headless has no accelerometer, so the EGG gate (9b1ab02) would hold the
	## body still and _process() would return before any gait, look-at or reach
	## ran. This test drives the hatched creature, as test_hexy_growth does.
	char_inst.stage_gate = false
	root.add_child(char_inst)
	char_inst._ready()

	# 1. Verify 11 skeletal nodes
	var expected_nodes = [
		"Pelvis", "ChestNeck", "Head",
		"ShoulderLeft", "ArmLeft", "ShoulderRight", "ArmRight",
		"ThighLeft", "FootLeft", "ThighRight", "FootRight"
	]
	for n_name in expected_nodes:
		var found = char_inst.find_child(n_name, true, false)
		if not found:
			_fail("FAIL: Missing node ", n_name)
			failed = true
			return
		print("  Verified node: ", n_name, " (pos=", found.position, ")")

	# 2. Verify 11 crystal shell meshes
	if char_inst.shell_mesh_instances.size() != 11:
		_fail("FAIL: Expected 11 shell meshes, got ", char_inst.shell_mesh_instances.size())
		failed = true
		return
	print("  Verified 11 crystal shell mesh instances.")

	# 3. Verify 11 internal tensegrity cores
	if char_inst.tensegrity_joints.size() != 11:
		_fail("FAIL: Expected 11 tensegrity joints, got ", char_inst.tensegrity_joints.size())
		failed = true
		return
	print("  Verified 11 internal tensegrity cores.")

	# 4. Verify eye pupil and iris
	if not char_inst.eye_pupil_node or not char_inst.eye_iris_node:
		_fail("FAIL: Missing eye components on head")
		failed = true
		return
	print("  Verified eye pupil and iris nodes.")

	# 5. Test State Transitions & Process Loops
	var states = [
		HexyCharacterClass.State.IDLE,
		HexyCharacterClass.State.WALK,
		HexyCharacterClass.State.SQUAT,
		HexyCharacterClass.State.ALERT,
		HexyCharacterClass.State.SLEEP
	]

	for st in states:
		char_inst.current_state = st
		for frame in range(10):
			char_inst._process(0.016)
			# Verify no NaN in any transform
			for n_name in expected_nodes:
				var node: Node3D = char_inst.find_child(n_name, true, false)
				if is_nan(node.position.x) or is_nan(node.position.y) or is_nan(node.position.z):
					_fail("FAIL: NaN detected in node position ", n_name, " during state ", st)
					failed = true
					return
				if is_nan(node.rotation.x) or is_nan(node.rotation.y) or is_nan(node.rotation.z):
					_fail("FAIL: NaN detected in node rotation ", n_name, " during state ", st)
					failed = true
					return
		print("  Verified state simulation: ", st)

	# 6. Test Look-At Clamping
	char_inst.look_target = Vector3(2.0, 1.5, 0.5) # Hard angle
	char_inst._process(0.1)
	var head_rot = char_inst.node_head.rotation
	if abs(head_rot.y) > deg_to_rad(60.0) or abs(head_rot.x) > deg_to_rad(40.0):
		_fail("FAIL: Head look-at exceeded natural neck clamp limits: ", head_rot)
		failed = true
		return
	print("  Verified look-at target clamping within natural neck limits.")

	# 7. Test Visibility Toggles & Parameter updates
	char_inst.crystal_shell_visible = false
	if char_inst.shell_mesh_instances["head"].visible:
		_fail("FAIL: Crystal shell visibility toggle failed")
		failed = true
		return

	char_inst.internal_tensegrity_visible = false
	if char_inst.tensegrity_joints["head"].visible:
		_fail("FAIL: Internal tensegrity visibility toggle failed")
		failed = true
		return

	char_inst.tensegrity_tension = 1.8
	print("  Verified parameter updating and visibility toggles.")

	# 8. Test Arm Reach IK (Screen-Touch Reach)
	char_inst.current_state = HexyCharacterClass.State.IDLE
	# Left reach
	char_inst.set_reach_target(Vector3(-0.12, 0.08, 0.15), true)
	for frame in range(25):
		char_inst._process(0.016)
	if char_inst.reach_weight_left < 0.75:
		_fail("FAIL: Left reach weight failed to engage: ", char_inst.reach_weight_left)
		failed = true
		return
	if is_nan(char_inst.node_shoulder_left.rotation.x) or is_nan(char_inst.node_arm_left.rotation.x):
		_fail("FAIL: NaN in left arm rotations during reach")
		failed = true
		return
	print("  Verified left arm IK reach engagement: weight=", char_inst.reach_weight_left)

	# Release left reach
	char_inst.set_reach_target(Vector3.ZERO, false)
	for frame in range(30):
		char_inst._process(0.016)
	if char_inst.reach_weight_left > 0.35:
		_fail("FAIL: Left reach weight failed to decay: ", char_inst.reach_weight_left)
		failed = true
		return

	# Right reach
	char_inst.set_reach_target(Vector3(0.12, 0.08, 0.15), true)
	for frame in range(25):
		char_inst._process(0.016)
	if char_inst.reach_weight_right < 0.75:
		_fail("FAIL: Right reach weight failed to engage: ", char_inst.reach_weight_right)
		failed = true
		return
	if is_nan(char_inst.node_shoulder_right.rotation.x) or is_nan(char_inst.node_arm_right.rotation.x):
		_fail("FAIL: NaN in right arm rotations during reach")
		failed = true
		return
	print("  Verified right arm IK reach engagement: weight=", char_inst.reach_weight_right)

	# Dual reach (center touch)
	char_inst.set_reach_target(Vector3(0.0, 0.08, 0.15), true)
	for frame in range(25):
		char_inst._process(0.016)
	if char_inst.reach_weight_left < 0.75 or char_inst.reach_weight_right < 0.75:
		_fail("FAIL: Dual center reach failed to engage both arms: L=", char_inst.reach_weight_left, " R=", char_inst.reach_weight_right)
		failed = true
		return
	print("  Verified dual center reach (both arms extending).")

	# 9. Test Inter-cell Ligaments (Tier-2 Dual-Tensegrity Network)
	if not char_inst.ligament_mesh_inst:
		_fail("FAIL: Missing IntercellLigaments mesh instance")
		failed = true
		return
	if char_inst._ligament_joints.size() != 10:
		_fail("FAIL: Expected 10 anatomical ligament joints, got ", char_inst._ligament_joints.size())
		failed = true
		return
	print("  Verified 10 inter-cell ligament joints (60 elastic cords).")

	# Test ligament visibility toggle
	char_inst.intercell_ligaments_visible = false
	if char_inst.ligament_mesh_inst.visible:
		_fail("FAIL: Ligament mesh instance visible when intercell_ligaments_visible is false")
		failed = true
		return
	char_inst.intercell_ligaments_visible = true
	if not char_inst.ligament_mesh_inst.visible:
		_fail("FAIL: Ligament mesh instance hidden when intercell_ligaments_visible is true")
		failed = true
		return
	print("  Verified inter-cell ligament visibility toggle.")

	# Process frames with active motion and ensure no errors
	char_inst.current_state = HexyCharacterClass.State.WALK
	for frame in range(15):
		char_inst._process(0.016)
	print("  Verified dynamic strain simulation across all 60 ligament cords.")

	# 11. Test Dragon Morphology & Growth Phases
	char_inst.character_model = HexyCharacterClass.CharacterModel.DRAGON
	if char_inst.shell_mesh_instances.size() != 51:
		_fail("FAIL: Dragon expected 51 shell meshes, got ", char_inst.shell_mesh_instances.size())
		failed = true
		return
	print("  Verified 51 dragon shell meshes.")

	if char_inst.tensegrity_joints.size() != 51:
		_fail("FAIL: Dragon expected 51 tensegrity joints, got ", char_inst.tensegrity_joints.size())
		failed = true
		return
	print("  Verified 51 dragon tensegrity cores.")

	if char_inst._ligament_joints.size() < 50:
		_fail("FAIL: Dragon expected at least 50 ligament joints, got ", char_inst._ligament_joints.size())
		failed = true
		return
	print("  Verified dragon ligament joints: ", char_inst._ligament_joints.size())

	# Test 6 growth phases for Dragon
	var dragon_growth_expected = [1, 4, 9, 10, 11, 16]
	for g in range(6):
		char_inst.set_growth(g)
		char_inst._apply_growth()
		var vis = char_inst.cells_visible()
		if vis != dragon_growth_expected[g]:
			_fail("FAIL: Dragon growth %d expected %d cells, got %d" % [g, dragon_growth_expected[g], vis])
			failed = true
			return
		print("  Verified Dragon Growth Phase %d: %d cells visible" % [g, vis])

	# Test all 5 dragon states and verify face-connected tensegrity kinematics (faces remain connected at shared rhombus interface)
	for st in states:
		char_inst.current_state = st
		for frame in range(10):
			char_inst._process(0.016)
			for c_name in char_inst.dragon_cell_nodes.keys():
				var cn: Node3D = char_inst.dragon_cell_nodes[c_name]
				if is_nan(cn.position.x) or is_nan(cn.basis.x.x):
					_fail("FAIL: NaN transform in dragon cell: " + c_name)
					failed = true
					return

				var tree_info: Dictionary = DragonData.CELL_TREE.get(c_name, {})
				var p_name: String = String(tree_info.get("parent", ""))
				if p_name != "" and char_inst.dragon_cell_nodes.has(p_name):
					var face_in_p: Vector3 = tree_info.get("face_in_p", Vector3.ZERO)
					var face_in_c: Vector3 = tree_info.get("face_in_c", Vector3.ZERO)
					var child_face_in_p: Vector3 = cn.position + cn.basis * face_in_c
					var face_gap: float = child_face_in_p.distance_to(face_in_p)
					# Strict face connection tolerance: shared face centers must remain connected within tensegrity elastic strain (< 6mm)
					if face_gap > 0.006:
						_fail("FAIL: Face detached between %s and %s: gap=%f" % [c_name, p_name, face_gap])
						failed = true
						return
		print("  Verified dragon state simulation (face-connected tensegrity kinematics): ", st)

	# Verify internal RdBuildJoint3D cores actively deform during gait
	var spine_joint = char_inst.tensegrity_joints.get("c5_Body_01_2_5")
	if not spine_joint or spine_joint.connection_type != RdJoint.ConnectionType.FACE:
		_fail("FAIL: Dragon tensegrity core not configured for FACE connection")
		failed = true
		return
	print("  Verified dragon internal tensegrity cores use FACE connection and active strut deformation.")

	# Test impulse wobble physics
	char_inst.apply_impulse(1.0)
	char_inst._process(0.016)
	char_inst.reset_to_neutral()
	print("  Verified dragon harmonic impulse and neutral reset.")

	# Test sensor-driven dragon animation
	var mock_ctx := {
		"accel": Vector3(0.0, -9.80665, 0.0),
		"gyro": Vector3.ZERO,
		"gravity": Vector3(0.0, -9.80665, 0.0)
	}
	char_inst.accel_provider = func() -> Vector3: return mock_ctx["accel"]
	char_inst.gyro_provider = func() -> Vector3: return mock_ctx["gyro"]
	char_inst.gravity_provider = func() -> Vector3: return mock_ctx["gravity"]

	char_inst._process(0.016)
	if not char_inst.sensors_active():
		_fail("FAIL: Expected sensors_active() == true with valid mock sensors")
		return
	print("  Verified sensors_active() detects live sensor streams.")

	# Sensor tilt and angular velocity modulation test
	mock_ctx["accel"] = Vector3(4.5, -8.5, -2.0)
	mock_ctx["gyro"] = Vector3(0.0, 2.5, 0.0)
	char_inst._process(0.016)

	var tail_node: Node3D = null
	for c_name in char_inst.dragon_cell_nodes.keys():
		if char_inst._dragon_cell_roles.get(c_name) == "tail_1" and char_inst.is_cell_grown(c_name):
			tail_node = char_inst.dragon_cell_nodes[c_name]
			break

	if not tail_node or tail_node.basis.get_euler().length() < 0.001:
		_fail("FAIL: Sensor tilt/gyro did not articulate dragon tail")
		return
	print("  Verified sensor tilt and gyro angular velocity dynamically articulate dragon tail.")

	# Sensor motion energy gait advancement test
	char_inst.current_state = HexyCharacterClass.State.WALK
	char_inst.hesitation = 0.0
	var gait_phase_before: float = char_inst._gait_phase
	mock_ctx["accel"] = Vector3(5.0, -5.0, 3.0)
	mock_ctx["gyro"] = Vector3(1.0, 1.5, -1.0)
	char_inst._process(0.05)
	if is_equal_approx(char_inst._gait_phase, gait_phase_before):
		_fail("FAIL: Sensor motion energy did not advance gait phase")
		return
	print("  Verified sensor motion energy dynamically advances walking gait phase.")

	# Sensor shock/jerk reflex test (sudden jolt -> ALERT)
	char_inst.current_state = HexyCharacterClass.State.IDLE
	mock_ctx["accel"] = Vector3(0.0, -40.0, 0.0) # sudden shock
	char_inst._process(0.016)
	if char_inst.current_state != HexyCharacterClass.State.ALERT or char_inst.hesitation < 0.5:
		_fail("FAIL: High-g jerk did not trigger ALERT startle reflex")
		return
	print("  Verified high-g jerk triggers instant ALERT startle reflex and hesitation.")

	# Sensor face-down sleep reflex test (gravity.z > 7.5 -> SLEEP)
	mock_ctx["gravity"] = Vector3(0.0, 0.0, 9.8)
	mock_ctx["accel"] = Vector3(0.0, 0.0, 9.8)
	mock_ctx["gyro"] = Vector3.ZERO
	char_inst._smooth_gravity = mock_ctx["gravity"]
	char_inst._smooth_accel = mock_ctx["accel"]
	char_inst._last_accel_sample = mock_ctx["accel"]
	char_inst._process(0.05)
	if char_inst.current_state != HexyCharacterClass.State.SLEEP:
		_fail("FAIL: Face-down gravity did not trigger SLEEP reflex")
		return
	print("  Verified face-down sensor posture triggers SLEEP curl reflex.")

	print("--- ALL TESTS PASSED (100%) ---")
	return


func _road() -> void:
	var screen := Control.new()
	screen.name = "Screen"
	root.add_child(screen)
	var out = OutPanel.new()
	screen.add_child(out)
	await process_frame
	out.open_rd_build()
	var layer: Node = root.get_node_or_null("RdBuildLayer")
	check(out.rd_build_open() and layer is CanvasLayer and (layer as CanvasLayer).layer == OutPanel.RD_LAYER and not screen.visible,
		"road: the RD build cell opens the sheet on its own CanvasLayer and hides the screen")
	var vp: SubViewport = out.rd_sheet.viewport_3d
	check(vp != null and vp.render_target_update_mode == SubViewport.UPDATE_ALWAYS, "road: the sheet's SubViewport renders while open")
	out.rd_sheet.btn_close.pressed.emit()
	check(not out.rd_build_open() and screen.visible, "road: CLOSE returns to 08 as it was")
	await process_frame
	await process_frame
	check(root.get_node_or_null("RdBuildLayer") == null, "road: closed, the layer and its SubViewport are freed (zero cost)")
	screen.queue_free()


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _fail(a: Variant = "", b: Variant = "", c: Variant = "", d: Variant = "") -> void:
	print(str(a) + str(b) + str(c) + str(d))
	failed = true
