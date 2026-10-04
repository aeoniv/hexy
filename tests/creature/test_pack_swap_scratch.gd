extends "res://tests/integration/test_pack_swap.gd"
## run1.sh sets TEMP/TMP to the shared build temp, outside this slice's write
## roots. Run the unchanged pack-swap regression with Scratch.make() under
## this worktree's existing build folder instead. Only this process changes.
func _initialize() -> void:
	var base: String = ProjectSettings.globalize_path("res://build")
	OS.set_environment("TMP", base)
	OS.set_environment("TEMP", base)
	OS.set_environment("TMPDIR", base)
	super._initialize()
