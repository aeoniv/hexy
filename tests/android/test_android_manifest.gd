extends SceneTree
## THE MERGED MANIFEST, READ BY ATTRIBUTE (build-order step B2, slice 2; its
## half of AC-P1d; the single-requester half lands in B3, the whole check in
## B13).
##
## The rule (contracts.json invariants.permissions.manifest): every permission
## in the final, merged Android manifest that raises a system dialog maps to a
## reader that ships in this build, and the reverse; the normal permissions are
## exactly the named allow-list; each permission is declared in exactly one
## place; no maxSdkVersion caps one but where its row in READERS names the
## cap (b6w: the mesh's three of Android 10 and 11); never activity recognition, background
## location, storage or HIGH_SAMPLING_RATE_SENSORS; B13 permits only the
## connectedDevice keep service and its notification. What "ships" means is read, not restated: a
## plugin ships when project.godot turns it on (ixmnn from B2, ixloc from B3,
## ixmesh from B6), so this test moves with the steps without an edit.
##
## And one activity in one task: the GodotApp activity is singleTask with the
## full configChanges list (tools/patch_android_manifest.py), so a relaunch
## from recents while the old copy closes cannot build a second instance.
##
## TWO HALVES.
##   1. The source half runs everywhere, in the gate: where each permission is
##      declared, with which attributes, and what the turned-on plugins add.
##   2. The merged half reads the manifest packaged INSIDE the built APK (the
##      binary AndroidManifest.xml the phone reads, extracted with aapt2 by
##      tools/android/apk_manifest.py), never a Gradle intermediate, so a
##      permission added at packaging cannot escape. The APK is HEXY_APK, or
##      the one tools/android/export_apk.sh last built
##      (build/android/last_apk.txt). The export script runs this file with
##      HEXY_REQUIRE_MERGED=1, where no APK (or no aapt2) is a FAIL, not a
##      skip. In the gate, absent is a SKIP line.
##
## The enabled set is not fixed here: the rules follow project.godot, and the
## checker is shown on fixtures for every set of plugins B3 and B6 may turn on.
##
## (B3) Coarse place ships (ixloc on): ACCESS_COARSE_LOCATION, and (gd6, build 750)
## ACCESS_FINE_LOCATION once, uncapped, asked only on the loc card; never background location. And nothing rides in unnamed: every
## component and meta-data line of the merged manifest is named in ENTRIES,
## with who brings it and why it may stay; play-services-location (ixloc)
## brings two of its own (GoogleApiActivity and the Play services version),
## allowed only while ixloc is on.
##
## (B6) The mesh ships (ixmesh on): exactly the permissions Nearby needs on each
## Android version, each with its flags and its reason in READERS --
## the Nearby devices group (BLUETOOTH_ADVERTISE, BLUETOOTH_CONNECT,
## BLUETOOTH_SCAN neverForLocation; NEARBY_WIFI_DEVICES neverForLocation from
## Android 13) and three with no dialog (ACCESS_WIFI_STATE, CHANGE_WIFI_STATE,
## ACCESS_NETWORK_STATE). Never background location.
## (b6w, D89) Android 10 and 11 link too: Nearby rides on precise location
## there, so ixmesh declares ACCESS_FINE_LOCATION with maxSdkVersion 30 (and
## the legacy BLUETOOTH and BLUETOOTH_ADMIN, no dialog, same cap). The cap is
## the rule: the same line without it is refused, so no phone on Android 12 or
## newer ever holds precise location (coarse place stays coarse, D33).
## play-services-nearby's exposure-notification service is removed
## (addons/ixmesh/export_plugin.gd); the Play services entries it shares with
## play-services-location may come with either plugin.

const AndroidXml := preload("res://tests/android/support/android_xml.gd")
const Plugins := preload("res://tests/android/support/plugin_sources.gd")
## The dump handed to apk_manifest.py is written in this test's own scratch
## folder (a new folder under the system temp folder, removed at the end),
## never in the Godot user folder, which is the real profile outside the gate.
const Scratch := preload("res://tests/support/scratch.gd")

const APK_TOOL := "res://tools/android/apk_manifest.py"
const LAST_APK := "res://build/android/last_apk.txt"
## aapt2's dump of the manifest packaged in the B2 debug APK (ixmnn on).
const XMLTREE_FIXTURE := "res://tests/android/fixtures/aapt2_xmltree_b2_apk.txt"
const AP := "android.permission."

