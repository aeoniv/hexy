extends SceneTree
## THE PACK SWAP NEVER LEAVES THE APP WITHOUT A PACK (batch1 fix 2; checker
## finding: the installer deleted the installed pack before it renamed the
## checked copy into place, so a process killed between the two left none).
##
## install_bundled_pack() now moves the old pack aside, moves the checked copy
## in, and only then deletes the old one; a move in that fails puts the old one
## back; and every start first finishes or undoes a swap left half done
## (recover_bundled_install). Here the REAL installer, on real files, is
## stopped at each point of the copy and the swap -- as a killed process would
## be, through its at_step way in -- and at each one:
##   a. right after the kill, a whole pack is still on disk (in place, or
##      aside beside a whole checked copy);
##   b. the next start's recovery leaves a USABLE pack in place: it resolves,
##      every file holds its SHA256SUMS line and the reference loader loads its
##      cells; nothing is left beside it;
##   c. the next start's install then has the new pack in place.
## Plus: the order of the points (aside before in), a move in that really
## fails (the copy taken away) putting the old pack back, a copy that lost its
## last writes refused by the recovery, and a first install killed half way.
## The old pack is the toy pack (104 cells), installed the way an older pack
## inside the app would have been; the new one is the pack inside the app
## (ffbrain-flywire-v2, 2300 cells).
## Every file goes in this test's own scratch folder (tests/support/scratch.gd,
## under the system temp folder), removed at the end: nothing is written in the
## Godot user folder.

const FlyConnectomeScript := preload("res://scripts/logic/brain/fly_connectome.gd")
const FlyConnectomeRefScript := preload("res://scripts/logic/brain/fly_connectome_ref.gd")
const Scratch := preload("res://tests/support/scratch.gd")
const Isolate := preload("res://tests/integration/support/isolate.gd")
const NEW_SRC: String = "res://packs/ffbrain-flywire-v2"
const TOY: String = "res://tests/golden/ffbrain-toy-pack"
const OLD_N: int = 104
const NEW_N: int = 2300

var passes: int = 0
var failures: int = 0
var _scratch: String = ""
var _old_src: String = ""
var _dst: String = ""
var _profile_pack: bool = false
## What the at_step hook does: the point to stop at ("" = run through), what
## to do there first, and the points it saw (with the disk at "aside" / "in").
var _kill_at: String = ""
var _take_copy_at_aside: bool = false
var _half_delete_at_in: bool = false
var _steps: Array[String] = []
var _moment: Dictionary = {}


func check(ok: bool, label: String) -> void:
	if ok:
		passes += 1
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	print("\n--- TEST PACK SWAP (the old pack stays until the new one is in place) ---")
	_scratch = Scratch.make("pack_swap")
	check(_scratch != "" and Scratch.outside_user_folder(_scratch),
		"the test's install folder is a new scratch folder outside the Godot user folder (%s)" % _scratch)
	if _scratch != "":
		FlyConnectomeScript.override_pack_dir = ""
		FlyConnectomeScript.external_models_dir = ""
		FlyConnectomeScript.bundled_install_root = _scratch.path_join("models")
		_dst = FlyConnectomeScript.bundled_install_dir()
		_profile_pack = FileAccess.file_exists("user://models".path_join(FlyConnectomeScript.PACK_DIR_NAME).path_join("weights.csr"))
		if _profile_pack:
			print("INFO: this profile holds user://models/%s, which resolves first: 'it resolves' is shown by the files and the loader only"
				% FlyConnectomeScript.PACK_DIR_NAME)
		_old_src = _make_old_src()
		if _old_src != "":
			_order_of_the_points()
			_cases()
		Isolate.clean_pack()  # the default install folder back, through isolate.gd
		check(Scratch.remove(_scratch), "the scratch folder is removed again")
	print("\nPassed: %d, Failed: %d" % [passes, failures])
	print("=== %s ===" % ("ALL PASS" if failures == 0 else "FAILURES"))
	quit(0 if failures == 0 else 1)


# -- the packs ------------------------------------------------------------------

