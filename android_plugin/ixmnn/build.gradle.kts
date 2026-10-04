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

	// The one-shot back lens (IxLens, Phase 6). Same CameraX version ixbody
	// pins — two plugins in one APK resolving to two CameraX versions is a
	// dependency fight nobody wins, and the front and back lenses have no
	// reason to disagree about which library they are.
	val cameraX = "1.4.1"
	implementation("androidx.camera:camera-core:$cameraX")
	implementation("androidx.camera:camera-camera2:$cameraX")
	implementation("androidx.camera:camera-lifecycle:$cameraX")

	testImplementation("junit:junit:4.13.2")
	testImplementation("org.json:json:20240303")
}