## Every permission Hexy may ask for, the reader that needs it and the one
## place it is declared. plugin "" = no plugin, the app itself.
## dialog = it raises a system dialog (a "dangerous" permission).
const READERS: Dictionary = {
	"android.permission.RECORD_AUDIO": {"dialog": true, "plugin": "ixmnn|ixvoice",
		"declared_in": "export_presets.cfg",
		"reader": "the microphone, during a sound skill or a shared act (ixmnn AudioCapture, D34); (pv1) ixvoice's ear and chirp clock read the same one declaration"},
	"android.permission.INTERNET": {"dialog": false, "plugin": "",
		"declared_in": "export_presets.cfg",
		"reader": "the model's one download (D40)"},
	"android.permission.FOREGROUND_SERVICE": {"dialog": false, "plugin": "ixmnn",
		"declared_in": "android_plugin/ixmnn/src/main/AndroidManifest.xml",
		"reader": "the off-screen keep service"},
	"android.permission.FOREGROUND_SERVICE_CONNECTED_DEVICE": {"dialog": false, "plugin": "ixmnn",
		"declared_in": "android_plugin/ixmnn/src/main/AndroidManifest.xml",
		"reader": "the off-screen keep service for the mesh radios"},
	"android.permission.ACTIVITY_RECOGNITION": {"dialog": true, "plugin": "ixmnn",
		"declared_in": "android_plugin/ixmnn/src/main/AndroidManifest.xml",
		"reader": "(sf5) the phone's own step detector, on screen (IxMnn step_events): the steps and cadence a rhythm keeps"},
	"android.permission.POST_NOTIFICATIONS": {"dialog": true, "plugin": "ixmnn",
		"declared_in": "android_plugin/ixmnn/src/main/AndroidManifest.xml",
		"reader": "the keep service's ongoing notification"},
	"android.permission.ACCESS_COARSE_LOCATION": {"dialog": true, "plugin": "ixloc",
		"declared_in": "addons/ixloc/export_plugin.gd", "reader": "coarse place (D33)"},
	"android.permission.BLUETOOTH_ADVERTISE": {"dialog": true, "plugin": "ixmesh",
		"declared_in": "addons/ixmesh/export_plugin.gd",
		"reader": "the mesh (D35): to be found by the phones near, Android 12+ (Nearby devices)"},
	"android.permission.BLUETOOTH_CONNECT": {"dialog": true, "plugin": "ixmesh",
		"declared_in": "addons/ixmesh/export_plugin.gd",
		"reader": "the mesh (D35): to link with them, Android 12+ (Nearby devices)"},
	"android.permission.BLUETOOTH_SCAN": {"dialog": true, "plugin": "ixmesh",
		"declared_in": "addons/ixmesh/export_plugin.gd",
		"reader": "the mesh (D35): to find them, Android 12+ (Nearby devices); no place read from the scan",
		"flags": "neverForLocation"},
	"android.permission.NEARBY_WIFI_DEVICES": {"dialog": true, "plugin": "ixmesh",
		"declared_in": "addons/ixmesh/export_plugin.gd",
		"reader": "the mesh (D35): the Wi-Fi radio directly between phones, Android 13+ (Nearby devices); no place read",
		"flags": "neverForLocation"},
	"android.permission.ACCESS_WIFI_STATE": {"dialog": false, "plugin": "ixmesh",
		"declared_in": "addons/ixmesh/export_plugin.gd",
		"reader": "the mesh (D35): Nearby reads the Wi-Fi radio's state for a direct link"},
	"android.permission.CHANGE_WIFI_STATE": {"dialog": false, "plugin": "ixmesh",
		"declared_in": "addons/ixmesh/export_plugin.gd",
		"reader": "the mesh (D35): Nearby switches the Wi-Fi radio for a direct link between two phones"},
	"android.permission.ACCESS_NETWORK_STATE": {"dialog": false, "plugin": "ixmesh",
		"declared_in": "addons/ixmesh/export_plugin.gd",
		"reader": "the mesh (D35): play-services-nearby's own manifest asks for it; named once here"},
	# (pv1) the original's plugins carried: ixvoice, ixbody.
	"android.permission.VIBRATE": {"dialog": false, "plugin": "ixvoice",
		"declared_in": "addons/ixvoice/export_plugin.gd",
		"reader": "the six-line haptic pulse (ixvoice Pulse.kt: pulse_hexagram, pulse_line, pulse_tick)"},
	"android.permission.CAMERA": {"dialog": true, "plugin": "ixbody|ixcap",
		"declared_in": "addons/ixbody/export_plugin.gd",
		"reader": "the front camera's face, posture and hands, the back camera's look and finder (ixbody IxBody.kt, IxFinder.kt; IxBodyAdapter); (pv3) silent takes via IxCapAdapter / IxCap.prepare_lens and record"},
	# (b6w, D89) Android 10 and 11 only: each capped at API 30 ("max_sdk").
	# (gd6, build 750) precise place for the loc card's circle, asked when it opens; the mesh on
	# Android 10 and 11 rides on the same line (D89)
	"android.permission.ACCESS_FINE_LOCATION": {"dialog": true, "plugin": "ixloc",
		"declared_in": "addons/ixloc/export_plugin.gd",
		"reader": "a place skill's circle (the loc card asks it once, IxLocAdapter.set_high while open); Nearby on Android 10 and 11 (D89)"},
	"android.permission.BLUETOOTH": {"dialog": false, "plugin": "ixmesh",
		"declared_in": "addons/ixmesh/export_plugin.gd", "max_sdk": "30",
		"reader": "the mesh (D35) on Android 10 and 11: the Bluetooth radio Nearby uses there"},
	"android.permission.BLUETOOTH_ADMIN": {"dialog": false, "plugin": "ixmesh",
		"declared_in": "addons/ixmesh/export_plugin.gd", "max_sdk": "30",
		"reader": "the mesh (D35) on Android 10 and 11: Nearby switches the Bluetooth radio there"},
}
## (B6) The Nearby devices group: what Allow all must ask for once the mesh ships.
const NEARBY_DEVICES: PackedStringArray = ["android.permission.BLUETOOTH_ADVERTISE",
	"android.permission.BLUETOOTH_CONNECT", "android.permission.BLUETOOTH_SCAN",
	"android.permission.NEARBY_WIFI_DEVICES"]

## Never in Hexy's manifest, with the reason.
const NEVER: Dictionary = {
	# (sf5) ACTIVITY_RECOGNITION left this list: the step detector reads it (READERS)
	"android.permission.ACCESS_BACKGROUND_LOCATION": "never: background location",
	"android.permission.READ_EXTERNAL_STORAGE": "never: storage (a song is picked with the phone's file picker)",
	"android.permission.WRITE_EXTERNAL_STORAGE": "never: storage",
	"android.permission.MANAGE_EXTERNAL_STORAGE": "never: storage",
	"android.permission.READ_MEDIA_AUDIO": "never: storage",
	"android.permission.READ_MEDIA_IMAGES": "never: storage",
	"android.permission.READ_MEDIA_VIDEO": "never: storage",
	"android.permission.HIGH_SAMPLING_RATE_SENSORS": "no reader samples above 200 Hz",
}

## All other foreground-service types remain outside this slice.
const LATER: Dictionary = {
	"android.permission.FOREGROUND_SERVICE_MICROPHONE": "B13 later slice",
	"android.permission.FOREGROUND_SERVICE_LOCATION": "B13 later slice",
	"android.permission.FOREGROUND_SERVICE_DATA_SYNC": "B13 later slice",
	"android.permission.FOREGROUND_SERVICE_HEALTH": "B13 later slice",
	# (pv1) CAMERA and VIBRATE left this list: ixbody's camera and ixvoice's
	# pulse read them (READERS).
}

