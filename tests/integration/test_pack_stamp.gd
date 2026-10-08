extends SceneTree

## (st2) THE INSTALL STAMP. A start whose installed pack carries a stamp that
## matches the pack inside the app (same SHA256SUMS, every file at its size)
## hashes nothing; without the stamp the files are hashed once and the stamp
## written; a truncated file misses the stamp and is replaced as before.

const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const View = preload("res://scripts/integration/hexy_view.gd")

var passes := 0
var failures := 0


func check(ok: bool, msg: String) -> void:
	if ok:
		passes += 1
		print("PASS: %s" % msg)
	else:
		failures += 1
		print("FAIL: %s" % msg)


func _initialize() -> void:
	var iso: Script = load("res://tests/integration/support/isolate.gd")
	iso.call("pack_root", "pst")
	var dir: String = FlyConnectomeScript.bundled_install_dir()
	FlyConnectomeScript._remove_dir(dir)
	var stamp: String = dir.path_join(FlyConnectomeScript.STAMP_FILE)

	var first: Dictionary = FlyConnectomeScript.install_bundled_pack(View.BUNDLED_PACK_DIR)
	check(bool(first.ok) and bool(first.copied), "first launch copies the pack (%s)" % str(first))
	check(FileAccess.file_exists(stamp), "the copy carries its install stamp")

	FlyConnectomeScript.hashed_files = 0
	var t0: int = Clock.the().ticks_us()
	var again: Dictionary = FlyConnectomeScript.install_bundled_pack(View.BUNDLED_PACK_DIR)
	var us: int = Clock.the().ticks_us() - t0
	check(bool(again.ok) and not bool(again.copied) and bool(again.get("stamped", false)),
		"the next launch matches the stamp, copies nothing (%s)" % str(again))
	check(FlyConnectomeScript.hashed_files == 0, "and hashes no file (%d hashed, %d us)" % [FlyConnectomeScript.hashed_files, us])

	# no stamp (a pack installed before the stamp existed): hashed once, stamped
	DirAccess.remove_absolute(ProjectSettings.globalize_path(stamp))
	FlyConnectomeScript.hashed_files = 0
	var old: Dictionary = FlyConnectomeScript.install_bundled_pack(View.BUNDLED_PACK_DIR)
	check(bool(old.ok) and not bool(old.copied) and FlyConnectomeScript.hashed_files == 4 and FileAccess.file_exists(stamp),
		"without a stamp the 4 files are hashed once and the stamp written (%d hashed)" % FlyConnectomeScript.hashed_files)
	FlyConnectomeScript.hashed_files = 0
	FlyConnectomeScript.install_bundled_pack(View.BUNDLED_PACK_DIR)
	check(FlyConnectomeScript.hashed_files == 0, "and the launch after hashes nothing again")

	# a truncated weights.csr misses the stamp and is replaced
	var w := FileAccess.open(dir.path_join("weights.csr"), FileAccess.WRITE)
	w.store_buffer(PackedByteArray([70, 70, 66, 49]))
	w.close()
	var fixed: Dictionary = FlyConnectomeScript.install_bundled_pack(View.BUNDLED_PACK_DIR)
	var sums: String = FileAccess.get_file_as_string(View.BUNDLED_PACK_DIR.path_join("SHA256SUMS"))
	var want: String = ""
	for line in sums.split("\n", false):
		if String(line).ends_with("weights.csr"):
			want = String(line).split("  ")[0]
	check(bool(fixed.ok) and bool(fixed.copied) and FileAccess.get_sha256(dir.path_join("weights.csr")) == want,
		"a truncated weights.csr misses the stamp and is replaced (%s)" % str(fixed))

	# a different SHA256SUMS beside the pack (an older pack) misses the stamp
	var s := FileAccess.open(dir.path_join("SHA256SUMS"), FileAccess.WRITE)
	s.store_string(sums + "\n")
	s.close()
	var newer: Dictionary = FlyConnectomeScript.install_bundled_pack(View.BUNDLED_PACK_DIR)
	check(bool(newer.ok) and bool(newer.copied), "another SHA256SUMS beside it misses the stamp: copied again")

	iso.call("clean_pack")
	print("Passed: %d, Failed: %d" % [passes, failures])
	quit(0 if failures == 0 else 1)
