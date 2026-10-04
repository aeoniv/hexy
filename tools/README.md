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

# Pictures of the eight states (the gate of every step that draws)
`bash tools/shots.sh <root> <out folder> [--after-allow] [--size=WxH] [--limit=<s>]`
starts the real app scene with a real renderer (never `--headless`: it draws
nothing), in a 412 x 915 viewport (a phone's portrait; `--size` changes it),
reaches each state with finger gestures (real mouse events on bare space: a
swipe, a double tap, a wheel step, the gear; the route is the shortest walk
the model's own rules allow, found by asking a scratch ScreenModel; the
shell's own jump key 1-8 only where no walk of fingers leads there), waits for
the turn to settle, checks that the screen drew that state, and saves
`state-01.png` .. `state-08.png` in the out folder. A state it cannot reach is
named on stderr, gets no file, and the exit code is 1; it never saves a
picture of the wrong state under a state's name. It quits by itself (exit 0
only with all eight), and a time limit (`--limit`, 120 s) closes the window
whatever happens.
- The Godot profile is redirected to a scratch folder on drive D: (emptied
  before each run: `HEXY_SHOTS_PROFILE`, default D:/ix64-work/hexy-build/tmp),
  so the pictures are of a fresh install and the real profile is never touched.
- `--after-allow` takes the same eight after the Allow all control was pressed
  through the shell's own action (the permission card's button when the ring
  raised one, else 02's own Allow all button; on a computer no Android dialog
  exists), to set the fresh screen beside the screen after the tap.
- `--without=gear,key_8` takes gestures away: a control for the failure path
  (08 then cannot be reached: it is named, no file, exit 1).
- A window opens on the desktop for the run (ten to sixty seconds, by the
  machine's load), small, and does not take the keyboard focus.
- The walk is tested without a renderer: `tests/tools/test_shots_plan.gd`.