## (B3) Every activity, alias, service, receiver, provider and meta-data line
## the merged manifest may hold (plugin meta-data aside: the plugin rule
## below), with the module that brings it ("" = Godot's template or the
## androidx libraries every build carries) and why it may stay.
const ENTRIES: Dictionary = {
	"com.ix64.hexy.mnn.HexyKeepService": {"by": "ixmnn", "why": "the one connectedDevice foreground service"},
	"com.godot.game.GodotApp": {"by": "", "why": "the app's one activity (Godot's template)"},
	"com.godot.game.GodotAppLauncher": {"by": "", "why": "that activity's launcher alias (Godot's template)"},
	"org.godotengine.godot.utils.ProcessPhoenix": {"by": "", "why": "Godot's restart-in-place activity, not exported"},
	"androidx.core.content.FileProvider": {"by": "", "why": "Godot's file provider, not exported"},
	"android.support.FILE_PROVIDER_PATHS": {"by": "", "why": "that file provider's paths"},
	"androidx.startup.InitializationProvider": {"by": "", "why": "androidx startup (core-ktx), not exported"},
	"androidx.profileinstaller.ProfileInstallerInitializer": {"by": "", "why": "androidx's profile installer, started by androidx startup"},
	"androidx.profileinstaller.ProfileInstallReceiver": {"by": "", "why": "androidx's profile installer; only a DUMP holder (the system) may send to it"},
	"org.godotengine.rendering.method": {"by": "", "why": "Godot's renderer choice"},
	"org.godotengine.editor.version": {"by": "", "why": "the Godot version that exported the app"},
	"org.godotengine.library.version": {"by": "", "why": "the Godot library version"},
	"com.google.android.gms.common.api.GoogleApiActivity": {"by": "ixloc|ixmesh",
		"why": "play-services-base, pulled in by play-services-location or play-services-nearby: where Google Play services shows its own resolution dialog; not exported; declares no permission"},
	"com.google.android.gms.version": {"by": "ixloc|ixmesh",
		"why": "play-services-base: the Play services version the app was built against"},
	# (pv1) What ixbody's Maven libraries bring (CameraX 1.4.1, MediaPipe tasks-vision 0.10.26 since pv2),
	# read from the built APK's manifest; each not exported.
	"androidx.camera.core.impl.MetadataHolderService": {"by": "ixbody|ixcap",
		"why": "CameraX (camera-core): disabled, not exported; holds the default camera config provider"},
	"androidx.camera.core.impl.MetadataHolderService.DEFAULT_CONFIG_PROVIDER": {"by": "ixbody|ixcap",
		"why": "CameraX: names Camera2Config's provider for that holder"},
	# (ixar) ARCore (optional), Room on Teach: addons/ixar, scripts/logic/lens/ar_room.gd.
	# The InstallActivity is the plugin's own install flow (not exported, singleTop, no
	# taskAffinity): the one-activity rule below stays strict for every other activity.
	"com.google.ar.core": {"by": "ixar",
		"why": "ARCore optional meta-data (Room on Teach; ar_room.gd): the app runs without ARCore"},
	"com.google.ar.core.min_apk_version": {"by": "ixar",
		"why": "ARCore: the least ARCore APK the plugin accepts (Room on Teach; ar_room.gd)"},
	"com.google.ar.core.InstallActivity": {"by": "ixar",
		"why": "ARCore's own install/update flow, started only by ixar's request_install (ar_room.gd); not exported"},
	# (pv2) datatransport's four entries left: they are in UPLOAD_ABSENT below.
}
const ENTRY_KINDS: PackedStringArray = ["activity", "activity-alias", "service", "receiver", "provider", "meta-data"]

## (pv2) NOTHING SENT TO GOOGLE. MediaPipe tasks-core brings Google's
## datatransport (its RemoteLoggingClient), whose CCT backend uploads usage
## logs over the internet; the model download is the app's only use of the
## internet (D40). tools/patch_android_manifest.py marks these for removal in
## the template's manifest, so the merged manifest registers no backend and
## no scheduler; each is a problem if it comes back.
const UPLOAD_ABSENT: Dictionary = {
	"com.google.android.datatransport.runtime.backends.TransportBackendDiscovery":
		"service: where datatransport reads its backends' registration from",
	"backend:com.google.android.datatransport.cct.CctBackendFactory":
		"meta-data: the registration of the CCT backend, the upload to Google",
	"com.google.android.datatransport.runtime.scheduling.jobscheduling.JobInfoSchedulerService":
		"service: the upload scheduler",
	"com.google.android.datatransport.runtime.scheduling.jobscheduling.AlarmManagerSchedulerBroadcastReceiver":
		"receiver: the alarm-based upload scheduler",
}

const CONFIG_TOKENS: PackedStringArray = ["screenSize", "smallestScreenSize",
	"screenLayout", "density", "orientation", "uiMode", "keyboard",
	"keyboardHidden", "navigation"]

var _fails := 0
var _checks := 0
var _py := ""
var _scratch := ""


func check(ok: bool, what: String) -> void:
	_checks += 1
	if ok:
		print("PASS: ", what)
	else:
		_fails += 1
		print("FAIL: ", what)


func _initialize() -> void:
	print("\n--- ANDROID MANIFEST (B2) ---")
	var on := Plugins.enabled()
	print("plugins turned on in project.godot: %s" % str(on))
	for exe in ["python", "python3"]:
		var o: Array = []
		if OS.execute(exe, ["--version"], o, true) == 0:
			_py = exe
			break
	_scratch = Scratch.make("android_manifest")
	check(_scratch != "" and Scratch.outside_user_folder(_scratch),
		"the test's scratch folder is a new folder outside the Godot user folder (%s)" % _scratch)
	_pv3_camera_sources()
	_source_half(on)
	_checker_catches_what_it_should(on)
	_checker_follows_any_enabled_set()
	_apk_reader_on_fixture()
	_merged_half(on)
	check(Scratch.remove(_scratch), "the test's scratch folder is removed again (%s)" % _scratch)
	print("--- %d checks, %d failures ---" % [_checks, _fails])
	quit(0 if _fails == 0 else 1)


## A rule's plugin spec ships: "" (the app) or any one of its "a|b" readers on.
static func spec_ships(spec: String, on: PackedStringArray) -> bool:
	if spec == "":
		return true
	for m in spec.split("|"):
		if on.has(m):
			return true
	return false


## The permissions the shipped readers need, given which plugins are on.
static func expected(on: PackedStringArray) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for p in READERS:
		var plugin := String((READERS[p] as Dictionary)["plugin"])
		if spec_ships(plugin, on):
			out.append(p)
	out.sort()
	return out


