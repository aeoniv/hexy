class_name BodyAdapter
extends PluginAdapter

## THE ONE DOOR TO `IxBody` — faces, poses, hands, gestures and the object
## detector — three seams open this one plugin (`body_sense`, `pose_sense`,
## `world_sense`) and each wears its own backend name over it.
##
## It knows the name and the two engine calls that use it, and nothing else.
## Everything shared — the absent line, the version handshake, the degrade, the
## two honest questions — is in `plugin_adapter.gd`.

const SINGLETON := "IxBody"


func singleton_name() -> String:
	return SINGLETON


## (port batch 2) THE PORT'S DOOR. The singleton is the one the port's shell already
## handshook against the port's plugin (IxBodyAdapter.REQUIRES, HandIns) and handed to
## IxBodyAdapter.native; the original seam's own NEEDS string names an older aar, so the
## handshake is not repeated here (needs is cleared in _init).
const PortAdapterScript = preload("res://scripts/logic/senses/adapters/ixbody_adapter.gd")


func _init(p_needs: String = "", p_tag: String = "", p_real: String = "",
		p_mock: String = "") -> void:
	super("", p_tag, p_real, p_mock)


func present() -> bool:
	return PortAdapterScript.native != null


func fetch() -> Object:
	return PortAdapterScript.native
