extends SceneTree
## THE MODEL GATE (D39) AND THE PACKS IT PICKS FROM (D40; build-order B12a).
##
## The phone's memory picks one size, as the original does: 8 GiB or more the
## 1.7B, 6 GiB or more the 0.8B, less the 0.6B; a memory that is not known picks
## nothing. The pick is a pure function of a number, so this test holds its
## edges (just under and just over each line, zero, unknown) and holds it to the
## one gate the rest of the voice already asks (tier_allowed). The pack table is
## held to what the records and the Hugging Face listing on this computer say:
## the 0.6B's five sizes and its 454,470,710 bytes, the 1.7B's sizes and the two
## LFS digests, config.json last, every file with a size and a 64-hex digest.

const GIB: int = 1024 * 1024 * 1024

var failed: bool = false


func _initialize() -> void:
	_edges()
	_unknown()
	_sources()
	_one_gate()
	_phone_measure()
	_packs()
	_checkable()
	OS.unset_environment("HEXY_RAM_BYTES")
	quit(1 if failed else 0)


func _tier(ram: int) -> String:
	var p: Dictionary = ModelStore.pick_for_ram(ram)
	return String(p.get("tier", "none")) if not p.is_empty() else "none"


func _edges() -> void:
	check(ModelStore.CHAT_BIG_MIN_RAM == 8 * GIB and ModelStore.CHAT_35_MIN_RAM == 6 * GIB,
		"the lines are 8 GiB and 6 GiB (one place, ModelStore)")
	var rows: Array = [
		[1, "floor"], [GIB, "floor"], [int(3.5 * float(GIB)), "floor"], [6 * GIB - 1, "floor"],
		[6 * GIB, "mid"], [6 * GIB + 1, "mid"], [int(7.5 * float(GIB)), "mid"], [8 * GIB - 1, "mid"],
		[8 * GIB, "high"], [8 * GIB + 1, "high"], [12 * GIB, "high"], [1024 * GIB, "high"],
	]
	for row: Variant in rows:
		var r: Array = row
		check(_tier(int(r[0])) == String(r[1]), "%d bytes picks %s (got %s)" % [int(r[0]), r[1], _tier(int(r[0]))])
	var hi: Dictionary = ModelStore.pick_for_ram(8 * GIB)
	check(hi["tier"] == "high" and hi["dir"] == "qwen3-1.7b-mnn" and hi["short"] == "1.7b" and hi["lane"] == ModelStore.LANE_CHAT_BIG
		and hi["min_ram"] == 8 * GIB and hi["ram_bytes"] == 8 * GIB, "the pick says which size, which folder and which line it cleared")
	var mid: Dictionary = ModelStore.pick_for_ram(6 * GIB)
	check(mid["tier"] == "mid" and mid["dir"] == "qwen3.5-0.8b-mnn" and mid["short"] == "0.8b", "6 GiB: the 0.8B, Qwen3.5")
	var lo: Dictionary = ModelStore.pick_for_ram(4 * GIB)
	check(lo["tier"] == "floor" and lo["dir"] == "qwen3-0.6b-mnn" and lo["short"] == "0.6b" and lo["min_ram"] == 0,
		"under 6 GiB: the 0.6B, the floor, which asks nothing")
	var a22: Dictionary = ModelStore.pick_for_ram(int(3.5 * float(GIB)))
	check(a22["tier"] == "floor", "a 3.5 GiB phone (the A22 class) is on the floor row")


func _unknown() -> void:
	check(ModelStore.pick_for_ram(0).is_empty(), "zero memory: nothing is picked")
	check(ModelStore.pick_for_ram(-1).is_empty(), "-1 (not measured): nothing is picked")
	check(ModelStore.pick_for_ram(-9223372036854775807 - 1).is_empty(), "the most negative number: nothing is picked")
	check(not ModelStore.pick_for_ram(1).is_empty(), "1 byte is a memory, however small: the floor")
	check(ModelStore.pick_for_ram(0) == {}, "an unpicked phone reads as an empty value, the same each time")