# ── 1. the source half ────────────────────────────────────────────────────
func _source_half(on: PackedStringArray) -> void:
	print("--- where each permission is declared ---")
	check(on.has("ixmnn"), "ixmnn is turned on (B2 ships the model, the brain's native step and the microphone)")
	var keep_manifest := FileAccess.get_file_as_string("res://android_plugin/ixmnn/src/main/AndroidManifest.xml")
	var source_services := AndroidXml.find(AndroidXml.elements(keep_manifest), "application/service")
	check(source_services.size() == 1 and String((source_services[0]["attrs"] as Dictionary).get("android:name", "")) == "com.ix64.hexy.mnn.HexyKeepService"
		and String((source_services[0]["attrs"] as Dictionary).get("android:foregroundServiceType", "")) == "connectedDevice"
		and String((source_services[0]["attrs"] as Dictionary).get("android:exported", "")) == "false",
		"ixmnn source declares only the private connectedDevice keep service")
	# ixloc (B3) and ixmesh (B6) may be on or off: what they declare is held to
	# their shipped readers below, whichever way project.godot sets them.
	for m in on:
		check(FileAccess.file_exists("res://addons/%s/plugin.cfg" % m)
				and FileAccess.file_exists("res://android_plugin/%s/build.gradle.kts" % m),
			"%s: turned on, and its add-on and its source are in the tree" % m)

	var decl := Plugins.declarations()
	for p in decl:
		var where: Array = decl[p]
		var sources: PackedStringArray = PackedStringArray()
		for w in where:
			sources.append(String((w as Dictionary)["source"]))
		check(where.size() == 1, "%s is declared in exactly one place %s" % [p.trim_prefix(AP), str(sources)])
		for w in where:
			var attrs: Dictionary = (w as Dictionary)["attrs"]
			var cap := String((READERS.get(p, {}) as Dictionary).get("max_sdk", ""))
			check(String(attrs.get("android:maxSdkVersion", "")) == cap,
				"%s in %s carries %s" % [p.trim_prefix(AP), String((w as Dictionary)["source"]),
					"no maxSdkVersion" if cap == "" else "its cap, maxSdkVersion " + cap])
		var module := String(((where[0] as Dictionary)).get("module", ""))
		var ships := module == "" or on.has(module)
		if not ships:
			print("INFO: %s is declared by %s, which is off: it does not reach the manifest" % [p.trim_prefix(AP), sources[0]])
			continue
		check(not NEVER.has(p), "%s is not a never-permission%s" % [p.trim_prefix(AP),
			"" if not NEVER.has(p) else " (" + String(NEVER[p]) + ")"])
		check(not LATER.has(p), "%s is not one whose reader comes later%s" % [p.trim_prefix(AP),
			"" if not LATER.has(p) else " (step " + String(LATER[p]) + ")"])
		check(READERS.has(p), "%s has a reader in this build" % p.trim_prefix(AP))
		if READERS.has(p):
			var rule: Dictionary = READERS[p]
			check(sources[0] == String(rule["declared_in"]),
				"%s is declared where its rule says (%s)" % [p.trim_prefix(AP), String(rule["declared_in"])])
			var reader_plugin := String(rule["plugin"])
			check(spec_ships(reader_plugin, on),
				"%s: its reader (%s) ships" % [p.trim_prefix(AP),
					"the app itself" if reader_plugin == "" else "plugin " + reader_plugin])
	# The reverse at the source: every reader that ships has its permission declared.
	for p in expected(on):
		check(decl.has(p), "%s (%s) is declared for its shipped reader" % [p.trim_prefix(AP),
			String((READERS[p] as Dictionary)["reader"])])


