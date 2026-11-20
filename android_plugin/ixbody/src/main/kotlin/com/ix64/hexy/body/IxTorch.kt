package com.ix64.hexy.body

import android.content.Context
import android.hardware.camera2.CameraAccessException
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager

/**
 * (gd6) THE TORCH: the back camera's flash as a lamp, through
 * CameraManager.setTorchMode (no CAMERA permission needed for the torch alone).
 * [set] answers "" when done, else one reason ("no flash", "camera in use", ...);
 * it never throws. Remote-control action "torch" (scripts/logic/body/body_remote.gd).
 */
class IxTorch(private val ctx: Context) {
	private var lit = false

	private fun manager(): CameraManager? =
		ctx.getSystemService(Context.CAMERA_SERVICE) as? CameraManager

	/** The back camera with a flash, or null. */
	private fun flashId(cm: CameraManager): String? = try {
		cm.cameraIdList.firstOrNull { id ->
			val c = cm.getCameraCharacteristics(id)
			c.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true &&
				c.get(CameraCharacteristics.LENS_FACING) == CameraCharacteristics.LENS_FACING_BACK
		}
	} catch (e: Exception) {
		null
	}

	fun set(on: Boolean): String {
		val cm = manager() ?: return "no camera service"
		val id = flashId(cm) ?: return "no flash"
		return try {
			cm.setTorchMode(id, on)
			lit = on
			""
		} catch (e: CameraAccessException) {
			when (e.reason) {
				CameraAccessException.CAMERA_IN_USE, CameraAccessException.MAX_CAMERAS_IN_USE -> "camera in use"
				CameraAccessException.CAMERA_DISABLED -> "camera disabled"
				else -> "camera error ${e.reason}"
			}
		} catch (e: IllegalArgumentException) {
			"no flash"
		} catch (e: Exception) {
			e.javaClass.simpleName
		}
	}

	fun isOn(): Boolean = lit
}
