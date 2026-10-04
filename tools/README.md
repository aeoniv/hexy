# Local test gate (no CI)
Install once per clone: `tools/install_gate.ps1 -Godot <godot-console.exe>` (or `tools/install_gate.sh <godot>`).
It sets `core.hooksPath=tools/hooks` and `hexy.godot`, then runs the gate once.
Manual run: `tools/gate.sh` (uses `$GODOT`, else `git config hexy.godot`).

What blocks:
- `pre-push`: runs the gate on each pushed commit; red blocks the push.
- `pre-merge-commit`: runs the gate on the merge result; red blocks merges into `port/skeleton` or `main` only.

Ledger: `build/gate/ledger.txt`, one line per run: `<utc time> <sha> TOTAL n/n files passed, x/x checks -- PASS|FAIL`.
Full output per run: `build/gate/<sha>.log`. Tests run with APPDATA redirected to a temp dir.

Bypass (loud, recorded as `SKIPPED` in the ledger): `HEXY_GATE=skip git push`.

Brain pack exporter (build computer only, Python): tools/flywire/README.md.

# Android build (build-order step B2)
Every command needs the build machine's environment (JAVA_HOME, ANDROID_HOME,
GRADLE_USER_HOME, TMP/TEMP; GODOT for the export; ADB for the phone). Caches,
temp files and build output go to drive D: on the owner's machine.

1. `bash tools/android/build_plugins.sh` -- ixmnn, ixmesh and ixloc from
   `android_plugin/` (NDK 27.0.12077973, CMake 3.22.1) into
   `addons/<mod>/bin/{debug,release}/`. Copies MNN's prebuilt .so files
   (HEXY_MNN_JNI_SRC, default the original's tree, read only) and extracts
   godot-lib from the 4.7.1 templates; none of it is committed.
2. `bash tools/android/export_apk.sh [OUT_DIR]` -- installs the Android build
   template into `android/` (git-ignored), runs `tools/patch_android_manifest.py`
   (singleTask, full configChanges) and `tools/preflight_aars.py` (an AAR older
   than its source stops it), stamps the version with the commit
   (`tools/android/stamp_version.py`, restored afterwards), exports the "Hexy"
   preset with Godot's Gradle build (the brain pack `packs/ffbrain-flywire-v2`
   rides in through the preset's include_filter), extracts the manifest
   packaged INSIDE the APK with aapt2 (`tools/android/apk_manifest.py`, kept
   beside the APK; never a Gradle intermediate), lists the pack files inside
   the APK, names the APK in `build/android/last_apk.txt` and runs the
   manifest, APK-pack, seam-trap and patch tests against the APK itself
   (HEXY_APK) with absence a FAIL.
3. `bash tools/android/install_apk.sh <serial> <apk>` -- `adb install -r`, then
   reads the phone's versionName, versionCode and lastUpdateTime and fails
   unless they name this APK and the time moved. Never uninstalls; a build
   signed with another key is reported (exit 3).

Which B2 tests run where:
- in the gate (no APK needed): `tests/android/test_android_manifest.gd` (source
  half, fixtures for every enabled set and for the APK reader; the APK half
  when `build/android/last_apk.txt` names a built APK, else SKIP),
  `test_apk_pack.gd` (the preset carries the pack; the APK half likewise),
  `test_manifest_patch.gd`, `test_aar_preflight.gd`, `test_version_stamp.gd`,
  `test_plugin_versions.gd`, `tests/voice/test_plugin_seam_traps.gd`.
- against the built APK (export_apk.sh, HEXY_APK, HEXY_REQUIRE_MERGED=1,
  HEXY_REQUIRE_BUILD=1): the APK's packaged manifest, the pack's bytes inside
  the APK, the staged AARs' meta-data.
- on the phone (B2 slice 3): the singleton answers, native parity, Teach Save,
  ten relaunches from recents.
- the plugins' own Kotlin unit tests: `gradle -p android_plugin :ixmnn:testDebugUnitTest`.
