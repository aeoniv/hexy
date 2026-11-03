#!/usr/bin/env bash
# export_apk.sh -- one installable debug APK through Godot 4.7.1's Gradle build
# (build-order step B2, slices 1 and 2). In order, each step stopping the
# export when it fails:
#
#   1. the Android build template is installed into android/ (git-ignored)
#      from the 4.7.1 export templates, when it is missing or another version;
#   2. tools/patch_android_manifest.py: one activity in one task, the full
#      configChanges list (a reinstalled template loses it, so every export);
#   3. tools/preflight_aars.py: a plugin AAR older than its source stops it;
#   4. tools/android/stamp_version.py: the version names the commit (the two
#      tracked files are put back when the script exits, whatever happens);
#   5. Godot exports the "Hexy" preset (debug);
#   6. the manifest packaged inside the APK is extracted with aapt2
#      (tools/android/apk_manifest.py) and kept beside the APK; versionName is
#      read from the APK; the brain pack files inside it are listed;
#   7. the B2 tests run against the APK itself (HEXY_APK), absence a FAIL:
#      tests/android/test_android_manifest.gd, tests/android/test_apk_pack.gd,
#      tests/voice/test_plugin_seam_traps.gd, tests/android/test_manifest_patch.gd,
#      (pv2) tests/android/test_native_alignment.gd (every .so on 16 KB pages),
#      (gd6, build 756) tools/android/check_protobuf.py: the dex holds one
#      protobuf-javalite and every call the app can reach into it resolves
#      (0.10.26 Holistic's Any$Builder.build()->Any did not: NoSuchMethodError).
#      build/android/last_apk.txt names the APK, so the gate reads it too.
#
#   bash tools/android/export_apk.sh [--release] [OUT_DIR]
#
# (rl1) --release (or HEXY_RELEASE=1) exports the "Hexy release" preset as an
# .aab (Play needs a bundle), signed from HEXY_KEYSTORE (path),
# HEXY_KEYSTORE_USER and HEXY_KEYSTORE_PASS, which are handed to Godot as
# GODOT_ANDROID_KEYSTORE_RELEASE_PATH / _USER / _PASSWORD (the preset leaves its
# keystore fields empty; Godot reads those variables). Any of the three absent,
# or no file at the path, stops it with one line; the password is never printed
# or written. Steps 1 to 7 stay: the AAB's base manifest is read through
# bundletool (HEXY_BUNDLETOOL = the jar, or `bundletool` on PATH; optional),
# which also builds the universal APK (debug-signed, a test copy only) that
# steps 6 and 7 read with the same aapt2. No bundletool: the release preset is
# exported a second time as an APK (same key; export_format switched in the
# stamped copy of export_presets.cfg, restored by stamp_version), which steps 6
# and 7 read; build/android/last_release_apk.txt names it (for a phone install).
# build/android/last_aab.txt names the AAB either way.
#
# Needs: GODOT, JAVA_HOME, ANDROID_HOME, GRADLE_USER_HOME (the build machine's
# env file). The export uses Godot's own editor settings (JDK and SDK paths,
# the debug keystore). The tests run with APPDATA redirected to a temp folder
# (HEXY_TEST_PROFILE, default $TMP/hexy-export-tests) so they never write into
# the real Godot profile.
# Optional: HEXY_GRADLE_XMX (default 1536m) for the template's Gradle daemon.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
RELEASE="${HEXY_RELEASE:-0}"
if [ "${1:-}" = "--release" ]; then
	RELEASE=1
	shift
fi
OUT="${1:-$ROOT/build/android}"
PY="${PYTHON:-python}"

for v in GODOT JAVA_HOME ANDROID_HOME GRADLE_USER_HOME; do
	if [ -z "${!v:-}" ]; then
		echo "export_apk: $v is not set (source the build machine's env file first)" >&2
		exit 2
	fi