func _sources() -> void:
	# env text, the engine's figure, the text of /proc/meminfo
	check(ModelStore.ram_from_sources("6442450944", -1, "") == 6 * GIB, "the override wins")
	check(ModelStore.ram_from_sources(" 8589934592 ", 3 * GIB, "") == 8 * GIB, "the override is trimmed and wins over the engine")
	check(ModelStore.ram_from_sources("", 3 * GIB, "MemTotal: 1 kB") == 3 * GIB, "then the engine's own figure")
	check(ModelStore.ram_from_sources("not a number", 3 * GIB, "") == 3 * GIB, "an override that is not a number is ignored")
	var page: String = "MemTotal:        7500000 kB\nMemFree:          1234 kB\n"
	check(ModelStore.ram_from_sources("", -1, page) == 7500000 * 1024, "then MemTotal of /proc/meminfo, kB to bytes")
	check(ModelStore.ram_from_sources("", 0, page) == 7500000 * 1024, "an engine figure of 0 is not a figure")
	check(ModelStore.ram_from_sources("", -1, "") == -1, "nothing says: -1, no desktop guess, no floor guess")
	check(ModelStore.ram_from_sources("", -1, "MemFree: 12 kB") == -1, "a page without MemTotal says nothing: -1")
	check(ModelStore.pick_for_ram(ModelStore.ram_from_sources("", -1, "")).is_empty(), "unknown memory picks nothing")
	check(ModelStore.pick_for_ram(ModelStore.ram_from_sources("0", -1, page)).is_empty(), "an override of 0 reads as unknown: nothing")
	check(_tier(ModelStore.ram_from_sources("", -1, page)) == "mid", "a phone whose MemTotal is 7.15 GiB is on the 0.8B row")


## One gate: the pick is the highest tier tier_allowed lets that memory have.
func _one_gate() -> void:
	var bad: PackedStringArray = PackedStringArray()
	var ram: int = GIB / 2
	while ram <= 16 * GIB:
		var want: String = "none"
		for t: String in ["high", "mid", "floor"]:
			if bool(ModelStore.tier_allowed(t, ram, -1)["allowed"]):
				want = t
				break
		if _tier(ram) != want:
			bad.append("%d: pick %s, gate %s" % [ram, _tier(ram), want])
		ram += GIB / 4
	check(bad.is_empty(), "the pick agrees with tier_allowed over 0.5 to 16 GiB in quarter steps %s" % str(bad))
	for t: String in ["floor", "mid", "high"]:
		check(ModelStore.TIER_SPECS.has(t) and ModelStore.PACKS.has(t), "%s is a tier of the gate and has a pack" % t)
		check(ModelStore.TIER_SPECS[t]["dir"] == ModelStore.PACKS[t]["dir"], "%s: the pack's folder is the tier's folder" % t)
	check(int(ModelStore.pick_for_ram(8 * GIB)["min_ram"]) == int(ModelStore.TIER_SPECS["high"]["min_ram"])
		and int(ModelStore.pick_for_ram(6 * GIB)["min_ram"]) == int(ModelStore.TIER_SPECS["mid"]["min_ram"]),
		"the lines of the pick are the lines of the tier table")


func _phone_measure() -> void:
	OS.set_environment("HEXY_RAM_BYTES", str(7 * GIB))
	check(ModelStore.measured_ram_bytes() == 7 * GIB, "measured_ram_bytes honours HEXY_RAM_BYTES")
	check(ModelStore.pick_for_phone()["tier"] == "mid", "pick_for_phone: 7 GiB is the 0.8B")
	OS.set_environment("HEXY_RAM_BYTES", "0")
	check(ModelStore.pick_for_phone().is_empty(), "pick_for_phone: a memory of 0 picks nothing")
	OS.set_environment("HEXY_RAM_BYTES", str(12 * GIB))
	check(ModelStore.pick_for_phone()["tier"] == "high", "pick_for_phone: 12 GiB is the 1.7B")
	OS.unset_environment("HEXY_RAM_BYTES")


