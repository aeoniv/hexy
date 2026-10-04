extends RefCounted
## (s7) Every file a ring may write, pointed at this test's own user:// paths
## (skills, practice log, leave, needs snapshot, config drawer, identity; B3:
## the consents and the places visited), so
## no test touches the defaults a person's install uses. clean() removes them
## and puts the defaults back.

const ActionsScript = preload("res://scripts/integration/actions.gd")
const ConfigScript = preload("res://scripts/integration/config.gd")
const IdentityScript = preload("res://scripts/logic/mesh/identity.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")


static func paths(tag: String) -> Array:
	var p: Array = []
	# (B1 slice 3) the app installs its brain pack on launch: into this test's
	# own folder, removed by clean(), never the profile's user://models.
	pack_root(tag)
	ActionsScript.skills_path = _p(p, "user://t_%s_skills.json" % tag)
	ActionsScript.practice_path = _p(p, "user://t_%s_practice.json" % tag)
	ActionsScript.leave_path = _p(p, "user://t_%s_leave.json" % tag)
	ActionsScript.needs_path = _p(p, "user://t_%s_needs.json" % tag)
	ConfigScript.save_path = _p(p, "user://t_%s.cfg" % tag)
	IdentityScript.config_path = _p(p, "user://t_%s_identity.cfg" % tag)
	Consents.set_path(_p(p, "user://t_%s_consents.json" % tag))
	ActionsScript.places_path = _p(p, "user://t_%s_places.json" % tag)
	return p


## Only the brain pack's install folder (for a test that boots the app but
## keeps its own other paths): the app's first-launch copy lands under
## user://t_<tag>_models, which clean_pack() removes.
static func pack_root(tag: String) -> void:
	FlyConnectomeScript.bundled_install_root = "user://t_%s_models" % tag


static func clean_pack() -> void:
	var root: String = FlyConnectomeScript.bundled_install_root
	if root != "user://models":
		FlyConnectomeScript._remove_dir(root.path_join(FlyConnectomeScript.PACK_DIR_NAME) + FlyConnectomeScript.PART_SUFFIX)
		FlyConnectomeScript._remove_dir(root.path_join(FlyConnectomeScript.PACK_DIR_NAME) + FlyConnectomeScript.OLD_SUFFIX)
		FlyConnectomeScript._remove_dir(root.path_join(FlyConnectomeScript.PACK_DIR_NAME))
		DirAccess.remove_absolute(ProjectSettings.globalize_path(root))
	FlyConnectomeScript.bundled_install_root = "user://models"


static func _p(list: Array, path: String) -> String:
	list.append(path)
	return path


static func clean(list: Array) -> void:
	for p in list:
		for f in [p, p + ".bak", p + ".tmp"]:
			if FileAccess.file_exists(f):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
	clean_pack()
	ActionsScript.skills_path = "user://skills.json"
	ActionsScript.practice_path = "user://practice_log.json"
	ActionsScript.leave_path = "user://leave.json"
	ActionsScript.needs_path = "user://needs.json"
	ConfigScript.save_path = ConfigScript.SAVE_PATH
	IdentityScript.config_path = IdentityScript.CONFIG_PATH
	Consents.set_path("")
	ActionsScript.places_path = "user://places.json"
