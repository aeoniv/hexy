package com.ix64.hexy.ar

import android.Manifest
import android.content.pm.PackageManager
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLSurface
import android.opengl.GLES11Ext
import android.opengl.GLES20
import android.os.Handler
import android.os.HandlerThread
import android.util.Log
import androidx.core.content.ContextCompat
import com.google.ar.core.Anchor
import com.google.ar.core.ArCoreApk
import com.google.ar.core.Config
import com.google.ar.core.Plane
import com.google.ar.core.Pose
import com.google.ar.core.Session
import com.google.ar.core.TrackingState
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.UUID

/** Bump with any change to the GDScript seam; ArRoom.NEEDS must match. */
const val PLUGIN_VERSION = "ixar/1"

/**
 * ROOM ANCHORS — an ARCore session on the back camera, no rendering.
 *
 * ARCore needs a GL camera texture to update, so the session runs on its own
 * thread with a 1x1 pbuffer EGL context and an OES texture nobody draws. It
 * ticks at ~10 Hz: planes, a hit-test at screen centre on request, anchor poses.
 *
 * WHAT CROSSES: JSON strings and plain values. Signals:
 * `anchors_changed(json)`, `ar_state(state, reason)`.
 *
 * PERSISTENCE: local ARCore anchors do not survive a session, so each room's
 * anchors are kept as session-frame poses in files/ar_rooms/<room>.json and
 * re-created at those poses on start (approximate across launches; exact within).
 *
 * NEVER THROWS INTO GODOT: every entry point catches and reports through
 * `ar_state("fault", why)` or a returned reason.
 */
class IxAr(godot: Godot) : GodotPlugin(godot) {

	private val tag = "IxAr"
	private var thread: HandlerThread? = null
	private var handler: Handler? = null
	private var session: Session? = null
	private var room: String = "default"
	private val anchors = LinkedHashMap<String, Anchor>()
	@Volatile private var lastJson: String = "[]"
	@Volatile private var lastFp: String = ""
	private var camPose: Pose? = null
	private var installAsked = false
	private var running = false

	private var eglDisplay: EGLDisplay = EGL14.EGL_NO_DISPLAY
	private var eglContext: EGLContext = EGL14.EGL_NO_CONTEXT
	private var eglSurface: EGLSurface = EGL14.EGL_NO_SURFACE
	private var camTex = 0

	override fun getPluginName() = "IxAr"

	override fun getPluginSignals(): Set<SignalInfo> = setOf(
		SignalInfo("anchors_changed", String::class.java),
		SignalInfo("ar_state", String::class.java, String::class.java),
	)

	@UsedByGodot fun version(): String = PLUGIN_VERSION

	/** "" when AR can run here, otherwise the reason (never throws). */
	@UsedByGodot
	fun support_reason(): String {
		val act = activity ?: return "no activity"
		return try {
			val a = ArCoreApk.getInstance().checkAvailability(act)
			when {
				a == ArCoreApk.Availability.SUPPORTED_INSTALLED -> ""
				a.isTransient -> "checking"
				a == ArCoreApk.Availability.SUPPORTED_NOT_INSTALLED -> "arcore not installed"
				a == ArCoreApk.Availability.SUPPORTED_APK_TOO_OLD -> "arcore too old"
				else -> "device unsupported"
			}
		} catch (t: Throwable) {
			"arcore check failed: ${t.message}"
		}
	}

	/** Asks Play Services for AR to install (user-facing prompt). Returns reason or "". */
	@UsedByGodot
	fun request_install(): String {
		val act = activity ?: return "no activity"
		return try {
			val s = ArCoreApk.getInstance().requestInstall(act, !installAsked)
			installAsked = true
			if (s == ArCoreApk.InstallStatus.INSTALLED) "" else "install requested"
		} catch (t: Throwable) {
			"install failed: ${t.message}"
		}
	}

