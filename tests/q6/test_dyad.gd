extends SceneTree

const DyadScript := preload("res://scripts/logic/q6/dyad.gd")
const KingWenScript := preload("res://scripts/logic/q6/king_wen.gd")

var failures: int = 0


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _init() -> void:
	print("\n--- TEST DYAD HYPERGRAM (4096-state engine) ---")

	_test_hypergram_indexing()
	_test_line_states()
	_test_coherence_and_flux()
	_test_describe_dyad()

	if failures == 0:
		print("--- ALL DYAD HYPERGRAM TESTS PASSED PERFECTLY ---\n")
		quit(0)
	else:
		print("--- DYAD HYPERGRAM TESTS FAILED: ", failures, " ---\n")
		quit(1)


func _test_hypergram_indexing() -> void:
	check(DyadScript.hypergram_index(0, 0) == 0, "0 and 0 map to hypergram index 0")
	check(DyadScript.hypergram_index(63, 63) == 4095, "63 and 63 map to 4095 (12 bits full)")
	check(DyadScript.hypergram_index(63, 0) == 4032, "63 and 0 map to 4032 (63 << 6)")
	check(DyadScript.hypergram_index(0, 63) == 63, "0 and 63 map to 63")

	# Clamping and round-trip decomposition
	for i in range(10):
		var a: int = (i * 7 + 3) & 63
		var b: int = (i * 11 + 5) & 63
		var idx: int = DyadScript.hypergram_index(a, b)
		var dec: Dictionary = DyadScript.decompose_hypergram(idx)
		check(dec["self_bits"] == a and dec["peer_bits"] == b,
			"round-trip decomposition preserves (%d, %d)" % [a, b])


func _test_line_states() -> void:
	# A = 0b101010, B = 0b110011
	# line 0: A=0, B=1 -> recipient
	# line 1: A=1, B=1 -> harmonic yang
	# line 2: A=0, B=0 -> dormant yin
	# line 3: A=1, B=0 -> donor
	# line 4: A=0, B=1 -> recipient
	# line 5: A=1, B=1 -> harmonic yang
	var a: int = 0b101010
	var b: int = 0b110011

	check(DyadScript.line_state(a, b, 0) == DyadScript.RECIPIENT_B_TO_A, "line 0 is recipient")
	check(DyadScript.line_state(a, b, 1) == DyadScript.HARMONIC_YANG, "line 1 is harmonic yang")
	check(DyadScript.line_state(a, b, 2) == DyadScript.DORMANT_YIN, "line 2 is dormant yin")
	check(DyadScript.line_state(a, b, 3) == DyadScript.DONOR_A_TO_B, "line 3 is donor")
	check(DyadScript.line_state(a, b, 4) == DyadScript.RECIPIENT_B_TO_A, "line 4 is recipient")
	check(DyadScript.line_state(a, b, 5) == DyadScript.HARMONIC_YANG, "line 5 is harmonic yang")

	var interactions: Array[Dictionary] = DyadScript.line_interactions(a, b)
	check(interactions.size() == 6, "interactions returns 6 biological lines")
	check(interactions[0]["name"] == "Body", "line 0 name is Body")
	check(interactions[5]["name"] == "Connection", "line 5 name is Connection")


func _test_coherence_and_flux() -> void:
	# Full unison
	var coh_unison: float = DyadScript.coherence(63, 63)
	check(is_equal_approx(coh_unison, 1.0), "identical yang figures have 1.0 coherence")

	# Full dormant stillness
	var coh_dormant: float = DyadScript.coherence(0, 0)
	check(coh_dormant >= 0.8, "identical yin figures have high resting coherence")

	# Symmetry of coherence
	var a: int = 42
	var b: int = 19
	check(is_equal_approx(DyadScript.coherence(a, b), DyadScript.coherence(b, a)),
		"coherence is strictly symmetric C(A,B) == C(B,A)")

	# Anti-symmetry of flux
	var flux_ab: float = DyadScript.flux(a, b)
	var flux_ba: float = DyadScript.flux(b, a)
	check(is_equal_approx(flux_ab, -flux_ba),
		"flux is strictly anti-symmetric Flux(A,B) == -Flux(B,A)")

	# Extreme flux
	check(is_equal_approx(DyadScript.flux(63, 0), 1.0), "63 -> 0 has maximum +1.0 donor flux")
	check(is_equal_approx(DyadScript.flux(0, 63), -1.0), "0 -> 63 has maximum -1.0 receptive flux")
	check(is_equal_approx(DyadScript.flux(63, 63), 0.0), "63 -> 63 has 0.0 balanced flux")


func _test_describe_dyad() -> void:
	var desc: Dictionary = DyadScript.describe_dyad(63, 0)
	check(desc["index"] == 4032, "index is 4032")
	check(desc["self_number"] == 1, "self is hexagram 1 (Qian)")
	check(desc["peer_number"] == 2, "peer is hexagram 2 (Kun)")
	check(desc["title"].contains("POLAR COMPLEMENT"), "antipodal figures named POLAR COMPLEMENT")
	check(desc["dominant_name"] == "Body", "dominant axis named")
	check(desc["dominant_biology"].contains("Dopamine"), "dominant biology identified")

	var desc_same: Dictionary = DyadScript.describe_dyad(15, 15)
	check(desc_same["title"].contains("RESONANT UNITY"), "identical figures named RESONANT UNITY")
