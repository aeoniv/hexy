@tool
extends EditorPlugin

## Ships the MNN AAR (built from `android_plugin/ixmnn`) into the Android
## export. Unlike the mesh plugin there is no Maven dependency to declare:
## MNN publishes no artifact at all, so its .so files ride inside this AAR's
## own jni/ folder. Runtime half is `scripts/logic/voice/mnn_runtime.gd`.

var _export_plugin: IxMnnExportPlugin

func _enter_tree() -> void:
	_export_plugin = IxMnnExportPlugin.new()
	add_export_plugin(_export_plugin)

func _exit_tree() -> void:
	remove_export_plugin(_export_plugin)
	_export_plugin = null

class IxMnnExportPlugin extends EditorExportPlugin:
	var _keep_export_debug := false

	func _export_begin(_features: PackedStringArray, is_debug: bool, _path: String, _flags: int) -> void:
		_keep_export_debug = is_debug

	func _export_file(path: String, _type: String, _features: PackedStringArray) -> void:
		if path == "res:" + "//scripts/integration/keep_probe.gd" and not _keep_export_debug:
			skip()

	func _get_name() -> String:
		return "IxMnn"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_android_libraries(_platform: EditorExportPlatform,
			debug: bool) -> PackedStringArray:
		if debug:
			return PackedStringArray(["ixmnn/bin/debug/ixmnn-debug.aar"])
		return PackedStringArray(["ixmnn/bin/release/ixmnn-release.aar"])

	func _get_android_dependencies(_platform: EditorExportPlatform,
			_debug: bool) -> PackedStringArray:
		return PackedStringArray(["androidx.core:core-ktx:1.15.0"])

	## The fly brain (scripts/logic/brain/fly_*.gd) reads the accelerometer
	## and gyroscope for the giant-fiber reflex and the heading ring. It is
	## native GDScript, not a plugin, so its manifest needs ride here.
	##
	## No HIGH_SAMPLING_RATE_SENSORS (the original declared it here): no reader
	## samples above 200 Hz, so the port asks for nothing it does not use
	## (build-order step B2; tests/android/test_android_manifest.gd).
	func _get_android_manifest_element_contents(_platform: EditorExportPlatform,
			_debug: bool) -> String:
		return """
		<uses-feature android:name="android.hardware.sensor.accelerometer" android:required="true" />
		<uses-feature android:name="android.hardware.sensor.gyroscope" android:required="false" />
		"""