# ── 1b. the checker refuses what it should (fixtures, no APK needed) ─────────
func _checker_catches_what_it_should(on: PackedStringArray) -> void:
	print("--- the merged-manifest checker on fixtures ---")
	var good := _fixture(on, "", "")
	check(_merged_problems(good, on).is_empty(), "a manifest with exactly the shipped readers' permissions passes: %s" % str(_merged_problems(good, on)))
	var capped := _fixture(on, "<uses-permission android:name=\"android.permission.INTERNET\" android:maxSdkVersion=\"32\" />", "INTERNET")
	check(_has(_merged_problems(capped, on), "maxSdkVersion"), "a maxSdkVersion on a permission is refused")
	var extra := _fixture(on, "<uses-permission android:name=\"android.permission.BODY_SENSORS\" />", "")
	check(_has(_merged_problems(extra, on), "BODY_SENSORS"), "a permission with no shipped reader is refused (body sensors)")
	var fg := _fixture(on, "<uses-permission android:name=\"android.permission.FOREGROUND_SERVICE_MICROPHONE\" />", "")
	check(_has(_merged_problems(fg, on), "FOREGROUND_SERVICE_MICROPHONE"), "microphone foreground-service permission is refused")
	var missing := _fixture(on, "", "RECORD_AUDIO")
	check(_has(_merged_problems(missing, on), "RECORD_AUDIO"), "a shipped reader whose permission is missing is refused (the reverse)")
	var per_task := _fixture(on, "", "").replace("android:launchMode=\"singleTask\"", "android:launchMode=\"singleInstancePerTask\"")
	check(_has(_merged_problems(per_task, on), "launchMode"), "the template's singleInstancePerTask is refused")
	var no_meta := _fixture(on, "", "").replace(Plugins.META_PREFIX + "IxMnn", "org.example.not.a.plugin")
	if on.has("ixmnn"):
		check(_has(_merged_problems(no_meta, on), "meta-data"), "a turned-on plugin missing its meta-data line is refused")
	var service := _fixture(on, "", "").replace("</application>",
		"<service android:name=\"x.Mic\" android:foregroundServiceType=\"microphone\" /></application>")
	check(_has(_merged_problems(service, on), "service"), "an extra foreground service is refused")
	var wrong_type := _fixture(on, "", "").replace("android:foregroundServiceType=\"connectedDevice\"",
		"android:foregroundServiceType=\"microphone\"")
	check(_has(_merged_problems(wrong_type, on), "foregroundServiceType"), "the keep service cannot take the microphone type")
	var keep_line := "<service android:name=\"com.ix64.hexy.mnn.HexyKeepService\" android:exported=\"false\" android:foregroundServiceType=\"connectedDevice\" />"
	if on.has("ixmnn"):
		var good_keep := _fixture(on, "", "")
		check(_has(_merged_problems(good_keep.replace(keep_line, ""), on), "HexyKeepService must occur once"),
			"the missing keep service is refused")
		check(_has(_merged_problems(good_keep.replace(keep_line, keep_line + keep_line), on), "HexyKeepService must occur once"),
			"two keep service records are refused")
		check(_has(_merged_problems(good_keep.replace("connectedDevice\" />", "connectedDevice|microphone\" />"), on), "foregroundServiceType"),
			"two types on the keep service are refused")
		check(_has(_merged_problems(good_keep.replace(keep_line, keep_line.replace("android:exported=\"false\"", "android:exported=\"true\"")), on), "HexyKeepService must occur once"),
			"an exported keep service is refused")
	var stray := _fixture(on, "", "").replace("</application>",
		"<activity android:name=\"com.example.Tracker\" android:exported=\"false\" /></application>")
	check(_has(_merged_problems(stray, on), "named nowhere"), "an activity a library adds and nobody named is refused")
	var gms := _fixture(on, "", "").replace("</application>",
		"<activity android:name=\"com.google.android.gms.common.api.GoogleApiActivity\" android:exported=\"false\" />"
		+ "<meta-data android:name=\"com.google.android.gms.version\" android:value=\"@0x7f080001\" /></application>")
	if on.has("ixloc"):
		check(_merged_problems(gms, on).is_empty(), "play-services-location's two named entries pass while ixloc is on %s" % str(_merged_problems(gms, on)))
	var off_loc := PackedStringArray(["ixmnn"])
	check(_has(_merged_problems(gms.replace(Plugins.META_PREFIX + "IxLoc", "x.not.a.plugin"), off_loc), "ixloc|ixmesh, which is off"),
		"play-services-location's entries with ixloc and ixmesh off are refused")
	# (pv2) each of datatransport's upload entries, put back, is refused.
	for nm in UPLOAD_ABSENT:
		var kind := String(UPLOAD_ABSENT[nm]).get_slice(":", 0)
		var back := _fixture(on, "", "").replace("</application>",
			"<%s android:name=\"%s\" android:exported=\"false\" /></application>" % [kind, nm])
		check(_has(_merged_problems(back, on), nm + " is back"),
			"(pv2) %s %s, put back, is refused" % [kind, nm])
	if on.has("ixmesh"):
		var wake := _fixture(on, "", "").replace("</application>",
			"<service android:name=\"com.google.android.gms.nearby.exposurenotification.WakeUpService\" android:exported=\"true\" /></application>")
		check(_has(_merged_problems(wake, on), "WakeUpService"),
			"(B6) play-services-nearby's exposure-notification service, had it ridden in, is refused")
		var noflag := _fixture(on, "<uses-permission android:name=\"android.permission.BLUETOOTH_SCAN\" />", "BLUETOOTH_SCAN")
		check(_has(_merged_problems(noflag, on), "neverForLocation"), "(B6) BLUETOOTH_SCAN without neverForLocation is refused")
		if on.has("ixloc"):
			var fine30 := _fixture(on, "<uses-permission android:name=\"android.permission.ACCESS_FINE_LOCATION\" android:maxSdkVersion=\"30\" />", "ACCESS_FINE_LOCATION")
			check(_has(_merged_problems(fine30, on), "ACCESS_FINE_LOCATION carries maxSdkVersion"),
				"(build 750) FINE location capped (it would keep precise place from every newer phone) is refused")
		var bt := _fixture(on, "<uses-permission android:name=\"android.permission.BLUETOOTH\" />", "BLUETOOTH")
		check(_has(_merged_problems(bt, on), "BLUETOOTH lacks maxSdkVersion=30"),
			"(b6w) the legacy BLUETOOTH without its cap is refused")
		var mesh_only := PackedStringArray(["ixmnn", "ixmesh"])
		var gms_mesh := _fixture(mesh_only, "", "").replace("</application>",
			"<activity android:name=\"com.google.android.gms.common.api.GoogleApiActivity\" android:exported=\"false\" />"
			+ "<meta-data android:name=\"com.google.android.gms.version\" android:value=\"@0x7f080001\" /></application>")
		check(_merged_problems(gms_mesh, mesh_only).is_empty(),
			"(B6) the Play services entries may come with the mesh alone %s" % str(_merged_problems(gms_mesh, mesh_only)))


# ── 1c. the rule follows the enabled set, whatever B3 and B6 turn on ─────────
## For every set of plugins (ixmnn with or without ixloc and ixmesh): the
## manifest with exactly the shipped readers' permissions passes; a
## permission of a plugin that is off is refused (no shipped reader); a
## permission of a plugin that is on, missing, is refused (the reverse).
func _checker_follows_any_enabled_set() -> void:
	print("--- the checker follows the enabled set (fixtures for B3 and B6) ---")
	var sets: Array = [
		PackedStringArray(["ixmnn"]),
		PackedStringArray(["ixmnn", "ixloc"]),
		PackedStringArray(["ixmnn", "ixmesh"]),
		PackedStringArray(["ixmnn", "ixmesh", "ixloc"]),
		# (pv1) the original's plugins carried
		PackedStringArray(["ixmnn", "ixvoice"]),
		PackedStringArray(["ixmnn", "ixmesh", "ixloc", "ixvoice"]),
		PackedStringArray(["ixmnn", "ixbody"]),
		# (pv3) The camera reader shares ixbody's permission and CameraX.
		PackedStringArray(["ixmnn", "ixbody", "ixcap"]),
		PackedStringArray(["ixmnn", "ixmesh", "ixloc", "ixvoice", "ixbody"]),
	]
	for s in sets:
		var on: PackedStringArray = s
		var label := "+".join(on)
		var good := _fixture(on, "", "")
		var probs := _merged_problems(good, on)
		check(probs.is_empty(), "[%s] exactly the shipped readers' permissions pass %s" % [label, str(probs)])
		for p in READERS:
			var plugin := String((READERS[p] as Dictionary)["plugin"])
			if plugin == "":
				continue
			var short := String(p).trim_prefix(AP)
			if spec_ships(plugin, on):
				check(_has(_merged_problems(_fixture(on, "", short), on), short + " is missing"),
					"[%s] %s missing while %s is on: refused (the reverse)" % [label, short, plugin])
			else:
				var extra := "<uses-permission android:name=\"%s\" />" % p
				check(_has(_merged_problems(_fixture(on, extra, ""), on), p + " has no reader"),
					"[%s] %s while %s is off: refused (no shipped reader)" % [label, short, plugin])
		for m in Plugins.MODULES:
			if on.has(m):
				continue
			var info := Plugins.describe(m)
			var stray := _fixture(on, "", "").replace("</application>",
				"<meta-data android:name=\"%s%s\" android:value=\"%s\" /></application>" % [
					Plugins.META_PREFIX, info["singleton"], info["init_class"]])
			check(_has(_merged_problems(stray, on), m + " is off"),
				"[%s] the meta-data line of %s, which is off: refused" % [label, m])


