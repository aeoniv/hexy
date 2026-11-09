class_name CapAdapter
extends PluginAdapter

## THE ONE DOOR TO `IxCap` — the capture deck: record, stop, export.
##
## It knows the name and the two engine calls that use it, and nothing else.
## Everything shared — the absent line, the version handshake, the degrade, the
## two honest questions — is in `plugin_adapter.gd`.

const SINGLETON := "IxCap"


func singleton_name() -> String:
	return SINGLETON


## (port batch 2) THE PORT'S DOOR. The singleton is the one the port's shell already
## handshook against the port's plugin (IxCapAdapter.REQUIRES, HandIns) and handed to
## IxCapAdapter.native; the original seam's own NEEDS string names an older aar, so the
## handshake is not repeated here (needs is cleared in _init).
const PortAdapterScript = preload("res://scripts/logic/senses/adapters/ixcap_adapter.gd")


func _init(p_needs: String = "", p_tag: String = "", p_real: String = "",
		p_mock: String = "") -> void:
	super("", p_tag, p_real, p_mock)


func present() -> bool:
	return PortAdapterScript.native != null


func fetch() -> Object:
	return PortAdapterScript.native
