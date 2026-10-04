extends RefCounted
const FC = preload("res://scripts/logic/brain/fly_connectome.gd")
static func run(first: int, last: int) -> bool:
	FC.override_pack_dir = "res://packs/ffbrain-flywire-v2"
	var ok: bool = true
	for k in range(first, last):
		var f: RefCounted = FC.new()
		if not f.is_loaded():
			print("FAIL real heading pack did not load")
			return false
		for i in range(500): f.feed({"heading_deg": k * 45.0}, 0.016)
		var settled: float = absf(rad_to_deg(wrapf(f._heading_rad - deg_to_rad(k * 45.0), -PI, PI)))
		var opens: bool = f.line_readout.levels[4] >= 0.5
		var target: float = deg_to_rad(k * 45.0 + 90.0)
		var e0: float = absf(wrapf(f._heading_rad - target, -PI, PI))
		var t63: float = -1.0
		for i in range(375):
			f.feed({"heading_deg": k * 45.0 + 90.0}, 0.016)
			if t63 < 0.0 and absf(wrapf(f._heading_rad - target, -PI, PI)) <= e0 / exp(1.0):
				t63 = (i + 1) * 0.016
		var end_error: float = absf(rad_to_deg(wrapf(f._heading_rad - target, -PI, PI)))
		var pass_case: bool = opens and settled <= 22.5 and t63 >= 1.5 and t63 <= 2.5 and end_error <= 22.5
		print(("PASS " if pass_case else "FAIL ") + "real ring start=%d settle_error=%.4f t63=%.3f turn_error_6s=%.4f" % [k * 45, settled, t63, end_error])
		ok = ok and pass_case
	FC.override_pack_dir = ""
	return ok
