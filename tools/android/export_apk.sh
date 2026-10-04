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
#   6. the merged manifest the build packaged is kept beside the APK and in
#      build/android/merged_manifest.xml, and the APK's own manifest is read
#      with aapt2 (versionName and permissions);
#   7. the B2 tests run against what was built, with absence a FAIL:
#      tests/android/test_android_manifest.gd, tests/voice/test_plugin_seam_traps.gd,
#      tests/android/test_manifest_patch.gd.
#
#   bash tools/android/export_apk.sh [OUT_DIR]
#
# Needs: GODOT, JAVA_HOME, ANDROID_HOME, GRADLE_USER_HOME (the build machine's
# env file). The export uses Godot's own editor settings (JDK and SDK paths,
# the debug keystore). The tests run with APPDATA redirected to a temp folder
# (HEXY_TEST_PROFILE, default $TMP/hexy-export-tests) so they never write into
# the real Godot profile.
# Optional: HEXY_GRADLE_XMX (default 1536m) for the template's Gradle daemon.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:-$ROOT/build/android}"
PY="${PYTHON:-python}"

for v in GODOT JAVA_HOME ANDROID_HOME GRADLE_USER_HOME; do
	if [ -z "${!v:-}" ]; then
		echo "export_apk: $v is not set (source the build machine's env file first)" >&2
		exit 2
	fi
done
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
APK="$OUT/hexy-port-$SHA-debug.apk"
echo "export_apk: versionName $NAME, versionCode $CODE -> $APK"

# 5. the export
rm -f "$APK"
LOG="$ROOT/build/android/export-$SHA.log"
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

# 6. the merged manifest the build packaged, and the APK's own
MERGED=""
for cand in $(find "$ROOT/android/build/build/intermediates" -path "*ebug*" -name AndroidManifest.xml 2>/dev/null | grep -E "packaged_manifests|merged_manifest/" | sort); do
	MERGED="$cand"
	case "$cand" in *packaged_manifests*) break ;; esac
done
if [ -z "$MERGED" ]; then
	echo "export_apk: the build left no merged manifest under android/build/build/intermediates" >&2
	exit 1
fi
cp "$MERGED" "$ROOT/build/android/merged_manifest.xml"
cp "$MERGED" "${APK%.apk}.manifest.xml"
echo "export_apk: merged manifest from ${MERGED#$ROOT/}"
AAPT2="$(ls -d "$ANDROID_HOME"/build-tools/*/aapt2* 2>/dev/null | sort -V | tail -1)"
if [ -n "$AAPT2" ]; then
	"$AAPT2" dump badging "$APK" > "${APK%.apk}.badging.txt" 2>&1 || true
	grep -E "^package:|uses-permission" "${APK%.apk}.badging.txt" || true
	if ! grep -q "versionName='$NAME'" "${APK%.apk}.badging.txt"; then
		echo "export_apk: the APK's versionName is not $NAME" >&2
		exit 1
	fi
fi

# 7. the B2 tests against what was built
PROFILE="${HEXY_TEST_PROFILE:-${JTMP:-/tmp}/hexy-export-tests}"
mkdir -p "$PROFILE/appdata" "$PROFILE/local" "$PROFILE/xdg"
FAILS=0
for t in tests/android/test_android_manifest.gd tests/voice/test_plugin_seam_traps.gd tests/android/test_manifest_patch.gd; do
	if APPDATA="$PROFILE/appdata" LOCALAPPDATA="$PROFILE/local" XDG_DATA_HOME="$PROFILE/xdg" \
		HEXY_REQUIRE_MERGED=1 HEXY_REQUIRE_BUILD=1 HEXY_EXPECT_VERSION="$NAME" \
		"$GODOT" --headless --path "$ROOT" -s "res://$t" > "$ROOT/build/android/$(basename "$t" .gd).log" 2>&1; then
		echo "export_apk: PASS $t ($(grep -c '^PASS' "$ROOT/build/android/$(basename "$t" .gd).log") checks)"
	else
		FAILS=$((FAILS + 1))
		grep -E "^FAIL|problem:" "$ROOT/build/android/$(basename "$t" .gd).log" >&2 || true
		echo "export_apk: FAIL $t" >&2
	fi
done
[ $FAILS -eq 0 ] || exit 1
echo "export_apk: done $APK $NAME $CODE"