	/** Starts the session for [roomId]. Returns "" or the reason it did not. */
	@UsedByGodot
	fun start(roomId: String): String {
		val act = activity ?: return "no activity"
		val why = support_reason()
		if (why.isNotEmpty()) return why
		if (ContextCompat.checkSelfPermission(act, Manifest.permission.CAMERA)
			!= PackageManager.PERMISSION_GRANTED) return "camera permission"
		if (running) stop()
		room = sanitize(roomId)
		val t = HandlerThread("IxAr").also { it.start() }
		thread = t
		handler = Handler(t.looper)
		running = true
		handler?.post {
			try {
				setupGl()
				val s = Session(act)
				val cfg = Config(s)
				cfg.planeFindingMode = Config.PlaneFindingMode.HORIZONTAL_AND_VERTICAL
				cfg.updateMode = Config.UpdateMode.LATEST_CAMERA_IMAGE
				cfg.focusMode = Config.FocusMode.AUTO
				s.configure(cfg)
				s.setCameraTextureName(camTex)
				s.resume()
				session = s
				restore()
				emit("ar_state", "running", "")
				handler?.post(tick)
			} catch (t: Throwable) {
				Log.w(tag, "start failed", t)
				emit("ar_state", "fault", "start: ${t.javaClass.simpleName}: ${t.message}")
				teardown()
			}
		}
		return ""
	}

	@UsedByGodot
	fun stop() {
		running = false
		val h = handler ?: return
		h.post { teardown() }
		thread?.quitSafely()
		thread = null
		handler = null
	}

	/** Hit-test at screen centre; places an anchor on the first plane hit. Returns id or "". */
	@UsedByGodot
	fun place_anchor(): String {
		val h = handler ?: return ""
		val id = UUID.randomUUID().toString().substring(0, 8)
		h.post {
			try {
				val s = session ?: return@post
				val frame = s.update()
				val w = activity?.window?.decorView?.width ?: 1
				val hgt = activity?.window?.decorView?.height ?: 1
				s.setDisplayGeometry(0, w, hgt)
				val hit = frame.hitTest(w / 2f, hgt / 2f).firstOrNull { r ->
					val tr = r.trackable
					tr is Plane && tr.isPoseInPolygon(r.hitPose) && tr.trackingState == TrackingState.TRACKING
				}
				if (hit == null) {
					emit("ar_state", "no_plane", "no plane at centre")
					return@post
				}
				anchors[id] = hit.createAnchor()
				save()
				publish(force = true)
			} catch (t: Throwable) {
				emit("ar_state", "fault", "place: ${t.message}")
			}
		}
		return id
	}

	@UsedByGodot
	fun remove_anchor(id: String) {
		handler?.post {
			anchors.remove(id)?.detach()
			save()
			publish(force = true)
		}
	}

	/** JSON array: [{id, x, y, z, distance, tracking}]. */
	@UsedByGodot fun anchors(): String = lastJson

	@UsedByGodot fun plane_count(): Int = planes

	@Volatile private var planes = 0

	private val tick = object : Runnable {
		override fun run() {
			if (!running) return
			try {
				val s = session
				if (s != null) {
					val frame = s.update()
					camPose = frame.camera.pose
					planes = s.getAllTrackables(Plane::class.java)
						.count { it.trackingState == TrackingState.TRACKING && it.subsumedBy == null }
					publish(force = false)
				}
			} catch (t: Throwable) {
				Log.w(tag, "tick", t)
			}
			handler?.postDelayed(this, 100)
		}
	}

	private fun publish(force: Boolean) {
		val cam = camPose
		val arr = JSONArray()
		val fp = StringBuilder()
		for ((id, a) in anchors) {
			val p = a.pose
			val d = if (cam == null) -1.0 else {
				val dx = p.tx() - cam.tx(); val dy = p.ty() - cam.ty(); val dz = p.tz() - cam.tz()
				Math.sqrt((dx * dx + dy * dy + dz * dz).toDouble())
			}
			val state = a.trackingState.name.lowercase()
			arr.put(JSONObject().put("id", id).put("x", p.tx().toDouble()).put("y", p.ty().toDouble())
				.put("z", p.tz().toDouble()).put("distance", d).put("tracking", state))
			fp.append(id).append(state).append(';')
		}
		lastJson = arr.toString()
		val f = fp.toString()
		if (force || f != lastFp) {
			lastFp = f
			emit("anchors_changed", lastJson)
		}
	}

