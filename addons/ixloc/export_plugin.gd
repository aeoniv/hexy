@tool
extends EditorPlugin

## Ships the location AAR (built from `android_plugin/ixloc`) into the Android
## export, declares its Maven dependency (play-services-location) so Godot's own
## Gradle build resolves it, and declares coarse location. Runtime half is
## `scripts/logic/senses/adapters/ixloc_adapter.gd`; off Android there is no
## place, and it reads absent.

var _export_plugin: IxLocExportPlugin

func _enter_tree() -> void:
	_export_plugin = IxLocExportPlugin.new()
	add_export_plugin(_export_plugin)

func _exit_tree() -> void:
	remove_export_plugin(_export_plugin)
	_export_plugin = null

class IxLocExportPlugin extends EditorExportPlugin:
	func _get_name() -> String:
		return "IxLoc"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_android_libraries(_platform: EditorExportPlatform,
			debug: bool) -> PackedStringArray:
		if debug:
			return PackedStringArray(["ixloc/bin/debug/ixloc-debug.aar"])
		return PackedStringArray(["ixloc/bin/release/ixloc-release.aar"])

	## Without this, Godot's Gradle bundles only the plugin's own classes and
	## FusedLocationProvider is missing at runtime — the same trap IxMesh
	## documents for Nearby.
	func _get_android_dependencies(_platform: EditorExportPlatform,
			_debug: bool) -> PackedStringArray:
		return PackedStringArray([
			"com.google.android.gms:play-services-location:21.3.0",
			"androidx.core:core-ktx:1.15.0",
		])

	func _get_android_dependencies_maven_repos(_platform: EditorExportPlatform,
			_debug: bool) -> PackedStringArray:
		return PackedStringArray([
			"https://maven.google.com",
			"https://repo1.maven.org/maven2",
		])

	## THE ONE PLACE ACCESS_COARSE_LOCATION AND ACCESS_FINE_LOCATION ARE DECLARED, both
	## uncapped (build-order step B3, D33; gd6 build 750: a place skill's 50 m circle needs a
	## precise fix: coarse snapped two phones side by side 2 km apart). COARSE is asked by
	## the shell's Allow all; FINE only when the person opens the loc card, once (the original
	## D:/GitHub/hexy declares FINE here the same way). Background location is never declared.
	## (ixmesh no longer declares its own capped FINE line: one line, uncapped, here.)
	func _get_android_manifest_element_contents(_platform: EditorExportPlatform,
			_debug: bool) -> String:
		return """
		<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION" />
		<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />
		"""