## The old pack inside the app: the toy pack's files and their SHA256SUMS.
func _make_old_src() -> String:
	var src: String = _scratch.path_join("old-src")
	DirAccess.make_dir_recursive_absolute(src)
	var sums: String = ""
	for f in ["config.json", "manifest.json", "weights.csr"]:
		var w := FileAccess.open(src.path_join(f), FileAccess.WRITE)
		if w == null:
			check(false, "the old pack's %s is written" % f)
			return ""
		w.store_buffer(FileAccess.get_file_as_bytes(TOY.path_join(f)))
		w.close()
		sums += "%s  %s\n" % [FileAccess.get_sha256(src.path_join(f)), f]
	var s := FileAccess.open(src.path_join("SHA256SUMS"), FileAccess.WRITE)
	s.store_string(sums)
	s.close()
	check(_cells(src) == OLD_N, "the old pack (the toy pack and its SHA256SUMS) loads %d cells" % OLD_N)
	return src


## The cells of a WHOLE pack at `dir`: SHA256SUMS lists weights.csr, every
## listed file holds its line, and the reference loader loads it. 0 otherwise.
func _cells(dir: String) -> int:
	if not FlyConnectomeScript._dir_exists(dir) or not FileAccess.file_exists(dir.path_join("SHA256SUMS")):
		return 0
	var listed: Array = FlyConnectomeScript._listed(FileAccess.get_file_as_string(dir.path_join("SHA256SUMS")))
	if listed.is_empty() or not FlyConnectomeScript._has_weights(listed):
		return 0
	for item in listed:
		if FileAccess.get_sha256(dir.path_join(String(item[1]))) != String(item[0]):
			return 0
	var ref = FlyConnectomeRefScript.new()
	if not ref.load_from_pack(dir):
		return 0
	return int(ref.n)


## {in place, aside, copy}: the cells of the whole pack at each place, 0 = none.
func _disk() -> Dictionary:
	return {"in place": _cells(_dst), "aside": _cells(_dst + FlyConnectomeScript.OLD_SUFFIX),
		"copy": _cells(_dst + FlyConnectomeScript.PART_SUFFIX)}


func _beside() -> Array[String]:
	var out: Array[String] = []
	for suffix in [FlyConnectomeScript.PART_SUFFIX, FlyConnectomeScript.OLD_SUFFIX]:
		if FlyConnectomeScript._dir_exists(_dst + suffix):
			out.append(suffix)
	return out


func _reset() -> void:
	for d in [_dst + FlyConnectomeScript.PART_SUFFIX, _dst + FlyConnectomeScript.OLD_SUFFIX, _dst]:
		FlyConnectomeScript._remove_dir(d)


func _install_old() -> bool:
	var r: Dictionary = FlyConnectomeScript.install_bundled_pack(_old_src)
	return bool(r.ok) and bool(r.copied) and _cells(_dst) == OLD_N and _beside().is_empty()


## THE PACK IN PLACE IS USABLE: whole, loaded, resolving, nothing beside it.
func _usable(tag: String, want_n: int) -> void:
	var n: int = _cells(_dst)
	var resolves: bool = _profile_pack or FlyConnectomeScript.resolve_pack_dir() == _dst
	check(n == want_n and resolves and _beside().is_empty(),
		"[%s] a usable pack is in place: %s, every file on its SHA256SUMS line, it resolves, nothing beside it (%d cells; beside: %s)"
		% [tag, "the new pack" if want_n == NEW_N else "the old pack", n, str(_beside())])


# -- the hook -------------------------------------------------------------------

## The installer calls this at each point; true stops it there, as a kill would.
func _at(step: String) -> bool:
	_steps.append(step)
	if step == "aside" or step == "in":
		_moment[step] = _disk()
	if step == "aside" and _take_copy_at_aside:
		# the copy is taken away before it is moved in: the move in really fails
		FlyConnectomeScript._remove_dir(_dst + FlyConnectomeScript.PART_SUFFIX)
		return false
	if step == "in" and _half_delete_at_in:
		# killed while the old pack was being deleted: one of its files is gone
		DirAccess.remove_absolute((_dst + FlyConnectomeScript.OLD_SUFFIX).path_join("weights.csr"))
		return true
	return step == _kill_at


