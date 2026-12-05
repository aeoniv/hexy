#!/usr/bin/env bash
# build_plugins.sh -- build the Android plugin AARs from source
# (build-order step B2, slice 1) and stage them in addons/<mod>/bin/.
#
#   bash tools/android/build_plugins.sh            # ixmnn, ixmesh, ixloc, ixvoice, ixbody, ixcap, ixar
#
# Needs, named and never guessed (the build machine's env file sets them):
#   JAVA_HOME          a JDK 17+ (Android Studio's jbr)
#   ANDROID_HOME       the SDK; ixmnn's NDK is pinned in its build file
#                      (27.0.12077973) and CMake 3.22.1 must be installed in it
#   GRADLE_USER_HOME   the Gradle cache (on drive D: on the owner's machine)
#   TMP / TEMP         a temp folder (on drive D: on the owner's machine)
# Optional:
#   HEXY_MNN_JNI_SRC   where MNN's prebuilt .so files sit (16 MB, never in
#                      git); default: the original app's tree, read only
#   HEXY_GODOT_TEMPLATES  the Godot 4.7.1 export templates folder
#   HEXY_BODY_MODELS_SRC  where ixbody's two .task models sit (17 MB, never
#                      in git); default: the original app's tree, read only
#   HEXY_GRADLE        the gradle command (default: gradle on PATH, 8.11.1)
#
# What it writes, all git-ignored: android_plugin/libs/mnn-jni/ (a copy),
# android_plugin/libs/godot-lib.template_release.aar (extracted from the
# templates), android_plugin/local.properties, the build folders, and
# addons/<mod>/bin/{debug,release}/*.aar. addons/<mod>/bin/VERSION is
# rewritten from the Kotlin's PLUGIN_VERSION (tracked; it changes only when
# the Kotlin's version does).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PLUG="$ROOT/android_plugin"

for v in JAVA_HOME ANDROID_HOME GRADLE_USER_HOME; do
	if [ -z "${!v:-}" ]; then
		echo "build_plugins: $v is not set (source the build machine's env file first)" >&2
		exit 2
	fi
done
NDK_VERSION="27.0.12077973"
if [ ! -d "$ANDROID_HOME/ndk/$NDK_VERSION" ]; then
	echo "build_plugins: NDK $NDK_VERSION is not installed under $ANDROID_HOME/ndk" >&2
	exit 2
fi
if [ ! -d "$ANDROID_HOME/cmake/3.22.1" ]; then
	echo "build_plugins: CMake 3.22.1 is not installed under $ANDROID_HOME/cmake" >&2
	exit 2
fi

# MNN's prebuilt runtime: copied once from the named source, never committed.
MNN_SRC="${HEXY_MNN_JNI_SRC:-D:/GitHub/hexy/android_plugin/libs/mnn-jni}"
if [ ! -f "$PLUG/libs/mnn-jni/arm64-v8a/libMNN.so" ]; then
	if [ ! -f "$MNN_SRC/arm64-v8a/libMNN.so" ]; then
		echo "build_plugins: no MNN runtime at $MNN_SRC (set HEXY_MNN_JNI_SRC)" >&2
		exit 2
	fi
	mkdir -p "$PLUG/libs"
	cp -r "$MNN_SRC" "$PLUG/libs/mnn-jni"
	echo "build_plugins: copied MNN runtime from $MNN_SRC"
fi

# The Godot library the plugins compile against, from the 4.7.1 templates.
TEMPLATES="${HEXY_GODOT_TEMPLATES:-${APPDATA:-$HOME/AppData/Roaming}/Godot/export_templates/4.7.1.stable}"
if [ ! -f "$PLUG/libs/godot-lib.template_release.aar" ]; then
	if [ ! -f "$TEMPLATES/android_source.zip" ]; then
		echo "build_plugins: no android_source.zip in $TEMPLATES (set HEXY_GODOT_TEMPLATES)" >&2
		exit 2
	fi
	unzip -o -j -q "$TEMPLATES/android_source.zip" libs/release/godot-lib.template_release.aar -d "$PLUG/libs/"
	echo "build_plugins: extracted godot-lib from $TEMPLATES"