done
if [ "$RELEASE" = "1" ]; then
	for v in HEXY_KEYSTORE HEXY_KEYSTORE_USER HEXY_KEYSTORE_PASS; do
		if [ -z "${!v:-}" ]; then
			echo "export_apk: --release needs $v (path, user, password of the upload keystore) and it is not set" >&2
			exit 2
		fi
	done
	if [ ! -f "$HEXY_KEYSTORE" ]; then
		echo "export_apk: --release: HEXY_KEYSTORE names no file" >&2
		exit 2
	fi
	if [ -n "${HEXY_BUNDLETOOL:-}" ]; then
		BUNDLETOOL=(java -jar "$HEXY_BUNDLETOOL")
	elif command -v bundletool >/dev/null 2>&1; then
		BUNDLETOOL=(bundletool)
	else
		BUNDLETOOL=()
	fi
fi
mkdir -p "$OUT" "$ROOT/build/android"

# 1. the build template
TEMPLATES="${HEXY_GODOT_TEMPLATES:-${APPDATA:-$HOME/AppData/Roaming}/Godot/export_templates/4.7.1.stable}"
WANT_VERSION="4.7.1.stable"
if [ ! -f "$ROOT/android/build/build.gradle" ] || [ "$(cat "$ROOT/android/.build_version" 2>/dev/null || true)" != "$WANT_VERSION" ]; then
	if [ ! -f "$TEMPLATES/android_source.zip" ]; then
		echo "export_apk: no android_source.zip in $TEMPLATES" >&2
		exit 2
	fi
	rm -rf "$ROOT/android/build"
	mkdir -p "$ROOT/android/build"
	unzip -q -o "$TEMPLATES/android_source.zip" -d "$ROOT/android/build"
	printf '%s' "$WANT_VERSION" > "$ROOT/android/.build_version"
	: > "$ROOT/android/.gdignore"
	: > "$ROOT/android/build/.gdignore"
	echo "export_apk: installed the $WANT_VERSION Android build template into android/"
fi
# The template's Gradle asks for 4.5 GB; this machine has 8 GB in all.
XMX="${HEXY_GRADLE_XMX:-1536m}"
JTMP="${TMP:-${TEMP:-}}"
PROPS="$ROOT/android/build/gradle.properties"
"$PY" - "$PROPS" "$XMX" "$JTMP" <<'PYEOF'
import re, sys
path, xmx, tmp = sys.argv[1], sys.argv[2], sys.argv[3]
text = open(path, encoding="utf-8-sig").read()
args = "-Xmx%s" % xmx + (" -Djava.io.tmpdir=%s" % tmp if tmp else "")
text = re.sub(r"(?m)^org\.gradle\.jvmargs=.*$", "org.gradle.jvmargs=" + args, text)
# No daemon: a daemon that outlives the build keeps Godot's output pipe open,
# and the headless export then never returns (seen on the first B2 export).
if re.search(r"(?m)^org\.gradle\.daemon=", text):
    text = re.sub(r"(?m)^org\.gradle\.daemon=.*$", "org.gradle.daemon=false", text)
else:
    text = text.rstrip("\n") + "\norg.gradle.daemon=false\n"
open(path, "w", encoding="utf-8", newline="\n").write(text)
PYEOF

# 2. one activity in one task
"$PY" "$ROOT/tools/patch_android_manifest.py"

# 3. no stale AAR
"$PY" "$ROOT/tools/preflight_aars.py"

# 4. the version names the commit
read -r NAME CODE < <("$PY" "$ROOT/tools/android/stamp_version.py" apply)
trap '"$PY" "$ROOT/tools/android/stamp_version.py" restore >/dev/null' EXIT
SHA="${NAME##*+}"
SHA="${SHA%.dirty}"
if [ "$RELEASE" = "1" ]; then
	AAB="$OUT/hexy-port-$SHA-release.aab"
	APK="$OUT/hexy-port-$SHA-release-universal.apk"
	echo "export_apk: versionName $NAME, versionCode $CODE -> $AAB"
else
	APK="$OUT/hexy-port-$SHA-debug.apk"
	echo "export_apk: versionName $NAME, versionCode $CODE -> $APK"
fi

