extends RefCounted
## (s7) Every file a ring may write, pointed at this test's own user:// paths
## (skills, practice log, leave, needs snapshot, config drawer, identity), so
## no test touches the defaults a person's install uses. clean() removes them
## and puts the defaults back.

const ActionsScript = preload("res://scripts/integration/actions.gd")
const ConfigScript = preload("res://scripts/integration/config.gd")
const IdentityScript = preload("res://scripts/logic/mesh/identity.gd")


static func paths(tag: String) -> Array:
	var p: Array = []
	ActionsScript.skills_path = _p(p, "user://t_%s_skills.json" % tag)
	ActionsScript.practice_path = _p(p, "user://t_%s_practice.json" % tag)
	ActionsScript.leave_path = _p(p, "user://t_%s_leave.json" % tag)
	ActionsScript.needs_path = _p(p, "user://t_%s_needs.json" % tag)
	ConfigScript.save_path = _p(p, "user://t_%s.cfg" % tag)
	IdentityScript.config_path = _p(p, "user://t_%s_identity.cfg" % tag)
	return p


static func _p(list: Array, path: String) -> String:
	list.append(path)
	return path


static func clean(list: Array) -> void:
	for p in list:
		for f in [p, p + ".bak", p + ".tmp"]:
			if FileAccess.file_exists(f):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
	ActionsScript.skills_path = "user://skills.json"
	ActionsScript.practice_path = "user://practice_log.json"
	ActionsScript.leave_path = "user://leave.json"
	ActionsScript.needs_path = "user://needs.json"
	ConfigScript.save_path = ConfigScript.SAVE_PATH
	IdentityScript.config_path = IdentityScript.CONFIG_PATH