# ── 1d. the APK reader on a real packaged manifest (no APK needed) ──────────
## tools/android/apk_manifest.py turns aapt2's dump of the binary manifest
## inside an APK into XML. Here it reads a saved dump of the B2 APK: decoded
## right, it passes; one more uses-permission packaged into it is refused.
func _apk_reader_on_fixture() -> void:
	print("--- the APK's own manifest, through tools/android/apk_manifest.py ---")
	check(_py != "", "a python is on PATH to run tools/android/apk_manifest.py")
	check(FileAccess.file_exists(XMLTREE_FIXTURE), "the aapt2 dump fixture of the B2 APK is in the tree")
	if _py == "" or not FileAccess.file_exists(XMLTREE_FIXTURE):
		return
	var dump := FileAccess.get_file_as_string(XMLTREE_FIXTURE)
	var b2 := PackedStringArray(["ixmnn"])
	var xml := _xml_from_dump(dump)
	check(xml.begins_with("<?xml"), "the dump converts to XML")
	var els := AndroidXml.elements(xml)
	var acts := AndroidXml.find(els, "application/activity")
	var mode := ""
	for e in acts:
		var a: Dictionary = (e as Dictionary)["attrs"]
		if String(a.get("android:name", "")).ends_with(".GodotApp"):
			mode = String(a.get("android:launchMode", ""))
	check(mode == "singleTask", "launchMode 2 in the binary manifest reads as singleTask (%s)" % mode)
	var probs := _merged_problems(xml, b2)
	check(_has(probs, "FOREGROUND_SERVICE is missing") and _has(probs, "FOREGROUND_SERVICE_CONNECTED_DEVICE is missing")
		and _has(probs, "POST_NOTIFICATIONS is missing") and _has(probs, "HexyKeepService must occur once")
		and _has(probs, "ACTIVITY_RECOGNITION is missing")
		and probs.size() == 5, "the historical B2 APK lacks exactly B13's and sf5's new entries %s" % str(probs))
	# A permission packaged into the APK (as a library's manifest would add it).
	var camera := "      E: uses-permission (line=24)\n        A: http://schemas.android.com/apk/res/android:name(0x01010003)=\"android.permission.CAMERA\" (Raw: \"android.permission.CAMERA\")\n"
	var at := dump.find("      E: uses-feature (line=25)")
	check(at > 0, "the fixture has the line the injected permission goes before")
	if at > 0:
		var packed := _xml_from_dump(dump.substr(0, at) + camera + dump.substr(at))
		check(_has(_merged_problems(packed, b2), "CAMERA"),
			"a permission packaged into the APK but in no Gradle intermediate is refused (CAMERA)")
	var per_task := _xml_from_dump(dump.replace("launchMode(0x0101001d)=2", "launchMode(0x0101001d)=4"))
	check(_has(_merged_problems(per_task, b2), "launchMode"),
		"launchMode 4 in the binary manifest reads as singleInstancePerTask and is refused")


## XML from an aapt2 dump, through the same tool the export uses; "" on failure.
func _xml_from_dump(dump: String) -> String:
	if _scratch == "":
		return ""
	var tmp := _scratch.path_join("apk_manifest_fixture.txt")
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_string(dump)
	f.close()
	var out: Array = []
	var code := OS.execute(_py, [ProjectSettings.globalize_path(APK_TOOL), "--from-xmltree", tmp], out, true)
	DirAccess.remove_absolute(tmp)
	if code != 0:
		print("  apk_manifest.py failed (%d): %s" % [code, "".join(out)])
		return ""
	return "".join(out)


static func _has(problems: PackedStringArray, needle: String) -> bool:
	for p in problems:
		if p.contains(needle):
			return true
	return false


## A merged manifest as the build would write it for `on`: the expected
## permissions (minus `drop`), plus `extra`, the patched activity and the
## turned-on plugins' meta-data.
func _fixture(on: PackedStringArray, extra: String, drop: String) -> String:
	var perms := ""
	for p in expected(on):
		if drop != "" and p == AP + drop:
			continue
		var flags := String((READERS[p] as Dictionary).get("flags", ""))
		var cap := String((READERS[p] as Dictionary).get("max_sdk", ""))
		perms += "<uses-permission android:name=\"%s\"%s%s />\n" % [p,
			"" if flags == "" else " android:usesPermissionFlags=\"%s\"" % flags,
			"" if cap == "" else " android:maxSdkVersion=\"%s\"" % cap]
	var meta := ""
	for m in on:
		var info := Plugins.describe(m)
		meta += "<meta-data android:name=\"%s%s\" android:value=\"%s\" />\n" % [Plugins.META_PREFIX,
			info["singleton"], info["init_class"]]
	if on.has("ixmnn"):
		meta += "<service android:name=\"com.ix64.hexy.mnn.HexyKeepService\" android:exported=\"false\" android:foregroundServiceType=\"connectedDevice\" />\n"
	return """<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="app.ix64.hexy.port"
	android:versionCode="7" android:versionName="0.1.0+abc">
%s%s
<permission android:name="app.ix64.hexy.port.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION" android:protectionLevel="signature" />
<uses-permission android:name="app.ix64.hexy.port.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION" />
<application>
<activity android:name="com.godot.game.GodotApp" android:launchMode="singleTask" android:exported="false"
	android:configChanges="layoutDirection|locale|orientation|keyboardHidden|screenSize|smallestScreenSize|density|keyboard|navigation|screenLayout|uiMode" />
<activity-alias android:name="com.godot.game.GodotAppLauncher" android:targetActivity="com.godot.game.GodotApp" android:exported="true">
<intent-filter><action android:name="android.intent.action.MAIN" /><category android:name="android.intent.category.LAUNCHER" /></intent-filter>
</activity-alias>
%s</application>
</manifest>""" % [perms, extra, meta]