# 5. the export
LOG="$ROOT/build/android/export-$SHA.log"
if [ "$RELEASE" = "1" ]; then
	rm -f "$AAB" "$APK"
	export GODOT_ANDROID_KEYSTORE_RELEASE_PATH="$HEXY_KEYSTORE"
	export GODOT_ANDROID_KEYSTORE_RELEASE_USER="$HEXY_KEYSTORE_USER"
	export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD="$HEXY_KEYSTORE_PASS"
	set +e
	"$GODOT" --headless --path "$ROOT" --export-release "Hexy release" "$AAB" > "$LOG" 2>&1
	RC=$?
	set -e
	if [ $RC -ne 0 ] || [ ! -f "$AAB" ]; then
		"$PY" "$ROOT/tools/android/stamp_version.py" restore
		trap - EXIT
		tail -40 "$LOG" | sed "s|$HEXY_KEYSTORE_PASS|***|g" >&2
		echo "export_apk: the release export failed (exit $RC); full log: $LOG" >&2
		exit 1
	fi
	echo "export_apk: built $AAB ($(wc -c < "$AAB") bytes); log: $LOG"
	if [ ${#BUNDLETOOL[@]} -gt 0 ]; then
		# the AAB's own base manifest, then the universal APK (debug-signed copy
		# for the tests; never the file to upload) for steps 6 and 7
		"${BUNDLETOOL[@]}" dump manifest --bundle="$AAB" > "${AAB%.aab}.manifest.xml"
		"${BUNDLETOOL[@]}" build-apks --bundle="$AAB" --mode=universal --output="${AAB%.aab}.apks" --overwrite
		unzip -p "${AAB%.aab}.apks" universal.apk > "$APK"
		rm -f "${AAB%.aab}.apks"
	else
		# no bundletool: export the release preset again as an APK, signed with
		# the same release key. The stamped export_presets.cfg is switched to
		# APK for this export only; stamp_version restore (below, and on exit)
		# puts the original back byte for byte.
		sed -i '/^\[preset\.1\.options\]/,$ s/^gradle_build\/export_format=1/gradle_build\/export_format=0/' "$ROOT/export_presets.cfg"
		APK="$OUT/hexy-port-$SHA-release.apk"
		rm -f "$APK"
		set +e
		"$GODOT" --headless --path "$ROOT" --export-release "Hexy release" "$APK" > "$ROOT/build/android/export-$SHA-apk.log" 2>&1
		RC=$?
		set -e
		if [ $RC -ne 0 ] || [ ! -f "$APK" ]; then
			"$PY" "$ROOT/tools/android/stamp_version.py" restore
			trap - EXIT
			tail -40 "$ROOT/build/android/export-$SHA-apk.log" | sed "s|$HEXY_KEYSTORE_PASS|***|g" >&2
			echo "export_apk: the release APK export failed (exit $RC)" >&2
			exit 1
		fi
		echo "export_apk: no bundletool: the manifest is read from the release APK $APK"
		APK_G="$APK"
		if command -v cygpath >/dev/null 2>&1; then APK_G="$(cygpath -m "$APK")"; fi
		printf '%s
' "$APK_G" > "$ROOT/build/android/last_release_apk.txt"
	fi
	"$PY" "$ROOT/tools/android/stamp_version.py" restore
	trap - EXIT
	AAB_FOR_GODOT="$AAB"
	if command -v cygpath >/dev/null 2>&1; then
		AAB_FOR_GODOT="$(cygpath -m "$AAB")"
	fi
	printf '%s
' "$AAB_FOR_GODOT" > "$ROOT/build/android/last_aab.txt"
else
	rm -f "$APK"
	set +e
	"$GODOT" --headless --path "$ROOT" --export-debug "Hexy" "$APK" > "$LOG" 2>&1
	RC=$?
	set -e
	"$PY" "$ROOT/tools/android/stamp_version.py" restore
	trap - EXIT
	if [ $RC -ne 0 ] || [ ! -f "$APK" ]; then
		tail -40 "$LOG" >&2
		echo "export_apk: the export failed (exit $RC); full log: $LOG" >&2
		exit 1
	fi
	echo "export_apk: built $APK ($(wc -c < "$APK") bytes); log: $LOG"
fi

# 6. the manifest packaged INSIDE the APK (the binary AndroidManifest.xml the
#    phone reads, through aapt2), never a Gradle intermediate: a permission
#    added at packaging is then in what the tests read. The tests below read
#    the APK themselves (HEXY_APK); this copy is the record beside the APK.
"$PY" "$ROOT/tools/android/apk_manifest.py" "$APK" --out "${APK%.apk}.manifest.xml"
cp "${APK%.apk}.manifest.xml" "$ROOT/build/android/apk_manifest.xml"
# last_apk.txt is read by Godot (the three tests that name it): on Windows a
# path in Git Bash's /d/... form cannot be opened by Godot, so the file holds
# the D:/... form (cygpath -m) where cygpath exists, the path unchanged elsewhere.
APK_FOR_GODOT="$APK"
if command -v cygpath >/dev/null 2>&1; then
	APK_FOR_GODOT="$(cygpath -m "$APK")"
fi
printf '%s\n' "$APK_FOR_GODOT" > "$ROOT/build/android/last_apk.txt"
echo "export_apk: the APK's own manifest -> ${APK%.apk}.manifest.xml"
AAPT2="$(ls -d "$ANDROID_HOME"/build-tools/*/aapt2* 2>/dev/null | sort -V | tail -1)"
if [ -z "$AAPT2" ]; then
	echo "export_apk: no aapt2 under $ANDROID_HOME/build-tools" >&2
	exit 1
fi
"$AAPT2" dump badging "$APK" > "${APK%.apk}.badging.txt" 2>&1 || true
grep -E "^package:|uses-permission" "${APK%.apk}.badging.txt" || true
if ! grep -q "versionName='$NAME'" "${APK%.apk}.badging.txt"; then
	echo "export_apk: the APK's versionName is not $NAME" >&2
	exit 1
fi
# The brain pack ships inside the app (export_presets.cfg include_filter):
# the files the APK holds under assets/packs/, listed beside the APK.
unzip -l "$APK" | grep -E "assets/packs/" > "${APK%.apk}.packs.txt" || true
echo "export_apk: brain pack files inside the APK:"
cat "${APK%.apk}.packs.txt"

# 7. the B2 tests against what was built
PROFILE="${HEXY_TEST_PROFILE:-${JTMP:-/tmp}/hexy-export-tests}"
mkdir -p "$PROFILE/appdata" "$PROFILE/local" "$PROFILE/xdg"
FAILS=0
for t in tests/android/test_android_manifest.gd tests/android/test_apk_pack.gd tests/voice/test_plugin_seam_traps.gd tests/android/test_manifest_patch.gd tests/android/test_native_alignment.gd; do
	if APPDATA="$PROFILE/appdata" LOCALAPPDATA="$PROFILE/local" XDG_DATA_HOME="$PROFILE/xdg" \
		HEXY_APK="$APK" HEXY_REQUIRE_MERGED=1 HEXY_REQUIRE_BUILD=1 HEXY_EXPECT_VERSION="$NAME" \
		"$GODOT" --headless --path "$ROOT" -s "res://$t" > "$ROOT/build/android/$(basename "$t" .gd).log" 2>&1; then
		echo "export_apk: PASS $t ($(grep -c '^PASS' "$ROOT/build/android/$(basename "$t" .gd).log") checks)"
	else
		FAILS=$((FAILS + 1))
		grep -E "^FAIL|problem:" "$ROOT/build/android/$(basename "$t" .gd).log" >&2 || true
		echo "export_apk: FAIL $t" >&2
	fi
done
if "$PY" "$ROOT/tools/android/check_protobuf.py" "$APK" > "$ROOT/build/android/check_protobuf.log" 2>&1; then
	echo "export_apk: PASS tools/android/check_protobuf.py"
else
	FAILS=$((FAILS + 1))
	grep -E "FAIL|cannot" "$ROOT/build/android/check_protobuf.log" >&2 || true
	echo "export_apk: FAIL tools/android/check_protobuf.py" >&2
fi
[ $FAILS -eq 0 ] || exit 1
if [ "$RELEASE" = "1" ]; then
	echo "export_apk: done $AAB $NAME $CODE"
else
	echo "export_apk: done $APK $NAME $CODE"
fi
