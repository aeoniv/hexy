extends SceneTree
## (b185) The Gemini key in the Android Keystore (a stand-in vault with IxBody's ixbody/8
## seam): set, read back after a restart, an old user:// file migrated and deleted, forget
## clears it; the key never appears in the file system or in printed proof.
const Online := preload("res://scripts/integration/online_llm.gd")
const Scratch := preload("res://tests/support/scratch.gd")
var failures: int = 0
var checks: int = 0

func check(ok: bool, label: String) -> void:
	checks += 1
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1


class Vault extends Object:
	var box: Dictionary = {}
	func secret_put(a: String, v: String) -> bool:
		box[a] = v
		return true
	func secret_get(a: String) -> String: return String(box.get(a, ""))
	func secret_clear(a: String) -> bool:
		box.erase(a)
		return true


func _initialize() -> void:
	var dir: String = Scratch.make("vault")
	var path: String = dir.path_join("gemini.bin")
	var fake: String = "TEST_not_a_real_key_0123456789"
	# an old file from b184
	var old = Online.new(path)
	old.set_key(fake)
	old.free()
	check(FileAccess.file_exists(path), "an old b184 key file")
	var v := Vault.new()
	var o = Online.new(path, v)
	check(o.live() and not FileAccess.file_exists(path) and v.box.has("gemini"), "migrated into the keystore, the old file deleted")
	o.free()
	var o2 = Online.new(path, v)
	check(o2.live() and not FileAccess.file_exists(path), "read back from the keystore after a restart")
	o2.set_on(false)
	check(not o2.live() and not FileAccess.file_exists(path), "off, still no file")
	o2.forget()
	check(not v.box.has("gemini"), "forget clears the keystore")
	o2.free()
	v.free()
	DirAccess.remove_absolute(dir)
	print("PASS %d/%d" % [checks - failures, checks])
	quit(1 if failures > 0 else 0)
