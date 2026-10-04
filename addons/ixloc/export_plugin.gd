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

	## THE ONE PLACE ACCESS_COARSE_LOCATION IS DECLARED, uncapped, and the only
	## location permission Hexy declares (build-order step B3, D33): place is
	## used to tell a place never visited, which a coarse fix tells. FINE and
	## background location are never declared (the original declared FINE here;
	## tests/android/test_android_manifest.gd refuses both). The permission is
	## asked only by the shell's Allow all, in its one request for every
	## declared permission; IxLoc.kt only checks the grant.
	func _get_android_manifest_element_contents(_platform: EditorExportPlatform,
			_debug: bool) -> String:
		return """
		<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION" />
		"""
