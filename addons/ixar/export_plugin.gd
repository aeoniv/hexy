@tool
extends EditorPlugin

## Ships the IxAr AAR (android_plugin/ixar) and ARCore. Runtime half:
## scripts/logic/lens/ar_room.gd. AR is OPTIONAL (manifest meta-data in the AAR).

var _export_plugin: IxArExportPlugin

func _enter_tree() -> void:
	_export_plugin = IxArExportPlugin.new()
	add_export_plugin(_export_plugin)

func _exit_tree() -> void:
	remove_export_plugin(_export_plugin)
	_export_plugin = null

class IxArExportPlugin extends EditorExportPlugin:
	func _get_name() -> String:
		return "IxAr"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_android_libraries(_platform: EditorExportPlatform,
			debug: bool) -> PackedStringArray:
		if debug:
			return PackedStringArray(["ixar/bin/debug/ixar-debug.aar"])
		return PackedStringArray(["ixar/bin/release/ixar-release.aar"])

	## Must match android_plugin/ixar/build.gradle.kts.
	func _get_android_dependencies(_platform: EditorExportPlatform,
			_debug: bool) -> PackedStringArray:
		return PackedStringArray(["com.google.ar:core:1.48.0", "androidx.core:core-ktx:1.15.0"])

	func _get_android_dependencies_maven_repos(_platform: EditorExportPlatform,
			_debug: bool) -> PackedStringArray:
		return PackedStringArray(["https://maven.google.com"])

	## No permission here: CAMERA has one home, addons/ixbody/export_plugin.gd.
	func _get_android_manifest_element_contents(_platform: EditorExportPlatform,
			_debug: bool) -> String:
		return ""
