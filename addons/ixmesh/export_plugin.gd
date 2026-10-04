@tool
extends EditorPlugin

## Ships the mesh AAR (built from `android_plugin/ixmesh`) into the Android
## export, declares its Maven dependency (play-services-nearby) so Godot's own
## Gradle build resolves it, and declares the permissions Nearby needs. Runtime
## half is `scripts/logic/mesh/mesh_peer.gd` (step B6); there is no fallback
## off Android: the mesh is absent there and says so.

var _export_plugin: IxMeshExportPlugin

func _enter_tree() -> void:
	_export_plugin = IxMeshExportPlugin.new()
	add_export_plugin(_export_plugin)

func _exit_tree() -> void:
	remove_export_plugin(_export_plugin)
	_export_plugin = null

class IxMeshExportPlugin extends EditorExportPlugin:
	func _get_name() -> String:
		return "IxMesh"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_android_libraries(_platform: EditorExportPlatform,
			debug: bool) -> PackedStringArray:
		if debug:
			return PackedStringArray(["ixmesh/bin/debug/ixmesh-debug.aar"])
		return PackedStringArray(["ixmesh/bin/release/ixmesh-release.aar"])

	## Without this, Godot's Gradle bundles only the plugin's own classes and
	## Nearby Connections is missing at runtime — the trap the avatar repo's
	## brain plugin hit with MediaPipe.
	func _get_android_dependencies(_platform: EditorExportPlatform,
			_debug: bool) -> PackedStringArray:
		return PackedStringArray([
			"com.google.android.gms:play-services-nearby:19.3.0",
			"androidx.core:core-ktx:1.15.0",
		])

	func _get_android_dependencies_maven_repos(_platform: EditorExportPlatform,
			_debug: bool) -> PackedStringArray:
		return PackedStringArray([
			"https://maven.google.com",
			"https://repo1.maven.org/maven2",
		])

	## WHAT NEARBY NEEDS ON EACH ANDROID VERSION (step B6), each declared here
	## and nowhere else, uncapped, each named with its reason in
	## tests/android/test_android_manifest.gd:
	##   BLUETOOTH_ADVERTISE, BLUETOOTH_CONNECT   Android 12+: to be found by and
	##       to link with the phones near (the "Nearby devices" group, one dialog);
	##   BLUETOOTH_SCAN, neverForLocation        Android 12+: to find them; the
	##       flag says no place is read from the scan, and without it Nearby
	##       refuses to discover on Android 13+ unless location is granted;
	##   NEARBY_WIFI_DEVICES, neverForLocation   Android 13+: the Wi-Fi radio
	##       directly between phones, same group, same flag;
	##   ACCESS_WIFI_STATE, CHANGE_WIFI_STATE    no dialog: Nearby reads and
	##       switches the Wi-Fi radio for a direct link between two phones;
	##   ACCESS_NETWORK_STATE                    no dialog: play-services-nearby's
	##       own manifest asks for it; declared here so it is named once.
	## Never ACCESS_FINE_LOCATION (D33): on Android 11 and older Nearby needs it,
	## so there the mesh says it is absent (IxMesh.kt). Never background
	## location, never the legacy BLUETOOTH / BLUETOOTH_ADMIN (Android 11 and
	## older only, where the mesh does not run).
	## The neverForLocation flags are load-bearing, not decoration (verified on a
	## Fold 4, API 35, in the original: without them startDiscovery() fails with
	## MISSING_PERMISSION_ACCESS_COARSE_LOCATION).
	func _get_android_manifest_element_contents(_platform: EditorExportPlatform,
			_debug: bool) -> String:
		return """
		<uses-permission android:name="android.permission.BLUETOOTH_ADVERTISE" />
		<uses-permission android:name="android.permission.BLUETOOTH_CONNECT" />
		<uses-permission android:name="android.permission.BLUETOOTH_SCAN"
			android:usesPermissionFlags="neverForLocation" />
		<uses-permission android:name="android.permission.ACCESS_WIFI_STATE" />
		<uses-permission android:name="android.permission.CHANGE_WIFI_STATE" />
		<uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />
		<uses-permission android:name="android.permission.NEARBY_WIFI_DEVICES"
			android:usesPermissionFlags="neverForLocation" />
		"""

	## (B6) play-services-nearby brings an exported service for exposure
	## notifications (COVID-era), which Hexy never uses: it is taken out of the
	## merged manifest, so nothing the app does not run can be reached from
	## outside it.
	func _get_android_manifest_application_element_contents(_platform: EditorExportPlatform,
			_debug: bool) -> String:
		return """
		<service android:name="com.google.android.gms.nearby.exposurenotification.WakeUpService" tools:node="remove" />
		"""