func _hook_off() -> void:
	_kill_at = ""
	_take_copy_at_aside = false
	_half_delete_at_in = false
	_steps.clear()
	_moment.clear()


# -- the order of the points ----------------------------------------------------

func _order_of_the_points() -> void:
	_reset()
	check(_install_old(), "the old pack is installed the way the app installs a pack (104 cells in place)")
	_hook_off()
	var r: Dictionary = FlyConnectomeScript.install_bundled_pack(NEW_SRC, _at)
	check(bool(r.ok) and bool(r.copied) and _cells(_dst) == NEW_N and _beside().is_empty(),
		"a replacement run through: the new pack in place, nothing beside it (%s)" % str(r))
	var want: Array[String] = ["part", "part", "part", "part", "verified", "aside", "in"]
	check(_steps == want,
		"the points come in order: the copy (four files), checked, the old pack aside, the new one in (%s)" % str(_steps))
	check(_moment.get("aside", {}) == {"in place": 0, "aside": OLD_N, "copy": NEW_N},
		"at 'aside' the old pack is whole beside the whole checked copy (%s)" % str(_moment.get("aside")))
	check(_moment.get("in", {}) == {"in place": NEW_N, "aside": OLD_N, "copy": 0},
		"at 'in' the new pack is in place and the old one still whole beside it (%s)" % str(_moment.get("in")))
	_hook_off()


# -- killed at each point -------------------------------------------------------

func _cases() -> void:
	# killed with an old pack in place
	_killed("part", true, "part", "", {"in place": OLD_N, "aside": 0, "copy": 0},
		OLD_N, "the copy left unfinished is removed")
	_killed("verified", true, "verified", "", {"in place": OLD_N, "aside": 0, "copy": NEW_N},
		OLD_N, "the copy left unfinished is removed")
	_killed("aside", true, "aside", "", {"in place": 0, "aside": OLD_N, "copy": NEW_N},
		NEW_N, "the checked copy is moved into place")
	_killed("aside, the copy's last writes lost", true, "aside", "lose writes", {"in place": 0, "aside": OLD_N, "copy": 0},
		OLD_N, "the old pack is put back in place")
	_killed("in", true, "in", "", {"in place": NEW_N, "aside": OLD_N, "copy": 0},
		NEW_N, "the old pack left beside the new one is removed")
	_killed("in, the old pack half deleted", true, "in", "half delete", {"in place": NEW_N, "aside": 0, "copy": 0},
		NEW_N, "the old pack left beside the new one is removed")
	# the first install (no pack before) killed
	_killed("first install, part", false, "part", "", {"in place": 0, "aside": 0, "copy": 0},
		0, "the copy left unfinished is removed")
	_killed("first install, verified", false, "verified", "", {"in place": 0, "aside": 0, "copy": NEW_N},
		NEW_N, "the checked copy is moved into place")
	_the_app_start_recovers()
	_failed_move_in()


