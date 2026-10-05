@tool
extends EditorPlugin

## Ships the HexCam capture AAR (built from `android_plugin/ixcap`) into the
## Android export and declares its Maven dependencies so Godot's own Gradle
## build resolves them. Runtime half is `scripts/voice/cam_deck.gd`, which falls
## back to a recording stub off Android.

var _export_plugin: IxCapExportPlugin

func _enter_tree() -> void:
	_export_plugin = IxCapExportPlugin.new()
	add_export_plugin(_export_plugin)

func _exit_tree() -> void:
	remove_export_plugin(_export_plugin)
	_export_plugin = null

class IxCapExportPlugin extends EditorExportPlugin:
	func _get_name() -> String:
		return "IxCap"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_android_libraries(_platform: EditorExportPlatform,
			debug: bool) -> PackedStringArray:
		if debug:
			return PackedStringArray(["ixcap/bin/debug/ixcap-debug.aar"])
		return PackedStringArray(["ixcap/bin/release/ixcap-release.aar"])

	## The versions must match android_plugin/ixcap/build.gradle.kts exactly AND
	## ixbody's, which declares the same three CameraX artifacts. Two CameraX
	## versions in one APK is the dual-registry crash ix64-avatar paid for once:
	## Gradle resolves the conflict silently and the loser's native symbols go
	## missing at runtime, with no build error anywhere.
	func _get_android_dependencies(_platform: EditorExportPlatform,
			_debug: bool) -> PackedStringArray:
		return PackedStringArray([
			"androidx.camera:camera-core:1.4.1",
			"androidx.camera:camera-camera2:1.4.1",
			"androidx.camera:camera-lifecycle:1.4.1",
			"androidx.camera:camera-video:1.4.1",
			"androidx.core:core-ktx:1.15.0",
		])

	func _get_android_dependencies_maven_repos(_platform: EditorExportPlatform,
			_debug: bool) -> PackedStringArray:
		return PackedStringArray([
			"https://maven.google.com",
			"https://repo1.maven.org/maven2",
		])

	## THIS PLUGIN DECLARES NO PERMISSION, DELIBERATELY.
	##
	## android.permission.CAMERA is declared in addons/ixbody/export_plugin.gd
	## and nowhere else. The manifest merger merges ATTRIBUTES as well as names,
	## so a second declaration here — even an identical one — is one refactor
	## away from being the bug that capped ACCESS_FINE_LOCATION at API 32 and
	## cost Phase 3 a release. HexCam uses the back camera and body sense the
	## front, but it is ONE Android permission and it has ONE home.
	##
	## There is no RECORD_AUDIO here either, and that is a product decision
	## rather than an oversight: HexCam records no audio track (see IxCap.record
	## — `prepareRecording` is deliberately not `withAudioEnabled`), because the
	## reconstruction is geometric, the clock comes from the chirp, and the
	## microphone may still be wanted by chirp_sense during a take.
	func _get_android_manifest_element_contents(_platform: EditorExportPlatform,
			_debug: bool) -> String:
		return ""
