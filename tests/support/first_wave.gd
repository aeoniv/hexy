extends RefCounted
## (b205 A4) FIRST CONTACT'S WAVE in a test: the wave that asks the birth, with the command
## store and the gesture map pointed at a scratch folder (never the profile, never shared with
## the next test), put back after.
const Commands := preload("res://scripts/logic/body/commands.gd")
const RemoteMap := preload("res://scripts/logic/body/remote_map.gd")
const Scratch := preload("res://tests/support/scratch.gd")


static func wave(m: Object) -> void:
	var dir: String = Scratch.make("wave")
	var keep_c: String = Commands.path
	var keep_r: String = RemoteMap.path
	Commands.path = dir.path_join("commands.json")
	RemoteMap.path = dir.path_join("remote.json")
	Commands.reset_cache()
	RemoteMap.reset_cache()
	m.call("command_found", "wave")
	Commands.path = keep_c
	RemoteMap.path = keep_r
	Commands.reset_cache()
	RemoteMap.reset_cache()
	Scratch.remove(dir)
