#!/usr/bin/env bash
# install_apk.sh -- install a built APK on one phone and PROVE it landed
# (build-order step B2, slice 2).
#
# In the first prototype an install printed Success and installed nothing,
# twice in one day (ix64-hexy docs/FIELD.md lines 121 to 137). So "Success" is
# not the answer: the phone's own record is. Before and after `adb install -r`
# this reads the package's versionName, versionCode and lastUpdateTime from
# `dumpsys package`, and passes only when the installed versionName is the
# APK's (the commit it was built from) and the install time moved.
#
#   bash tools/android/install_apk.sh <serial> <apk>
#
# It never uninstalls, never starts the app and never answers a dialog. An
# install refused because another build signed differently is on the phone is
# reported (exit 3) and left for the owner.
# Needs: ADB (or adb on PATH) and ANDROID_HOME (aapt2, to read the APK).
set -euo pipefail

SERIAL="${1:?usage: install_apk.sh <serial> <apk>}"
APK="${2:?usage: install_apk.sh <serial> <apk>}"
ADB="${ADB:-adb}"
[ -f "$APK" ] || { echo "install_apk: no APK at $APK" >&2; exit 2; }

AAPT2="$(ls -d "${ANDROID_HOME:?ANDROID_HOME is not set}"/build-tools/*/aapt2* 2>/dev/null | sort -V | tail -1)"
[ -n "$AAPT2" ] || { echo "install_apk: no aapt2 under $ANDROID_HOME/build-tools" >&2; exit 2; }
BADGE="$("$AAPT2" dump badging "$APK" | head -1)"
# Anchored: platformBuildVersionName='..' also ends in VersionName='..', and a
# loose match once read the platform's "16" as the package name.
PKG="$(printf '%s' "$BADGE" | sed -n "s/^package: name='\([^']*\)'.*/\1/p")"
WANT_NAME="$(printf '%s' "$BADGE" | sed -n "s/.* versionName='\([^']*\)'.*/\1/p")"
WANT_CODE="$(printf '%s' "$BADGE" | sed -n "s/.* versionCode='\([^']*\)'.*/\1/p")"
if [ -z "$PKG" ] || [ -z "$WANT_NAME" ] || [ -z "$WANT_CODE" ]; then
	echo "install_apk: could not read package, versionName and versionCode from $APK" >&2
	exit 2
fi
echo "install_apk: $APK is $PKG $WANT_NAME ($WANT_CODE)"

state() {
	"$ADB" -s "$SERIAL" shell dumpsys package "$PKG" 2>/dev/null | tr -d '\r' \
		| grep -E "^ *(versionName|versionCode|lastUpdateTime|firstInstallTime)=" | sed 's/^ *//' \
		| sed 's/ minSdk.*//' | sort -u | tr '\n' ' '
}
field() { printf '%s' "$1" | grep -o "$2=[^ ]*\( [0-9:]*\)\?" | head -1 | cut -d= -f2- | sed 's/ *$//'; }

BEFORE="$(state)"
echo "install_apk: before: ${BEFORE:-(not installed)}"
set +e
OUT="$("$ADB" -s "$SERIAL" install -r "$APK" 2>&1)"
RC=$?
set -e
echo "$OUT" | tail -3
if printf '%s' "$OUT" | grep -q "INSTALL_FAILED_UPDATE_INCOMPATIBLE\|signatures do not match"; then
	echo "install_apk: REFUSED -- a build signed with another key is on $SERIAL; not uninstalling it (the owner decides)" >&2
	exit 3
fi
if [ $RC -ne 0 ] || ! printf '%s' "$OUT" | grep -q "^Success"; then
	echo "install_apk: adb install failed (exit $RC)" >&2
	exit 1
fi
AFTER="$(state)"
echo "install_apk: after:  $AFTER"
GOT_NAME="$(field "$AFTER" versionName)"
GOT_CODE="$(field "$AFTER" versionCode)"
T_BEFORE="$(field "$BEFORE" lastUpdateTime)"
T_AFTER="$(field "$AFTER" lastUpdateTime)"
OK=1
[ "$GOT_NAME" = "$WANT_NAME" ] || { echo "install_apk: the phone reports versionName '$GOT_NAME', not '$WANT_NAME'" >&2; OK=0; }
[ "$GOT_CODE" = "$WANT_CODE" ] || { echo "install_apk: the phone reports versionCode '$GOT_CODE', not '$WANT_CODE'" >&2; OK=0; }
[ -n "$T_AFTER" ] && [ "$T_AFTER" != "$T_BEFORE" ] || { echo "install_apk: lastUpdateTime did not move ('$T_BEFORE' -> '$T_AFTER'): nothing was installed" >&2; OK=0; }
[ $OK -eq 1 ] || exit 1
echo "install_apk: PASS $SERIAL runs $PKG $GOT_NAME ($GOT_CODE), installed at $T_AFTER (phone clock)"
