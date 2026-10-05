plugins {
	// compileSdk, minSdk, Java/Kotlin 17 and the compileOnly godot-lib
	// coordinate all live in buildSrc/src/main/kotlin/ix64.android.plugin.gradle.kts.
	id("ix64.android.plugin")
}

// Opt-in only. A qualified root is produced by training/build-pinned-runtime.ps1
// and contains one coherent, hash-manifested MNN/Express/Train/llm family.
val pinnedRuntimeRoot = providers.gradleProperty("ixmnnPinnedRuntimeRoot").orNull
	?.takeIf { it.isNotBlank() }
	?.let { file(it).canonicalFile }

android {
	namespace = "com.ix64.hexy.mnn"
	// The NDK is named, not left to the Android Gradle plugin's default, so every
	// build machine compiles the bridge with the same one (build-order B2).
	ndkVersion = "27.0.12077973"
	defaultConfig {
		// NOT an override of the convention's compileSdk/minSdk: those are
		// inherited. This is the native half MNN needs and no sibling does —
		// two ABIs and the STL the prebuilt libMNN.so was built against.
		ndk {
			abiFilters += if (pinnedRuntimeRoot != null) {
				listOf("arm64-v8a")
			} else {
				listOf("arm64-v8a", "armeabi-v7a")
			}
		}
		externalNativeBuild {
			cmake {
				// MNN's prebuilt .so files are built against libc++_shared;
				// our bridge must use the same STL or std::string crosses the
				// boundary with a different layout.
				arguments += listOf("-DANDROID_STL=c++_shared")
				// 16 KB pages (pv2): the Play Store refuses an app targeting
				// Android 15+ whose .so has a LOAD segment aligned under 16 KB.
				// NDK 27 links 4 KB by default; this flag makes the bridge
				// load on 4 KB and 16 KB devices alike (NDK r28 does it by itself).
				arguments += "-DANDROID_SUPPORT_FLEXIBLE_PAGE_SIZES=ON"
				if (pinnedRuntimeRoot != null) {
					arguments += "-DIXMNN_PINNED_RUNTIME_ROOT=${pinnedRuntimeRoot.invariantSeparatorsPath}"
				}
				cppFlags += "-fexceptions"
			}
		}
	}

	externalNativeBuild {
		cmake {
			path = file("src/main/cpp/CMakeLists.txt")
			version = "3.22.1"
		}
	}

	packaging {
		// libc++_shared.so arrives twice: once from libs/mnn-jni (it ships in
		// MNN's release zip and libMNN.so needs it) and once from the NDK for
		// our own bridge. They are the same library; take one.
		jniLibs.pickFirsts += "**/libc++_shared.so"
		if (pinnedRuntimeRoot != null) {
			// The qualification manifest hashes the exact coherent family. Do not
			// let AGP rewrite those files while assembling the AAR.
			jniLibs.keepDebugSymbols += setOf(
				"**/libMNN.so",
				"**/libMNN_Express.so",
				"**/libMNNTrain.so",
				"**/libMNNTrainUtils.so",
				"**/libllm.so",
				"**/libc++_shared.so",
			)
		}
	}
	// MNN ships no AAR and no Maven artifact (checked releases up to 3.6.1:
	// every android asset is a zip of bare .so files). So the runtime arrives
	// as loose jniLibs unpacked from mnn_<ver>_android_*.zip into libs/mnn-jni/
	// — see README. libMNN.so is what System.loadLibrary("MNN") resolves;
	// libc++_shared.so must travel with it or the load fails.
	sourceSets["main"].jniLibs.srcDir(pinnedRuntimeRoot ?: rootProject.file("libs/mnn-jni"))
}

dependencies {
	implementation("androidx.core:core-ktx:1.15.0")

	// No CameraX: the original declared it for a back lens (IxLens) whose
	// source is not in this module; the camera comes with step B11.

	testImplementation("junit:junit:4.13.2")
	testImplementation("org.json:json:20240303")
}
