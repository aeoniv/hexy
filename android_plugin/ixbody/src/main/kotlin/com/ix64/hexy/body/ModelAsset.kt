package com.ix64.hexy.body

import android.content.Context
import java.io.FileInputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.channels.FileChannel

/**
 * (gd6, build 752/754: the Fold's /data full, `body_fault pose model missing or unloadable`)
 * A MODEL READ STRAIGHT FROM THE APK, never through a cache. `setModelAssetPath` makes
 * MediaPipe unpack the .task into `cache/mediapipe_asset_cache`, and Android's installd
 * purges that folder whenever storage runs low: the pose graph then fails to build.
 *
 * The asset is memory-mapped where the APK stores it uncompressed (`noCompress` "task" in
 * this module's build; the map reads the APK's own bytes). Where a packager compressed it
 * anyway, it is read once into a direct ByteBuffer (heap only, no file). Either way the
 * buffer goes to `BaseOptions.setModelAssetBuffer`.
 */
internal object ModelAsset {
	fun buffer(ctx: Context, name: String): ByteBuffer {
		try {
			ctx.assets.openFd(name).use { fd ->
				FileInputStream(fd.fileDescriptor).use { s ->
					return s.channel.map(FileChannel.MapMode.READ_ONLY, fd.startOffset, fd.declaredLength)
				}
			}
		} catch (_: java.io.FileNotFoundException) {
			// a compressed asset has no file descriptor: read it whole below
		}
		ctx.assets.open(name).use { input ->
			val bytes = input.readBytes()
			val out = ByteBuffer.allocateDirect(bytes.size).order(ByteOrder.nativeOrder())
			out.put(bytes)
			out.rewind()
			return out
		}
	}

	/** The cause in words for a fault line: its class and its message. */
	fun why(t: Throwable): String {
		val root = generateSequence(t) { it.cause }.last()
		return "${root.javaClass.simpleName}: ${root.message ?: "no message"}".take(160)
	}
}
