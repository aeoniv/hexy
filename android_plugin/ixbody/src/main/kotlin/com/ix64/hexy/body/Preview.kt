package com.ix64.hexy.body

import android.graphics.Bitmap
import android.util.Log
import java.io.ByteArrayOutputStream

/**
 * ONE PICTURE, DOWNSCALED AND COMPRESSED — the helper both camera lanes share.
 *
 * It was [IxFinder.sendPreview]'s private body until the FACE lane needed the
 * same thing. Two copies of a downscale-and-JPEG would be two places to get the
 * long edge, the quality, or the privacy promise subtly different, and the
 * privacy promise is the half that must not drift.
 *
 * WHAT CROSSES THE JNI BOUNDARY IS BYTES. Not a bitmap, not a handle, not a
 * path — an opaque blob Godot decodes straight into a texture and drops.
 * Nothing on the other side can hold it, name it, or put it anywhere, exactly
 * as there has never been a path for a detection. The frames these bytes are
 * made from are the ones a lane is ALREADY analysing: no second camera, no
 * second bitmap off the sensor, and no CameraX Preview use case, which would
 * have been a second binding to arbitrate.
 *
 * A FAILURE HERE IS SILENT, and that is deliberate in both lanes. A preview is a
 * convenience on top of a working analyzer; a fault sentence about a compression
 * a person cannot act on would be the app complaining while the thing the
 * picture is drawn under goes on working perfectly.
 */
internal object Preview {

	private const val TAG = "IxPreview"

	/**
	 * 360 px on the long edge at quality 55 is about 12-18 KB a frame: a room,
	 * recognisably, on a phone screen, at a JNI cost that disappears next to a
	 * MediaPipe graph's. Ten a second is smooth enough to aim with and a
	 * fraction of what either analyzer runs at, so a preview can never be the
	 * thing that slows the finding — or the skeleton — down.
	 */
	const val EVERY_MS = 100L
	const val EDGE = 360
	const val QUALITY = 55

	/** The JPEG, or null. See the class note on why null is silent. */
	fun jpeg(src: Bitmap, edge: Int = EDGE, quality: Int = QUALITY): ByteArray? {
		return try {
			val scale = minOf(1.0f,
				edge.toFloat() / maxOf(src.width, src.height).toFloat())
			val w = maxOf(1, (src.width * scale).toInt())
			val h = maxOf(1, (src.height * scale).toInt())
			val small = if (w == src.width && h == src.height) src
				else Bitmap.createScaledBitmap(src, w, h, true)
			val out = ByteArrayOutputStream(24 * 1024)
			if (!small.compress(Bitmap.CompressFormat.JPEG, quality, out)) null
			else out.toByteArray()
		} catch (t: Throwable) {
			Log.w(TAG, "preview", t)
			null
		}
	}
}