## Everything wrong with a merged manifest, one line each; empty = it passes.
static func _merged_problems(text: String, on: PackedStringArray) -> PackedStringArray:
	var bad: PackedStringArray = PackedStringArray()
	var els := AndroidXml.elements(text)
	if els.is_empty():
		bad.append("the merged manifest is not readable XML")
		return bad
	var root: Dictionary = els[0]
	var package := String((root["attrs"] as Dictionary).get("package", ""))
	# App-defined permissions: only signature-level ones the app itself declares
	# (androidx.core's DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION): no dialog, no reach.
	var own_signature: Dictionary = {}
	for e in AndroidXml.find(els, "manifest/permission"):
		var a: Dictionary = (e as Dictionary)["attrs"]
		if String(a.get("android:protectionLevel", "")) == "signature":
			own_signature[String(a.get("android:name", ""))] = true
	var perms := AndroidXml.permissions(els)
	var want := expected(on)
	for p in perms:
		var list: Array = perms[p]
		if list.size() != 1:
			bad.append("%s appears %d times" % [p, list.size()])
		for attrs in list:
			var a: Dictionary = attrs
			var cap := String((READERS.get(p, {}) as Dictionary).get("max_sdk", ""))
			if cap != "" and String(a.get("android:maxSdkVersion", "")) != cap:
				bad.append("%s lacks maxSdkVersion=%s (it has '%s'): it is for Android 10 and 11 only" % [p, cap, String(a.get("android:maxSdkVersion", ""))])
			elif cap == "" and a.has("android:maxSdkVersion"):
				bad.append("%s carries maxSdkVersion=%s, which caps it for every newer phone" % [p, String(a["android:maxSdkVersion"])])
			if String(a.get("__element", "")) == "uses-permission-sdk-23":
				bad.append("%s is declared as uses-permission-sdk-23" % p)
		if not String(p).begins_with(AP):
			if not own_signature.has(p) or (package != "" and not String(p).begins_with(package + ".")):
				bad.append("%s is not an Android permission nor the app's own signature permission" % p)
			continue
		if NEVER.has(p):
			bad.append("%s is never allowed (%s)" % [p, String(NEVER[p])])
		elif LATER.has(p):
			bad.append("%s has no reader before step %s" % [p, String(LATER[p])])
		elif not want.has(p):
			bad.append("%s has no reader in this build" % p)
		elif (READERS[p] as Dictionary).has("flags"):
			var flags := String(((list[0] as Dictionary)).get("android:usesPermissionFlags", ""))
			if not flags.contains(String((READERS[p] as Dictionary)["flags"])):
				bad.append("%s lacks usesPermissionFlags=%s" % [p, String((READERS[p] as Dictionary)["flags"])])
	for p in want:
		if not perms.has(p):
			bad.append("%s is missing: its reader (%s) ships" % [p, String((READERS[p] as Dictionary)["reader"])])
	# One activity in one task.
	var activities := AndroidXml.find(els, "application/activity")
	var godot_app: Array = []
	for e in activities:
		var a: Dictionary = (e as Dictionary)["attrs"]
		if String(a.get("android:name", "")).ends_with(".GodotApp"):
			godot_app.append(a)
		if a.has("android:taskAffinity"):
			bad.append("activity %s sets a taskAffinity" % String(a.get("android:name", "")))
		var mode := String(a.get("android:launchMode", ""))
		if mode == "singleInstance" or mode == "singleInstancePerTask":
			bad.append("activity %s has launchMode %s" % [String(a.get("android:name", "")), mode])
	if godot_app.size() != 1:
		bad.append("expected one GodotApp activity, found %d" % godot_app.size())
	else:
		var a: Dictionary = godot_app[0]
		if String(a.get("android:launchMode", "")) != "singleTask":
			bad.append("GodotApp launchMode is %s, not singleTask" % String(a.get("android:launchMode", "(none)")))
		var tokens := String(a.get("android:configChanges", "")).split("|")
		for t in CONFIG_TOKENS:
			if not tokens.has(t):
				bad.append("GodotApp configChanges lacks %s" % t)
	for e in AndroidXml.find(els, "application/activity-alias"):
		if ((e as Dictionary)["attrs"] as Dictionary).has("android:launchMode"):
			bad.append("the launcher alias carries a launchMode, where it does nothing")
	# (B3) Nothing rides in unnamed: every component and meta-data line is in
	# ENTRIES (plugin meta-data aside), and one a plugin brings only with it on.
	for e in els:
		var d: Dictionary = e
		if not String(d["path"]).begins_with("manifest/application/") or not ENTRY_KINDS.has(String(d["name"])):
			continue
		var nm := String((d["attrs"] as Dictionary).get("android:name", ""))
		if nm.begins_with(Plugins.META_PREFIX):
			continue
		# (pv2) datatransport's upload road stays out.
		if UPLOAD_ABSENT.has(nm):
			bad.append("%s %s is back: %s (removed so nothing is sent to Google)" % [String(d["name"]), nm, String(UPLOAD_ABSENT[nm])])
			continue
		if not ENTRIES.has(nm):
			bad.append("%s %s is in the manifest and named nowhere in this test" % [String(d["name"]), nm])
			continue
		var by := String((ENTRIES[nm] as Dictionary)["by"])
		var by_on: bool = by == ""
		for b in by.split("|", false):
			by_on = by_on or on.has(b)
		if not by_on:
			bad.append("%s %s comes with %s, which is off" % [String(d["name"]), nm, by])
	# Exactly one service may carry a foreground type, and only its one type.
	for e in AndroidXml.find(els, "application/service"):
		var a: Dictionary = (e as Dictionary)["attrs"]
		if a.has("android:foregroundServiceType") and (String(a.get("android:name", "")) != "com.ix64.hexy.mnn.HexyKeepService"
				or String(a["android:foregroundServiceType"]) != "connectedDevice"):
			bad.append("service %s has forbidden foregroundServiceType %s" % [String(a.get("android:name", "")), String(a["android:foregroundServiceType"])])
	var keep_services := AndroidXml.find(els, "application/service").filter(
		func(e: Dictionary) -> bool: return String((e["attrs"] as Dictionary).get("android:name", "")) == "com.ix64.hexy.mnn.HexyKeepService")
	if on.has("ixmnn") and (keep_services.size() != 1
			or String((keep_services[0]["attrs"] as Dictionary).get("android:foregroundServiceType", "")) != "connectedDevice"
			or String((keep_services[0]["attrs"] as Dictionary).get("android:exported", "")) != "false"):
		bad.append("HexyKeepService must occur once with foregroundServiceType connectedDevice and exported=false")
	# The plugins: the meta-data line of each one turned on, and of no other.
	for m in Plugins.MODULES:
		var info := Plugins.describe(m)
		var value := Plugins.meta_value(text, String(info["singleton"]))
		if on.has(m) and value != String(info["init_class"]):
			bad.append("%s is turned on but its meta-data line %s%s is %s" % [m, Plugins.META_PREFIX,
				info["singleton"], "missing" if value == "" else "wrong (" + value + ")"])
		if not on.has(m) and value != "":
			bad.append("%s is off but its meta-data line is in the manifest" % m)
	return bad


