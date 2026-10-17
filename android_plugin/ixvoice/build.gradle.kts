plugins {
	// compileSdk, minSdk, Java/Kotlin 17 and the compileOnly godot-lib
	// coordinate all live in buildSrc/src/main/kotlin/ix64.android.plugin.gradle.kts.
	id("ix64.android.plugin")
}

android {
	// The on-device recognizer road is guarded at runtime on API 31 rather than
	// in the manifest, so a phone below it still installs and still gets an
	// honest refusal.
	namespace = "com.ix64.hexy.voice"
}

dependencies {
	// NO ENGINE DEPENDENCY. ASR and TTS are both in android.speech, which is
	// the platform: this plugin ships zero weights and pulls zero Maven
	// artifacts beyond core-ktx's permission helper. That is the whole reason
	// voice is a week and not a quarter.
	implementation("androidx.core:core-ktx:1.15.0")

	// (ck1) The matched filter is pure Kotlin, proven on the JVM with
	// synthesized PCM: ./gradlew :ixvoice:testDebugUnitTest
	testImplementation("junit:junit:4.13.2")
}