fi

# (pv1) ixbody's three MediaPipe models (gd6: pose + hand, no holistic) ride inside its AAR's assets (17 MB,
# never in git). Copied from the named source when it has them; otherwise the
# module's own fetchModel task fetches them, as the original's build did.
BODY_SRC="${HEXY_BODY_MODELS_SRC:-D:/GitHub/hexy/android_plugin/ixbody/src/main/assets}"
for model in face_landmarker.task pose_landmarker_full.task hand_landmarker.task; do
	if [ ! -s "$PLUG/ixbody/src/main/assets/$model" ] && [ -s "$BODY_SRC/$model" ]; then
		mkdir -p "$PLUG/ixbody/src/main/assets"
		cp "$BODY_SRC/$model" "$PLUG/ixbody/src/main/assets/$model"
		echo "build_plugins: copied ixbody's $model from $BODY_SRC"
	fi
done
# (b206, pose rate) the CPU fallback's lite body model, from ix64-avatar's tools/ (read only);
# else fetchModel fetches it.
LITE_SRC="${HEXY_POSE_LITE_SRC:-D:/GitHub/ix64-avatar/tools/pose_landmarker_lite.task}"
if [ ! -s "$PLUG/ixbody/src/main/assets/pose_landmarker_lite.task" ] && [ -s "$LITE_SRC" ]; then
	mkdir -p "$PLUG/ixbody/src/main/assets"
	cp "$LITE_SRC" "$PLUG/ixbody/src/main/assets/pose_landmarker_lite.task"
	echo "build_plugins: copied ixbody's pose_landmarker_lite.task from $LITE_SRC"
fi
# (port batch 4) the detector rides in ixbody's AAR again, as in the first prototype
# (D:/GitHub/ix64-hexy android_plugin/ixbody/src/main/assets, read only); else fetchModel fetches it.
FINDER_SRC="${HEXY_FINDER_MODEL_SRC:-D:/GitHub/ix64-hexy/android_plugin/ixbody/src/main/assets}"
if [ ! -s "$PLUG/ixbody/src/main/assets/efficientdet_lite0.tflite" ] && [ -s "$FINDER_SRC/efficientdet_lite0.tflite" ]; then
	mkdir -p "$PLUG/ixbody/src/main/assets"
	cp "$FINDER_SRC/efficientdet_lite0.tflite" "$PLUG/ixbody/src/main/assets/efficientdet_lite0.tflite"
	echo "build_plugins: copied ixbody's efficientdet_lite0.tflite from $FINDER_SRC"
fi

# The SDK path, machine-local.
printf 'sdk.dir=%s\n' "$(printf '%s' "$ANDROID_HOME" | sed 's/:/\\:/')" > "$PLUG/local.properties"

GRADLE="${HEXY_GRADLE:-gradle}"
JTMP="${TMP:-${TEMP:-}}"
GRADLE_ARGS=(--no-daemon -p "$PLUG")
if [ -n "$JTMP" ]; then
	export GRADLE_OPTS="${GRADLE_OPTS:-} -Djava.io.tmpdir=$JTMP"
fi
"$GRADLE" "${GRADLE_ARGS[@]}" exportAllAars

for mod in ixmnn ixmesh ixloc ixvoice ixbody ixcap ixar; do
	for flavour in debug release; do
		aar="$ROOT/addons/$mod/bin/$flavour/$mod-$flavour.aar"
		if [ ! -f "$aar" ]; then
			echo "build_plugins: $mod/$flavour was not staged at $aar" >&2
			exit 1
		fi
	done
	echo "build_plugins: $mod $(cat "$ROOT/addons/$mod/bin/VERSION")"
done