func _packs() -> void:
	var floor_pack: Dictionary = ModelStore.pack_for("floor")
	var mid_pack: Dictionary = ModelStore.pack_for("mid")
	var high_pack: Dictionary = ModelStore.pack_for("high")
	check(ModelStore.pack_for("nonsense").is_empty() and ModelStore.pack_for("embed").is_empty(), "no pack for an unknown tier or for embed")
	for t: String in ["floor", "mid", "high"]:
		var pack: Dictionary = ModelStore.pack_for(t)
		var files: Array = pack["files"]
		var names: PackedStringArray = PackedStringArray()
		var bad: PackedStringArray = PackedStringArray()
		for f: Variant in files:
			var d: Dictionary = f
			var n: String = String(d.get("name", ""))
			names.append(n)
			var sha: String = String(d.get("sha256", ""))
			if n == "" or n.contains("/") or n.contains("..") or int(d.get("bytes", 0)) <= 0 or sha.length() != 64 \
					or not sha.is_valid_hex_number(false) or sha != sha.to_lower() \
					or String(d.get("proof", "")) != ModelStore.PROOF_HF:
				bad.append(n)
		check(bad.is_empty() and names.size() == files.size(), "%s: every file has a name, a size, a lowercase 64-hex SHA-256 resting on Hugging Face's record %s" % [t, str(bad)])
		var seen: Dictionary = {}
		for n: String in names:
			seen[n] = true
		check(seen.size() == names.size(), "%s: no file twice" % t)
		check(names[names.size() - 1] == "config.json", "%s: config.json is the LAST file (the loader gates on it)" % t)
		check(String(pack["base_url"]).begins_with("https://huggingface.co/taobao-mnn/") and String(pack["base_url"]).ends_with("/"),
			"%s: files come from a taobao-mnn repo on Hugging Face over https" % t)
		check(ModelStore.file_url(pack, "llm.mnn") == String(pack["base_url"]) + "llm.mnn", "%s: a file's address is the base and its name" % t)
		check(names.has("llm.mnn") and names.has("llm.mnn.weight") and names.has("llm_config.json") and names.has("tokenizer.txt"),
			"%s: the four files the loader reads are named with config.json" % t)
	# the 0.6B: the five sizes and the total the records name
	var want_floor: Dictionary = {"config.json": 403, "llm.mnn": 461520, "llm.mnn.weight": 450810338, "llm_config.json": 4880, "tokenizer.txt": 3193569}
	check(_sizes(floor_pack) == want_floor, "0.6B: the five files and sizes of the records (%s)" % str(_sizes(floor_pack)))
	check(ModelStore.pack_bytes(floor_pack) == 454470710, "0.6B: 454,470,710 bytes in all, as the records say")
	check(String(floor_pack["repo"]) == "taobao-mnn/Qwen3-0.6B-MNN"
		and String(floor_pack["base_url"]).ends_with("/Qwen3-0.6B-MNN/resolve/34dfccda1187ded6e07ea06426da576b0b793c6b/"),
		"0.6B: taobao-mnn/Qwen3-0.6B-MNN, pinned to commit 34dfccda")
	check(_sha(floor_pack, "llm.mnn") == "d426c65a5159c938ccc237cdfbd982137f276804f27b414ca0ecf3fc0a660f8c"
		and _sha(floor_pack, "llm.mnn.weight") == "953afb7e0165818add34a7a6caf0af5d0ed9428da102eb22c9b98ee9da292e9f",
		"0.6B: the two LFS digests are Hugging Face's own")
	# the 1.7B: Hugging Face's own listing of the snapshot on this computer
	var want_high: Dictionary = {"config.json": 403, "llm.mnn": 461520, "llm.mnn.weight": 1231860194, "llm_config.json": 4881, "tokenizer.txt": 3193569}
	check(_sizes(high_pack) == want_high, "1.7B: the five files and sizes of the Hugging Face listing")
	check(ModelStore.pack_bytes(high_pack) == 1235520567, "1.7B: 1,235,520,567 bytes in all")
	check(String(high_pack["base_url"]).ends_with("/Qwen3-1.7B-MNN/resolve/1b12fe7da4acff8593fd20cc6007f0fa85c02682/"),
		"1.7B: pinned to the commit the listing is of, so a digest cannot drift under a moved main")
	check(_sha(high_pack, "llm.mnn") == "a6352fda4a2063a73126d2b552e35603564545ae3ed9b1547f58736d00f880fc"
		and _sha(high_pack, "llm.mnn.weight") == "d53dfdb7b826e4103e58a30236312978ff98ee89a2e1b9d66dd6bf227afce823",
		"1.7B: the two LFS digests are Hugging Face's own")
	for f: Variant in high_pack["files"]:
		check(String((f as Dictionary)["proof"]) == ModelStore.PROOF_HF, "1.7B %s: its digest rests on Hugging Face's record" % (f as Dictionary)["name"])
	# the 0.8B: the eight files the first prototype's tool pushes
	var names8: Array = []
	for f: Variant in mid_pack["files"]:
		names8.append(String((f as Dictionary)["name"]))
	names8.sort()
	check(names8 == ["config.json", "llm.mnn", "llm.mnn.json", "llm.mnn.weight", "llm_config.json", "tokenizer.txt", "visual.mnn", "visual.mnn.weight"],
		"0.8B: the eight files (no llm.mnn.json, no load; the visual pair rides along)")
	check(String(mid_pack["repo"]) == "taobao-mnn/Qwen3.5-0.8B-MNN" and ModelStore.pack_bytes(mid_pack) == 547644437,
		"0.8B: taobao-mnn/Qwen3.5-0.8B-MNN, 547,644,437 bytes in all (the ~548 MB of the prototype's tool)")
	check(String(mid_pack["base_url"]).ends_with("/Qwen3.5-0.8B-MNN/resolve/3208b55b2e3c948016c9d380a697be881a1f12f8/"),
		"0.8B: pinned to commit 3208b55b")
	check(_sha(mid_pack, "llm.mnn") == "94e0459e10584487a3bda77dc3c3322c0c01cfc9d223a7284e8d07345bf877d5"
		and _sha(mid_pack, "llm.mnn.weight") == "4e25ef4cbfb49a33013d17300c2f68cd9c9ce8f2e3f7b947fd2c574ec297ca5e"
		and _sha(mid_pack, "visual.mnn") == "05e92b95a1295ee747b0436061b7ae7b1d1d3c7903306fe99e4af13e5aca3de3"
		and _sha(mid_pack, "visual.mnn.weight") == "4c03fcac0d164d014e5cd1a1d7ab4fc95babbec724a268f3ba486c5db3511161",
		"0.8B: the four LFS digests are Hugging Face's own")
	check(not names8.has("export_args.json"), "0.8B: export_args.json is not fetched (nothing in the engine reads it)")
	for t: String in ["floor", "mid", "high"]:
		var url: String = String(ModelStore.pack_for(t)["base_url"])
		var tail: String = url.trim_suffix("/").get_file()
		check(url.contains("/resolve/") and tail.length() == 40 and tail.is_valid_hex_number(false),
			"%s: the address is pinned to a 40-hex commit, not to main (%s)" % [t, tail])
	check(ModelStore.pack_bytes(floor_pack) < ModelStore.pack_bytes(mid_pack) and ModelStore.pack_bytes(mid_pack) < ModelStore.pack_bytes(high_pack),
		"the bigger the size the bigger the pack")


