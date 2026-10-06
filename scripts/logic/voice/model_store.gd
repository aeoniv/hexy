class_name ModelStore
extends RefCounted
## WHERE HEXY'S MIND LIVES ON DISK AND MEMORY GATES, mirrored from canonical ix64-hexy.
##
## Manages on-device model tiers for Alibaba MNN:
##   - Floor: Qwen3-0.6B (min_ram 0, fits 4 GB like Galaxy A22)
##   - Mid:   Qwen3.5-0.8B (min_ram 6 GiB, hybrid attention)
##   - High:  Qwen3-1.7B (min_ram 8 GiB, full reasoning capacity)
##   - Embed: gte-embedding-multilingual-base-mnn (768-dim)

const LANE_EMBED := "embed"
const LANE_CHAT := "chat"
const LANE_CHAT_BIG := "chat_big"
const LANE_CHAT_35 := "chat35"

const LANE_DIRS := {
	LANE_EMBED: "gte-embedding-mnn",
	LANE_CHAT: "qwen3-0.6b-mnn",
	LANE_CHAT_BIG: "qwen3-1.7b-mnn",
	LANE_CHAT_35: "qwen3.5-0.8b-mnn",
}

## RAM GATES (bytes)
const CHAT_BIG_MIN_RAM := 8 * 1024 * 1024 * 1024  # 8 GiB
const CHAT_35_MIN_RAM := 6 * 1024 * 1024 * 1024   # 6 GiB

## Ordered list, read top to bottom: first row whose weights exist on disk
## AND whose min_ram the device clears wins. The floor has min_ram 0.
const CHAT_LANES := [
	{
		"lane": LANE_CHAT_BIG,
		"dir": LANE_DIRS[LANE_CHAT_BIG],
		"short": "1.7b",
		"min_ram": CHAT_BIG_MIN_RAM,
		"tier": "High"
	},
	{
		"lane": LANE_CHAT_35,
		"dir": LANE_DIRS[LANE_CHAT_35],
		"short": "0.8b",
		"min_ram": CHAT_35_MIN_RAM,
		"tier": "Mid"
	},
	{
		"lane": LANE_CHAT,
		"dir": LANE_DIRS[LANE_CHAT],
		"short": "0.6b",
		"min_ram": 0,
		"tier": "Floor"
	},
]

const ENV_CHAT_MODEL := "HEXY_CHAT_MODEL"
const ENV_RAM := "HEXY_RAM_BYTES"
const MEMINFO := "/proc/meminfo"
const MEMINFO_KEY := "MemTotal:"

const PICK_ENV := "env"
const PICK_TABLE := "table"
const PICK_FALLBACK := "floor_fallback"


static func detect_total_ram_bytes() -> int:
	# 1. Environment override (for testing and desktop simulation)
	if OS.has_environment(ENV_RAM):
		var env_val: String = OS.get_environment(ENV_RAM).strip_edges()
		if env_val.is_valid_int():
			return env_val.to_int()
	
	# 2. The engine's own figure, where the platform gives one.
	var physical: int = int(OS.get_memory_info().get("physical", -1))
	if physical > 0:
		return physical

	# 3. Linux / Android /proc/meminfo, OPENED WITHOUT ASKING FIRST. On Android
	# FileAccess.file_exists() answers false for a procfs entry that opens and
	# reads perfectly well, so the gate that used to stand here threw the real
	# number away and left the phone on the 4 GiB floor.
	var text: String = _read_meminfo()
	var parsed: int = parse_meminfo(text)
	if parsed > 0:
		return parsed
	
	# 4. Desktop / Engine heuristic fallback
	# If running on desktop without meminfo, treat as developer workstation (16 GiB)
	if OS.get_name() in ["Windows", "macOS", "Linux"]:
		return 16 * 1024 * 1024 * 1024
	
	# Safe default for unknown devices: assume 4 GB floor
	return 4 * 1024 * 1024 * 1024


## The text of /proc/meminfo, by whichever door the platform leaves open:
## FileAccess first, then a plain `cat`. Empty when there is no such file.
static func _read_meminfo() -> String:
	var f := FileAccess.open(MEMINFO, FileAccess.READ)
	if f != null:
		var text: String = f.get_as_text()
		f.close()
		if text.strip_edges() != "":
			return text
	var out: Array = []
	if OS.execute("cat", [MEMINFO], out, false) == 0 and not out.is_empty():
		return String(out[0])
	return ""


