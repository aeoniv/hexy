@tool
extends EditorPlugin

## Ships the voice AAR (built from `android_plugin/ixvoice`) into the Android
## export and declares the vibration permission. Runtime half is
## `scripts/logic/senses/adapters/ixvoice_adapter.gd` (IxVoiceAdapter), which
## reads absent off Android.
##
## There is no Maven dependency to declare beyond core-ktx: `android.speech`
## is the platform, and this plugin ships no weights at all.

var _export_plugin: IxVoiceExportPlugin

func _enter_tree() -> void:
	_export_plugin = IxVoiceExportPlugin.new()
	add_export_plugin(_export_plugin)

func _exit_tree() -> void:
	remove_export_plugin(_export_plugin)
	_export_plugin = null

class IxVoiceExportPlugin extends EditorExportPlugin:
	func _get_name() -> String:
		return "IxVoice"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_android_libraries(_platform: EditorExportPlatform,
			debug: bool) -> PackedStringArray:
		if debug:
			return PackedStringArray(["ixvoice/bin/debug/ixvoice-debug.aar"])
		return PackedStringArray(["ixvoice/bin/release/ixvoice-release.aar"])

	func _get_android_dependencies(_platform: EditorExportPlatform,
			_debug: bool) -> PackedStringArray:
		return PackedStringArray([
			"androidx.core:core-ktx:1.15.0",
		])

	func _get_android_dependencies_maven_repos(_platform: EditorExportPlatform,
			_debug: bool) -> PackedStringArray:
		return PackedStringArray([
			"https://maven.google.com",
			"https://repo1.maven.org/maven2",
		])

	## (port pv1) RECORD_AUDIO IS NOT DECLARED HERE. The original declared it
	## here, once; the port already declares it once, in export_presets.cfg
	## (permissions/record_audio), for ixmnn's microphone (build-order B2), and
	## the rule is one declaration per permission: the manifest merger merges
	## attributes as well as names, so a second declaration anywhere silently
	## changes what the merged manifest asks for. The ear, the chirp clock and
	## ixmnn read that one declaration (tests/android/test_android_manifest.gd).
	##
	## Declaring the permission is not the same as holding it. IxVoice only
	## checks the grant (has_mic_permission); the one request is the shell's
	## Allow all (scripts/integration/actions.gd).
	##
	## THE ONE PLACE android.permission.VIBRATE IS DECLARED (Phase 13).
	## The six-pulse haptic codec lives in this same plugin (see Pulse.kt for
	## why), so its permission is declared here, once, uncapped. It is a NORMAL
	## permission: it is granted at install and there is no runtime dialog and
	## no consent switch in front of it -- a buzz is not a recording.
	## tools/patch_android_manifest.py is NOT touched: it patches the export
	## TEMPLATE's activity attributes (launchMode, configChanges), which is a
	## different manifest and a different problem; permissions belong to the
	## plugin that uses them.
	func _get_android_manifest_element_contents(_platform: EditorExportPlatform,
			_debug: bool) -> String:
		return """
		<uses-permission android:name="android.permission.VIBRATE" />
		"""
