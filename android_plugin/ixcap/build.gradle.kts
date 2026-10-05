plugins {
	// compileSdk, minSdk, Java/Kotlin 17 and the compileOnly godot-lib
	// coordinate all live in buildSrc/src/main/kotlin/ix64.android.plugin.gradle.kts.
	id("ix64.android.plugin")
}

android {
	namespace = "com.ix64.hexy.cap"
}

dependencies {
	// The SAME CameraX version ixbody compiles against. Two versions of one
	// native library in one APK is the dual-registry crash ix64-avatar paid for
	// once already; Gradle would resolve it silently and the loser's symbols
	// would go missing at runtime.
	val cameraX = "1.4.1"
	implementation("androidx.camera:camera-core:$cameraX")
	implementation("androidx.camera:camera-camera2:$cameraX")
	implementation("androidx.camera:camera-lifecycle:$cameraX")
	// The one ixbody does not need: VideoCapture, Recorder and the MP4 muxer.
	implementation("androidx.camera:camera-video:$cameraX")

	implementation("androidx.core:core-ktx:1.15.0")
}