func _checkable() -> void:
	for t: String in ["floor", "mid", "high"]:
		check(ModelStore.pack_checkable(ModelStore.pack_for(t)), "%s: every file can be checked before the rename" % t)
	var p: Dictionary = ModelStore.pack_for("floor").duplicate(true)
	check(ModelStore.pack_checkable(p), "control: a copy of a real pack is checkable")
	var f0: Dictionary = (p["files"] as Array)[0]
	var sha: String = String(f0["sha256"])
	f0.erase("sha256")
	check(not ModelStore.pack_checkable(p), "control: a file with no digest is not checkable")
	f0["sha256"] = sha.substr(1)
	check(not ModelStore.pack_checkable(p), "control: a 63-character digest is not checkable")
	f0["sha256"] = "g" + sha.substr(1)
	check(not ModelStore.pack_checkable(p), "control: a digest that is not hex is not checkable")
	f0["sha256"] = sha
	f0["bytes"] = 0
	check(not ModelStore.pack_checkable(p), "control: a file of 0 bytes is not checkable")
	f0.erase("bytes")
	check(not ModelStore.pack_checkable(p), "control: a file with no size is not checkable")
	check(ModelStore.pack_bytes(p) == -1, "control: a pack with an unknown size has no total (-1), not a made-up one")
	check(not ModelStore.pack_checkable({"files": []}) and not ModelStore.pack_checkable({}), "control: a pack with no files is not checkable")


func _sizes(pack: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for f: Variant in pack["files"]:
		out[String((f as Dictionary)["name"])] = int((f as Dictionary)["bytes"])
	return out


func _sha(pack: Dictionary, file_name: String) -> String:
	for f: Variant in pack["files"]:
		if String((f as Dictionary)["name"]) == file_name:
			return String((f as Dictionary)["sha256"])
	return ""


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