# ── 2. the merged half ────────────────────────────────────────────────────
func _merged_half(on: PackedStringArray) -> void:
	print("--- the manifest packaged inside the built APK ---")
	var required := OS.get_environment("HEXY_REQUIRE_MERGED") == "1"
	var apk := OS.get_environment("HEXY_APK")
	if apk == "" and FileAccess.file_exists(LAST_APK):
		apk = FileAccess.get_file_as_string(LAST_APK).strip_edges()
	if apk == "" or not FileAccess.file_exists(apk):
		if required:
			check(false, "an APK to read (HEXY_APK or build/android/last_apk.txt): '%s' (HEXY_REQUIRE_MERGED=1)" % apk)
		else:
			print("SKIP: no built APK on this machine ('%s'); tools/android/export_apk.sh runs this file against the APK it builds" % apk)
		return
	if _py == "":
		if required:
			check(false, "a python to read the APK's manifest (HEXY_REQUIRE_MERGED=1)")
		else:
			print("SKIP: no python on PATH to read the APK's manifest")
		return
	var out: Array = []
	var code := OS.execute(_py, [ProjectSettings.globalize_path(APK_TOOL), apk], out, true)
	var text := "".join(out)
	if code != 0:
		# 2 = no aapt2 on this machine: it cannot run here, so it is not a PASS.
		if required or code != 2:
			check(false, "the manifest inside %s is read with aapt2 (exit %d: %s)" % [apk, code, text.strip_edges()])
		else:
			print("SKIP: no aapt2 here to read the manifest inside %s (%s)" % [apk, text.strip_edges()])
		return
	var fa := FileAccess.open(apk, FileAccess.READ)
	print("reading the AndroidManifest.xml packaged in %s (%d bytes)" % [apk, fa.get_length() if fa != null else -1])
	fa = null
	var problems := _merged_problems(text, on)
	for p in problems:
		print("  problem: ", p)
	check(problems.is_empty(), "the APK's packaged manifest has exactly the shipped readers' permissions, one activity in one task, only the connectedDevice keep service and the turned-on plugins' meta-data (%d problems)" % problems.size())
	var perms := AndroidXml.permissions(AndroidXml.elements(text))
	if on.has("ixloc"):
		check(perms.has(AP + "ACCESS_COARSE_LOCATION") and _fine_once(perms)
			and not perms.has(AP + "ACCESS_BACKGROUND_LOCATION"),
			"(B3, build 750) the APK holds coarse location and FINE once, uncapped (the loc card's precise place), no background location")
	# (pv2) no datatransport upload entry in the APK, whichever plugins are on.
	var back: PackedStringArray = PackedStringArray()
	for e in AndroidXml.elements(text):
		var nm := String(((e as Dictionary)["attrs"] as Dictionary).get("android:name", ""))
		if UPLOAD_ABSENT.has(nm):
			back.append(nm)
	check(back.is_empty(), "(pv2) the APK's manifest holds none of datatransport's %d upload entries %s" % [UPLOAD_ABSENT.size(), str(back)])
	# (pv1) the camera's permission comes with ixbody and only with it, once.
	if on.has("ixbody") or on.has("ixcap"):
		check((perms.get(AP + "CAMERA", []) as Array).size() == 1, "(pv1) ixbody is on: the APK asks for the camera once")
	else:
		check(not perms.has(AP + "CAMERA"), "(B3) no camera permission while ixbody is off")
	if on.has("ixmesh"):
		var flagged: bool = true
		for p in NEARBY_DEVICES:
			var list: Array = perms.get(p, [])
			flagged = flagged and list.size() == 1
			if list.size() == 1 and (READERS[p] as Dictionary).has("flags"):
				flagged = flagged and String((list[0] as Dictionary).get("android:usesPermissionFlags", "")).contains("neverForLocation")
		check(flagged, "(B6) the APK holds the Nearby devices group once each, neverForLocation on BLUETOOTH_SCAN and NEARBY_WIFI_DEVICES")
		check((not on.has("ixloc") or (perms.has(AP + "ACCESS_FINE_LOCATION") and _fine_once(perms))) and not perms.has(AP + "ACCESS_BACKGROUND_LOCATION"),
			"(b6w, build 750) FINE once, uncapped, ixloc's (Android 10 and 11 link on it too), and no background location")
	var names: Array = perms.keys()
	names.sort()
	print("  permissions in the APK's manifest: %s" % str(names))
	var want_version := OS.get_environment("HEXY_EXPECT_VERSION")
	if want_version != "":
		var root: Dictionary = AndroidXml.elements(text)[0]
		check(String((root["attrs"] as Dictionary).get("android:versionName", "")) == want_version,
			"the APK's manifest versionName is the stamped %s" % want_version)


## (build 750) FINE location there once, with no cap.
static func _fine_once(perms: Dictionary) -> bool:
	var list: Array = perms.get(AP + "ACCESS_FINE_LOCATION", [])
	return list.size() == 1 and not (list[0] as Dictionary).has("android:maxSdkVersion")


# (pv3) Original camera take, and the original lens export stub only.
func _pv3_camera_sources() -> void:
	check(Plugins.MODULES.has("ixcap") and Plugins.enabled().has("ixcap"), "(pv3) ixcap is built and enabled")
	check(Plugins.export_fragment("ixcap").is_empty(), "(pv3) ixcap declares no duplicate permission")
	var lens: String = FileAccess.get_file_as_string("res://addons/ixlens/export_plugin.gd")
	check(not lens.is_empty() and FileAccess.file_exists("res://addons/ixlens/plugin.cfg"), "(pv3) original ixlens export stub carried")
	check(not DirAccess.dir_exists_absolute("res://android_plugin/ixlens"), "(pv3) no invented ixlens native module")
	var enabled: PackedStringArray = ProjectSettings.get_setting("editor_plugins/enabled", PackedStringArray())
	check(not enabled.has("res://addons/ixlens/plugin.cfg"), "(pv3) source-less ixlens export stub stays disabled")
	check(not FileAccess.file_exists("res://addons/ixlens/bin/debug/ixlens-debug.aar"), "(pv3) no prototype lens binary smuggled in")
	var on := PackedStringArray(["ixmnn", "ixbody", "ixcap"])
	var good: String = _fixture(on, "", "")
	check(_merged_problems(good, on).is_empty(), "(pv3) ixcap registry and shared CAMERA pass")
	check(not _merged_problems(good.replace(Plugins.META_PREFIX + "IxCap", "wrong.IxCap"), on).is_empty(), "(pv3) missing IxCap registry fails")
	check(not _merged_problems(_fixture(on, "", "CAMERA"), on).is_empty(), "(pv3) missing shared CAMERA fails")