	private fun roomFile(): File? {
		val dir = File(activity?.filesDir ?: return null, "ar_rooms")
		dir.mkdirs()
		return File(dir, "$room.json")
	}

	private fun save() {
		try {
			val arr = JSONArray()
			for ((id, a) in anchors) {
				val p = a.pose
				val t = FloatArray(3); val q = FloatArray(4)
				p.getTranslation(t, 0); p.getRotationQuaternion(q, 0)
				arr.put(JSONObject().put("id", id)
					.put("t", JSONArray(t.map { it.toDouble() }))
					.put("q", JSONArray(q.map { it.toDouble() })))
			}
			roomFile()?.writeText(JSONObject().put("v", 1).put("anchors", arr).toString())
		} catch (t: Throwable) {
			Log.w(tag, "save", t)
		}
	}

	private fun restore() {
		val s = session ?: return
		val f = roomFile() ?: return
		if (!f.exists()) return
		try {
			val arr = JSONObject(f.readText()).optJSONArray("anchors") ?: return
			for (i in 0 until arr.length()) {
				val o = arr.getJSONObject(i)
				val t = o.getJSONArray("t"); val q = o.getJSONArray("q")
				val pose = Pose(
					floatArrayOf(t.getDouble(0).toFloat(), t.getDouble(1).toFloat(), t.getDouble(2).toFloat()),
					floatArrayOf(q.getDouble(0).toFloat(), q.getDouble(1).toFloat(),
						q.getDouble(2).toFloat(), q.getDouble(3).toFloat()))
				anchors[o.getString("id")] = s.createAnchor(pose)
			}
			publish(force = true)
		} catch (t: Throwable) {
			Log.w(tag, "restore", t)
		}
	}

	private fun setupGl() {
		eglDisplay = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
		val ver = IntArray(2)
		EGL14.eglInitialize(eglDisplay, ver, 0, ver, 1)
		val attrs = intArrayOf(EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
			EGL14.EGL_SURFACE_TYPE, EGL14.EGL_PBUFFER_BIT, EGL14.EGL_NONE)
		val cfgs = arrayOfNulls<EGLConfig>(1); val n = IntArray(1)
		EGL14.eglChooseConfig(eglDisplay, attrs, 0, cfgs, 0, 1, n, 0)
		eglContext = EGL14.eglCreateContext(eglDisplay, cfgs[0], EGL14.EGL_NO_CONTEXT,
			intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE), 0)
		eglSurface = EGL14.eglCreatePbufferSurface(eglDisplay, cfgs[0],
			intArrayOf(EGL14.EGL_WIDTH, 1, EGL14.EGL_HEIGHT, 1, EGL14.EGL_NONE), 0)
		EGL14.eglMakeCurrent(eglDisplay, eglSurface, eglSurface, eglContext)
		val tex = IntArray(1)
		GLES20.glGenTextures(1, tex, 0)
		camTex = tex[0]
		GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, camTex)
	}

	private fun teardown() {
		try { anchors.values.forEach { it.detach() } } catch (_: Throwable) {}
		anchors.clear()
		try { session?.pause(); session?.close() } catch (_: Throwable) {}
		session = null
		if (eglDisplay != EGL14.EGL_NO_DISPLAY) {
			EGL14.eglMakeCurrent(eglDisplay, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
			EGL14.eglDestroySurface(eglDisplay, eglSurface)
			EGL14.eglDestroyContext(eglDisplay, eglContext)
			EGL14.eglTerminate(eglDisplay)
		}
		eglDisplay = EGL14.EGL_NO_DISPLAY
	}

	override fun onMainPause() { if (running) handler?.post { try { session?.pause() } catch (_: Throwable) {} } }
	override fun onMainResume() { if (running) handler?.post { try { session?.resume() } catch (_: Throwable) {} } }
	override fun onMainDestroy() { stop() }

	private fun emit(name: String, vararg args: Any) = emitSignal(name, *args)

	private fun sanitize(s: String): String =
		s.replace(Regex("[^A-Za-z0-9_-]"), "_").ifEmpty { "default" }.take(48)
}