## Stop the installer at `kill_at` (over the old pack when `with_old`), check the
## disk right after, run the next start's recovery and its install. `extra`:
##   "lose writes"  after the kill the copy's weights lose their last writes (a
##                  power cut before the OS wrote them out): the copy no
##                  longer checks;
##   "half delete"  killed at "in" while the old pack was being deleted (one of
##                  its files already gone).
func _killed(tag: String, with_old: bool, kill_at: String, extra: String, after_kill: Dictionary,
		recovered_n: int, says: String) -> void:
	_reset()
	if with_old and not _install_old():
		check(false, "[%s] the old pack is installed first" % tag)
		return
	_kill_at = kill_at
	_half_delete_at_in = extra == "half delete"
	var r: Dictionary = FlyConnectomeScript.install_bundled_pack(NEW_SRC, _at)
	_hook_off()
	check(not bool(r.ok) and String(r.why).contains("stopped at '%s'" % kill_at),
		"[%s] the installer is stopped at '%s', as a killed process would be (%s)" % [tag, kill_at, String(r.why)])
	if extra == "lose writes":
		var w := FileAccess.open((_dst + FlyConnectomeScript.PART_SUFFIX).path_join("weights.csr"), FileAccess.WRITE)
		w.store_buffer(PackedByteArray([70, 70, 66, 49]))
		w.close()
	var disk: Dictionary = _disk()
	check(disk == after_kill, "[%s] right after the kill the disk holds %s (cells of each whole pack, 0 = none)" % [tag, str(disk)])
	if with_old:
		check(int(disk["in place"]) > 0 or int(disk["aside"]) > 0,
			"[%s] a whole pack is still on disk: the old one is never deleted before the new one is in place" % tag)
	if kill_at == "part":
		var rp: String = FlyConnectomeScript.resolve_pack_dir()
		check(FlyConnectomeScript._dir_exists(_dst + FlyConnectomeScript.PART_SUFFIX) and int(disk["copy"]) == 0
			and not rp.ends_with(FlyConnectomeScript.PART_SUFFIX)
			and (_profile_pack or rp == (_dst if with_old else "")),
			"[%s] the half copy is on disk and never resolves (resolves: '%s')" % [tag, rp])
	# THE NEXT START: the recovery first ...
	var did: String = FlyConnectomeScript.recover_bundled_install(NEW_SRC)
	check(did.contains(says), "[%s] the next start's recovery: %s" % [tag, did])
	if recovered_n > 0:
		_usable(tag, recovered_n)
	else:
		check(_cells(_dst) == 0 and _beside().is_empty()
			and (_profile_pack or FlyConnectomeScript.resolve_pack_dir() == ""),
			"[%s] there was no pack before, and no half pack is left to resolve" % tag)
	# ... then the install the app runs
	var next: Dictionary = FlyConnectomeScript.install_bundled_pack(NEW_SRC)
	check(bool(next.ok) and String(next.recovered) == "" and bool(next.copied) == (recovered_n != NEW_N),
		"[%s] the next start's install: %s (%s)" % [tag, "copied the new pack" if recovered_n != NEW_N else "nothing to copy, the new pack is in place", str(next)])
	_usable(tag + ", after the install", NEW_N)


## The app's own start calls install_bundled_pack() alone: it recovers first.
func _the_app_start_recovers() -> void:
	var tag: String = "aside, the app's own start"
	_reset()
	if not _install_old():
		check(false, "[%s] the old pack is installed first" % tag)
		return
	_kill_at = "aside"
	FlyConnectomeScript.install_bundled_pack(NEW_SRC, _at)
	_hook_off()
	check(_cells(_dst) == 0 and _cells(_dst + FlyConnectomeScript.OLD_SUFFIX) == OLD_N,
		"[%s] killed with the old pack aside" % tag)
	var r: Dictionary = FlyConnectomeScript.install_bundled_pack(NEW_SRC)
	check(bool(r.ok) and not bool(r.copied) and String(r.recovered).contains("the checked copy is moved into place"),
		"[%s] the app's one call finishes the swap first and copies nothing (%s)" % [tag, str(r)])
	_usable(tag, NEW_N)


## A move in that really fails: the copy is taken away after the old pack is
## moved aside, so the rename finds nothing to move. The installer puts the old
## pack back itself.
func _failed_move_in() -> void:
	var tag: String = "the move in fails"
	_reset()
	if not _install_old():
		check(false, "[%s] the old pack is installed first" % tag)
		return
	_take_copy_at_aside = true
	var r: Dictionary = FlyConnectomeScript.install_bundled_pack(NEW_SRC, _at)
	_hook_off()
	check(not bool(r.ok) and String(r.why).contains("cannot move") and String(r.why).contains("the old pack is back in place"),
		"[%s] the installer says so and puts the old pack back (%s)" % [tag, String(r.why)])
	_usable(tag, OLD_N)
	check(FlyConnectomeScript.recover_bundled_install(NEW_SRC) == "", "[%s] nothing is left half done for the next start" % tag)
	var next: Dictionary = FlyConnectomeScript.install_bundled_pack(NEW_SRC)
	check(bool(next.ok) and bool(next.copied), "[%s] the next start's install copies the new pack (%s)" % [tag, str(next)])
	_usable(tag + ", after the install", NEW_N)