## MemTotal, in bytes, from the text of a meminfo file. Zero when the text
## carries no such line. Pure, so a headless test can hold it to a fixed page.
static func parse_meminfo(text: String) -> int:
	for raw in text.split("
"):
		var line: String = String(raw).strip_edges()
		if not line.begins_with(MEMINFO_KEY):
			continue
		var parts: PackedStringArray = line.split(" ", false)
		if parts.size() >= 2 and parts[1].is_valid_int():
			return parts[1].to_int() * 1024
	return 0


static func get_external_storage_dir() -> String:
	if OS.get_name() == "Android":
		# Standard Android external files path: /storage/emulated/0/Android/data/<pkg>/files
		# user_data is .../<pkg>/files whether Godot hands back /data/user/0/<pkg>/files
		# or the canonical /data/data/<pkg>/files -- the old code matched on those
		# two literal prefixes and, on a device where neither matched exactly,
		# glued the whole unstripped path in as the "package name". get_file()
		# reads the same answer (the path segment just before "/files") off
		# EITHER shape without caring which prefix the platform used.
		var user_data: String = OS.get_user_data_dir()
		var base: String = user_data
		if base.ends_with("/files"):
			base = base.substr(0, base.length() - "/files".length())
		var pkg: String = base.get_file()
		if pkg != "":
			return "/storage/emulated/0/Android/data/%s/files" % pkg
		# Common fallback
		return "/storage/emulated/0/Android/data/app.ix64.hexy/files"
	return "user://models"


## The weights check is asked every tick by mnn.gd (available, why_unavailable):
## the probe and the line run once per change of the inputs (the two roots and
## the dir name); the same answer is handed back until they change.
static var _weights_key: String = ""
static var _weights_answer: bool = false
## Counters for tests: filesystem probes made and lines printed.
static var weights_probes: int = 0
static var weights_prints: int = 0


## A pack arrived (ModelFetch, on completion): drop the kept answer so the
## next ask probes the disk again.
static func forget_model_check() -> void:
	_weights_key = ""


static func check_model_files_exist(dir_name: String) -> bool:
	if dir_name == "":
		return false

	var ext_root := get_external_storage_dir()
	var local_root := "user://models"
	var key := "%s|%s|%s" % [ext_root, local_root, dir_name]
	if key == _weights_key:
		return _weights_answer

	# Check Android external files path
	var config_path := ext_root.path_join(dir_name).path_join("config.json")
	var ext_ok := FileAccess.file_exists(config_path)

	# Check alternative user://models path
	var local_config := local_root.path_join(dir_name).path_join("config.json")
	var user_ok := FileAccess.file_exists(local_config)
	weights_probes += 1

	var answer: bool = ext_ok or user_ok
	# On desktop/mock environments, allow standard dirs
	if not answer and OS.get_name() != "Android":
		answer = true

	print("hexy mnn: weights %s ext=%s user=%s" % [ext_root.path_join(dir_name), ext_ok, user_ok])
	weights_prints += 1
	_weights_key = key
	_weights_answer = answer
	return answer


static func resolve_chat_lane() -> Dictionary:
	var ram_bytes := detect_total_ram_bytes()
	var ram_gb: float = float(ram_bytes) / (1024.0 * 1024.0 * 1024.0)
	
	# 1. Check explicit environment override
	if OS.has_environment(ENV_CHAT_MODEL):
		var env_pick := OS.get_environment(ENV_CHAT_MODEL).strip_edges()
		if env_pick != "":
			for lane in CHAT_LANES:
				if lane["dir"] == env_pick or lane["short"] == env_pick:
					return {
						"dir": lane["dir"],
						"short": lane["short"],
						"tier": lane["tier"],
						"lane": lane["lane"],
						"pick_reason": PICK_ENV,
						"ram_bytes": ram_bytes,
						"ram_gb": ram_gb,
						"gated_by_ram": false
					}
			return {
				"dir": env_pick,
				"short": "custom",
				"tier": "Custom",
				"lane": "custom",
				"pick_reason": PICK_ENV,
				"ram_bytes": ram_bytes,
				"ram_gb": ram_gb,
				"gated_by_ram": false
			}
	
	# 2. Walk CHAT_LANES table top to bottom
	var tried_higher_tiers: Array[String] = []
	for lane in CHAT_LANES:
		var clears_ram: bool = ram_bytes >= lane["min_ram"]
		var files_exist: bool = check_model_files_exist(lane["dir"])
		
		if clears_ram and files_exist:
			var was_gated := tried_higher_tiers.size() > 0
			return {
				"dir": lane["dir"],
				"short": lane["short"],
				"tier": lane["tier"],
				"lane": lane["lane"],
				"pick_reason": PICK_TABLE,
				"ram_bytes": ram_bytes,
				"ram_gb": ram_gb,
				"gated_by_ram": was_gated,
				"skipped_higher": tried_higher_tiers
			}
		else:
			var reason := ""
			if not clears_ram:
				reason = "RAM insufficient (%0.2f GB < %0.2f GB req)" % [ram_gb, float(lane["min_ram"]) / (1024.0*1024.0*1024.0)]
			elif not files_exist:
				reason = "Weights not found on disk"
			tried_higher_tiers.append("%s (%s)" % [lane["short"], reason])
			
	# 3. Absolute floor fallback
	var floor_lane: Dictionary = CHAT_LANES[CHAT_LANES.size() - 1]
	return {
		"dir": floor_lane["dir"],
		"short": floor_lane["short"],
		"tier": floor_lane["tier"],
		"lane": floor_lane["lane"],
		"pick_reason": PICK_FALLBACK,
		"ram_bytes": ram_bytes,
		"ram_gb": ram_gb,
		"gated_by_ram": true,
		"skipped_higher": tried_higher_tiers
	}


static func wants_no_think(dir_name: String) -> bool:
	# Qwen3 uses soft switch " /no_think"
	# Qwen3.5 handles thinking via jinja in config.json and should not receive the literal string
	if "qwen3.5" in dir_name:
		return false
	if "qwen3" in dir_name:
		return true
	return false


# -- WHAT EACH TIER ASKS OF THE PHONE ----------------------------------------
##
## One row per tier id, and the only place a requirement is written down. The
## chat rows mirror CHAT_LANES' min_ram; the embed row is deliberately free of
## a RAM gate, because a 768-dim encoder is small enough for the floor phone
## and the recall lane is the one thing a 4 GB device should still get.

const TIER_FLOOR := "floor"
const TIER_MID := "mid"
const TIER_HIGH := "high"
const TIER_EMBED := "embed"

const TIER_ORDER := [TIER_FLOOR, TIER_MID, TIER_HIGH, TIER_EMBED]

## Headroom kept free beyond the weights themselves: tokenizer, mmap scratch,
## and the room a half-finished download needs before it can be renamed.
const STORAGE_HEADROOM := 256 * 1024 * 1024

const TIER_SPECS := {
	TIER_FLOOR: {
		"lane": LANE_CHAT,
		"dir": LANE_DIRS[LANE_CHAT],
		"short": "0.6b",
		"min_ram": 0,
		"bytes": 580 * 1024 * 1024,
		"needs_native": true,
		"arch": "arm64",
		"min_api": 24,
	},
	TIER_MID: {
		"lane": LANE_CHAT_35,
		"dir": LANE_DIRS[LANE_CHAT_35],
		"short": "0.8b",
		"min_ram": CHAT_35_MIN_RAM,
		"bytes": 780 * 1024 * 1024,
		"needs_native": true,
		"arch": "arm64",
		"min_api": 24,
	},
	TIER_HIGH: {
		"lane": LANE_CHAT_BIG,
		"dir": LANE_DIRS[LANE_CHAT_BIG],
		"short": "1.7b",
		"min_ram": CHAT_BIG_MIN_RAM,
		"bytes": 1450 * 1024 * 1024,
		"needs_native": true,
		"arch": "arm64",
		"min_api": 24,
	},
	TIER_EMBED: {
		"lane": LANE_EMBED,
		"dir": LANE_DIRS[LANE_EMBED],
		"short": "gte",
		"min_ram": 0,
		"bytes": 320 * 1024 * 1024,
		"needs_native": true,
		"arch": "arm64",
		"min_api": 24,
	},
}


# -- THE GATE (D39) AND THE PACKS IT PICKS FROM (D40) ------------------------
##
## The phone's memory picks ONE size, as the original does (the CHAT_LANES walk
## above): 8 GiB or more the 1.7B, 6 GiB or more the 0.8B, less the 0.6B. The
## pick is a pure function of a number, so the screen, the download and the
## load can each ask it and none can disagree. A memory that is not known
## (zero, negative: nothing measured it) picks NOTHING: Hexy then speaks in
## hexagrams (D41), it does not guess a size.
##
## The lines are in GiB (1024^3), as the original writes them, not in the
## decimal gigabytes on a phone's box. A phone sold as "8 GB" reports a
## MemTotal under 8 GiB, so it falls to the row below; the lines are held in
## CHAT_BIG_MIN_RAM and CHAT_35_MIN_RAM, one place, for the owner to move.

## What each file's SHA-256 rests on. PROOF_HF: Hugging Face's own record of the
## file at the commit the address is pinned to. For a file in LFS (the two or
## four big ones of a pack) the digest IS Hugging Face's LFS sha256; for a small
## file (config.json, llm_config.json, tokenizer.txt, llm.mnn.json) Hugging Face
## records only its git blob id, so the digest is the SHA-256 of a local copy
## whose `git hash-object` equals that blob id: the same bytes. Every file of
## every pack rests on it. A file that could not be shown so is left without a
## digest, and the fetch refuses a pack that has one.
const PROOF_HF := "hf"

## One row per chat tier: where it is fetched from and the files, in the order
## they are fetched. Small files first, so a wrong name or a wrong digest shows
## before the gigabyte; config.json LAST, because the loader gates on it
## (check_model_files_exist): a pack whose config.json is there has every file
## before it, verified. A size or digest that is not known is left OUT of the
## row (never a made-up figure): the fetch refuses a pack with such a file.
##
## Every address is pinned to the commit of the listing the digests were read
## from (resolve/<commit>/), so a digest cannot drift under a moved `main`.
const PACKS := {
	TIER_FLOOR: {
		"repo": "taobao-mnn/Qwen3-0.6B-MNN",
		"base_url": "https://huggingface.co/taobao-mnn/Qwen3-0.6B-MNN/resolve/34dfccda1187ded6e07ea06426da576b0b793c6b/",
		"dir": "qwen3-0.6b-mnn",
		"files": [
			{"name": "tokenizer.txt", "bytes": 3193569, "proof": PROOF_HF,
				"sha256": "77009625db0b18e74315dd89557c76feaab57e1d54e3240b442649a3c16ec4fb"},
			{"name": "llm_config.json", "bytes": 4880, "proof": PROOF_HF,
				"sha256": "63f9a2f67ec2ae98b4c2363b46355040c34ca5c87a740ab3c94e08288a53225a"},
			{"name": "llm.mnn", "bytes": 461520, "proof": PROOF_HF,
				"sha256": "d426c65a5159c938ccc237cdfbd982137f276804f27b414ca0ecf3fc0a660f8c"},
			{"name": "llm.mnn.weight", "bytes": 450810338, "proof": PROOF_HF,
				"sha256": "953afb7e0165818add34a7a6caf0af5d0ed9428da102eb22c9b98ee9da292e9f"},
			{"name": "config.json", "bytes": 403, "proof": PROOF_HF,
				"sha256": "d74912484c7f0527494c9184d8d6806554be501e15ca559a1610370b80839ef7"},
		],
	},
	# The 0.8B: eight files, the ones tools/push_mnn_model.ps1 of the first prototype
	# pushes (no llm.mnn.json, no load; the visual pair rides along). The repo also
	# holds export_args.json (1,044 bytes), which is not fetched: nothing in the MNN
	# 3.6.1 engine the plugin is built from reads it, and the packs pushed to phones
	# ran without it. config.json is the SHIPPED one (enable_thinking true; the local
	# copy beside it was patched to false for the Fold run of 2026-09-06): the
	# runtime sets that switch, not the download.
	TIER_MID: {
		"repo": "taobao-mnn/Qwen3.5-0.8B-MNN",
		"base_url": "https://huggingface.co/taobao-mnn/Qwen3.5-0.8B-MNN/resolve/3208b55b2e3c948016c9d380a697be881a1f12f8/",
		"dir": "qwen3.5-0.8b-mnn",
		"files": [
			{"name": "llm_config.json", "bytes": 8691, "proof": PROOF_HF,
				"sha256": "33f2c15bda1911ed666418437f45900e78185b57b883545e5d02c14f92a0907b"},
			{"name": "visual.mnn", "bytes": 251528, "proof": PROOF_HF,
				"sha256": "05e92b95a1295ee747b0436061b7ae7b1d1d3c7903306fe99e4af13e5aca3de3"},
			{"name": "llm.mnn", "bytes": 2148136, "proof": PROOF_HF,
				"sha256": "94e0459e10584487a3bda77dc3c3322c0c01cfc9d223a7284e8d07345bf877d5"},
			{"name": "llm.mnn.json", "bytes": 5343877, "proof": PROOF_HF,
				"sha256": "fe58a15987b391b443ade62a92221956349e11628fa36b1bfb9503af32923a1a"},
			{"name": "tokenizer.txt", "bytes": 6465727, "proof": PROOF_HF,
				"sha256": "7e75de1f279a10b65bd9dc1a5207205cb8993823861c4c42bbbd74e48e1c23a4"},
			{"name": "visual.mnn.weight", "bytes": 63043212, "proof": PROOF_HF,
				"sha256": "4c03fcac0d164d014e5cd1a1d7ab4fc95babbec724a268f3ba486c5db3511161"},
			{"name": "llm.mnn.weight", "bytes": 470382614, "proof": PROOF_HF,
				"sha256": "4e25ef4cbfb49a33013d17300c2f68cd9c9ce8f2e3f7b947fd2c574ec297ca5e"},
			{"name": "config.json", "bytes": 652, "proof": PROOF_HF,
				"sha256": "92853033efe602f95efca3e1c05cd8b108f973c8beed417843a9671f8147ed8d"},
		],
	},
	TIER_HIGH: {
		"repo": "taobao-mnn/Qwen3-1.7B-MNN",
		"base_url": "https://huggingface.co/taobao-mnn/Qwen3-1.7B-MNN/resolve/1b12fe7da4acff8593fd20cc6007f0fa85c02682/",
		"dir": "qwen3-1.7b-mnn",
		"files": [
			{"name": "tokenizer.txt", "bytes": 3193569, "proof": PROOF_HF,
				"sha256": "77009625db0b18e74315dd89557c76feaab57e1d54e3240b442649a3c16ec4fb"},
			{"name": "llm_config.json", "bytes": 4881, "proof": PROOF_HF,
				"sha256": "dea06be377d9be7f6617fd421153032aee5ae75b16f53ebc3ef84417c5206aaf"},
			{"name": "llm.mnn", "bytes": 461520, "proof": PROOF_HF,
				"sha256": "a6352fda4a2063a73126d2b552e35603564545ae3ed9b1547f58736d00f880fc"},
			{"name": "llm.mnn.weight", "bytes": 1231860194, "proof": PROOF_HF,
				"sha256": "d53dfdb7b826e4103e58a30236312978ff98ee89a2e1b9d66dd6bf227afce823"},
			{"name": "config.json", "bytes": 403, "proof": PROOF_HF,
				"sha256": "d74912484c7f0527494c9184d8d6806554be501e15ca559a1610370b80839ef7"},
		],
	},
}


## The size the phone's memory picks, or {} when the memory is not known.
## Pure. {tier, lane, dir, short, min_ram, ram_bytes}: tier is TIER_HIGH /
## TIER_MID / TIER_FLOOR, the key of PACKS and of TIER_SPECS. The walk is the
## original's: CHAT_LANES top to bottom, the first row whose line the memory
## reaches (a line is reached AT its value: exactly 8 GiB picks the 1.7B).
static func pick_for_ram(ram_bytes: int) -> Dictionary:
	if ram_bytes <= 0:
		return {}
	for lane in CHAT_LANES:
		if ram_bytes >= int(lane["min_ram"]):
			return {
				"tier": String(lane["tier"]).to_lower(),
				"lane": String(lane["lane"]),
				"dir": String(lane["dir"]),
				"short": String(lane["short"]),
				"min_ram": int(lane["min_ram"]),
				"ram_bytes": ram_bytes,
			}
	return {}


## The phone's memory from the three places it may be read, in the original's
## order: the HEXY_RAM_BYTES override (text), the engine's own figure, the text
## of /proc/meminfo. -1 when none says: unlike detect_total_ram_bytes this makes
## no desktop (16 GiB) or floor (4 GiB) guess, so an unknown memory stays
## unknown and picks nothing. Pure.
static func ram_from_sources(env_text: String, engine_physical: int, meminfo_text: String) -> int:
	var e: String = env_text.strip_edges()
	if e.is_valid_int():
		return e.to_int()
	if engine_physical > 0:
		return engine_physical
	var parsed: int = parse_meminfo(meminfo_text)
	if parsed > 0:
		return parsed
	return -1


## This phone's memory, measured; -1 when nothing says (see ram_from_sources).
static func measured_ram_bytes() -> int:
	var env: String = OS.get_environment(ENV_RAM) if OS.has_environment(ENV_RAM) else ""
	var physical: int = int(OS.get_memory_info().get("physical", -1))
	var page: String = ""
	if not env.strip_edges().is_valid_int() and physical <= 0:
		page = _read_meminfo()
	return ram_from_sources(env, physical, page)


## The pick for this phone: {} until its memory is known.
static func pick_for_phone() -> Dictionary:
	return pick_for_ram(measured_ram_bytes())


## The pack of a tier ({repo, base_url, dir, files}), or {} for no such tier.
static func pack_for(tier: String) -> Dictionary:
	if PACKS.has(tier):
		return PACKS[tier]
	if BODY_PACKS.has(tier):
		return BODY_PACKS[tier]
	return {}


# -- THE FINDER'S MODEL (pv2) --------------------------------------------------
##
## The body plugin's look and find (ixbody IxFinder.kt) read their detector from
## getExternalFilesDir(null)/models/, which is get_external_storage_dir() +
## "/models" here; with no file there they answer `model_missing`. The original
## (D:/GitHub/hexy scripts/brain/model_fetch.gd, key "finder") fetched it on
## the phone from Google's MediaPipe model bucket; this is the same road, through
## the one fetcher (ModelFetch.ensure(TIER_FINDER)), checked before the rename.
## Not a size the gate picks (PACKS): a pack of its own, never a chat tier.
##
## Which file: IxFinder.kt takes the first of efficientdet_lite2.tflite,
## efficientdet_lite0.tflite that exists. The original lists the lite2 (7,515,971
## bytes) but no digest of it, and no copy of it is on the build machine, so it
## cannot be checked before the rename and is left out (never a made-up digest).
## The lite0 is the one the first prototype's Gradle task fetched from this very
## address into its APK (D:/GitHub/ix64-hexy android_plugin/ixbody/build.gradle.kts,
## the copy in its src/main/assets): its size and SHA-256 are that copy's.
const TIER_FINDER := "finder"
## What a digest rests on when it is not Hugging Face's: the SHA-256 of the copy
## the first prototype's build fetched from the same address.
const PROOF_PROTOTYPE_COPY := "prototype_copy"
const BODY_PACKS := {
	TIER_FINDER: {
		"repo": "mediapipe-models/object_detector/efficientdet_lite0/int8/1",
		"base_url": "https://storage.googleapis.com/mediapipe-models/object_detector/efficientdet_lite0/int8/1/",
		"dir": "models",
		"files": [
			{"name": "efficientdet_lite0.tflite", "bytes": 4602795, "proof": PROOF_PROTOTYPE_COPY,
				"sha256": "0720bf247bd76e6594ea28fa9c6f7c5242be774818997dbbeffc4da460c723bb"},
		],
	},
}


## The bytes of a pack's files in all; -1 when any file's size is not known.
static func pack_bytes(pack: Dictionary) -> int:
	var total: int = 0
	for f in pack.get("files", []):
		var n: int = int((f as Dictionary).get("bytes", -1))
		if n < 0:
			return -1
		total += n
	return total


## True when every file of the pack has a size and a 64-hex SHA-256, so the
## fetch can check it before the rename. A pack that is not, is not fetched.
static func pack_checkable(pack: Dictionary) -> bool:
	var files: Array = pack.get("files", [])
	if files.is_empty():
		return false
	for f in files:
		var d: Dictionary = f
		var sha: String = String(d.get("sha256", ""))
		if int(d.get("bytes", -1)) <= 0 or sha.length() != 64 or not sha.is_valid_hex_number(false):
			return false
	return true


## The address of one file of a pack.
static func file_url(pack: Dictionary, file_name: String) -> String:
	return String(pack.get("base_url", "")) + file_name


static func _gb(bytes: int) -> String:
	return "%.1f GB" % (float(bytes) / (1024.0 * 1024.0 * 1024.0))


## THE ONE GATE. Pure: the same three numbers always give the same verdict, so
## the list, the download and the load can each ask it and none of them can
## disagree with the others. free_storage_bytes < 0 means "not measured", which
## is not a refusal -- a phone that will not say how full it is still gets to
## try. Returns {allowed: bool, reason: String, tier: String}.
static func tier_allowed(tier: String, ram_bytes: int, free_storage_bytes: int = -1, arch: String = "arm64") -> Dictionary:
	if not TIER_SPECS.has(tier):
		return {"allowed": false, "reason": "no such tier", "tier": tier}
	var spec: Dictionary = TIER_SPECS[tier]
	if arch != "" and not arch.begins_with("arm64") and not arch.begins_with("x86_64"):
		return {"allowed": false, "reason": "needs a 64-bit phone, this one is %s" % arch, "tier": tier}
	var min_ram: int = int(spec["min_ram"])
	if min_ram > 0 and ram_bytes < min_ram:
		return {
			"allowed": false,
			"reason": "needs %s RAM, this phone has %s" % [_gb(min_ram), _gb(ram_bytes)],
			"tier": tier,
		}
	var need: int = int(spec["bytes"]) + STORAGE_HEADROOM
	if free_storage_bytes >= 0 and free_storage_bytes < need:
		return {
			"allowed": false,
			"reason": "needs %s free, this phone has %s" % [_gb(need), _gb(free_storage_bytes)],
			"tier": tier,
		}
	return {"allowed": true, "reason": "", "tier": tier}


## Free bytes on the volume the models live on. -1 when nothing will say.
## Android gives no DirAccess space call, so the same door the meminfo fix used
## is taken here: read the number out of `df`, and say -1 rather than guess.
static func free_storage_bytes() -> int:
	var target: String = get_external_storage_dir()
	if OS.get_name() != "Android":
		target = OS.get_user_data_dir()
	if OS.get_name() == "Windows":
		return -1
	## BY WHICHEVER DOOR THE PLATFORM LEAVES OPEN, and on Android there is none:
	## OS.execute() is not implemented there, so every path below returns -1 and
	## the phone says free_storage=unknown. That is the honest answer, and the
	## gate treats it as "not measured", never as a refusal -- a phone that will
	## not say how full it is still gets to try. The paths still earn their keep
	## on Linux and on the headless test runner.
	for bin_path in ["df", "/system/bin/df", "/system/xbin/df", "/bin/df"]:
		var out: Array = []
		if OS.execute(bin_path, ["-k", target], out, false) == 0 and not out.is_empty():
			var parsed: int = parse_df(String(out[0]))
			if parsed >= 0:
				return parsed
	return -1


## The "Available" column of `df -k`, in bytes, from the text of its output.
## -1 when the page carries no data row. Pure, so a headless test can hold it
## to a fixed page.
static func parse_df(text: String) -> int:
	var lines: PackedStringArray = text.split("\n", false)
	for i in range(lines.size()):
		var line: String = lines[i].strip_edges()
		if line == "" or line.begins_with("Filesystem"):
			continue
		var parts: PackedStringArray = line.split(" ", false)
		# Filesystem 1K-blocks Used Available Use% Mounted
		if parts.size() >= 4 and parts[3].is_valid_int():
			return parts[3].to_int() * 1024
	return -1


## Every tier with its verdict, in TIER_ORDER, for a list that must show the
## refused rows greyed rather than hide them.
static func tier_report(ram_bytes: int, free_storage_bytes_in: int = -1, arch: String = "arm64") -> Array:
	var out: Array = []
	for t in TIER_ORDER:
		var v: Dictionary = tier_allowed(String(t), ram_bytes, free_storage_bytes_in, arch)
		v["short"] = String(TIER_SPECS[t]["short"])
		v["dir"] = String(TIER_SPECS[t]["dir"])
		out.append(v)
	return out
