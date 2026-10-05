import java.net.URL

plugins {
	// compileSdk, minSdk, Java/Kotlin 17 and the compileOnly godot-lib
	// coordinate all live in buildSrc/src/main/kotlin/ix64.android.plugin.gradle.kts.
	id("ix64.android.plugin")
}

android {
	namespace = "com.ix64.hexy.body"
	// The .task bundle is already compressed weights; letting aapt squeeze it
	// again inflates the APK and costs startup time for nothing.
	androidResources { noCompress += listOf("task", "tflite") }
}

dependencies {
	// The engine. Unlike MNN, MediaPipe publishes a real Maven artifact with
	// its native libraries inside it, which is most of why this slice is a
	// week and an MNN face-graph port would not have been.
	// 0.10.26 (pv2): the smallest version checked whose native library is
	// aligned to 16 KB pages, as the Play Store requires (0.10.14: 4 KB;
	// 0.10.25 not checked). The API ixbody calls is the same; four option
	// setters take boolean instead of Boolean, which the Kotlin compiles as is.
	implementation("com.google.mediapipe:tasks-vision:0.10.26")

	val cameraX = "1.4.1"
	implementation("androidx.camera:camera-core:$cameraX")
	implementation("androidx.camera:camera-camera2:$cameraX")
	implementation("androidx.camera:camera-lifecycle:$cameraX")

	implementation("androidx.core:core-ktx:1.15.0")
}

/**
 * THE MODELS THAT RIDE INSIDE THE APK, fetched at build time into the aar's
 * assets. Two: the face model and the holistic pose model.
 *
 * Not committed: 3.7 MB of binary that git would carry forever, from a
 * content-addressed URL that never changes. Same arrangement ixmirror uses in
 * ix64-avatar; a checkout that already has a copy in `tools/` is used instead
 * of the network, so a build on a plane still works.
 *
 * They are the exception that proves the ModelStore rule: the LLM weights are hundreds of megabytes and are
 * fetched at first run (`scripts/net/asset_bootstrap.gd`), while this is a few
 * megabytes that must be there the first time somebody presses the toggle. A
 * bootstrap download standing between a person and their own camera would be a
 * worse trade than 3.7 MB of APK.
 *
 * `holistic_landmarker.task` (14 MB) is a body, a face mesh and both hands in
 * ONE graph — the pose lane. It and the face model are the only two left.
 *
 * DROPPED 2026-09-23: `efficientdet_lite0.tflite` (now fetched at runtime by
 * GDScript into external files), `gesture_recognizer.task` and
 * `pose_landmarker_heavy.task` — a frozen verdict is never a vote.
 */
val models = mapOf(
	"face_landmarker.task" to
		"https://storage.googleapis.com/mediapipe-models/face_landmarker/face_landmarker/float16/1/face_landmarker.task",
	"holistic_landmarker.task" to
		"https://storage.googleapis.com/mediapipe-models/holistic_landmarker/holistic_landmarker/float16/latest/holistic_landmarker.task")

val fetchModel by tasks.registering {
	val assets = file("src/main/assets")
	val toolsDir = rootProject.file("../tools")
	outputs.files(models.keys.map { File(assets, it) })
	doLast {
		assets.mkdirs()
		models.forEach { (name, url) ->
			val dest = File(assets, name)
			if (dest.exists() && dest.length() > 0) return@forEach
			val local = File(toolsDir, name)
			if (local.exists() && local.length() > 0) {
				local.copyTo(dest, overwrite = true)
				logger.lifecycle("ixbody: copied $name from tools/")
			} else {
				logger.lifecycle("ixbody: downloading $name")
				URL(url).openStream().use { input ->
					dest.outputStream().use { input.copyTo(it) }
				}
			}
		}
	}
}

tasks.named("preBuild") { dependsOn(fetchModel) }
