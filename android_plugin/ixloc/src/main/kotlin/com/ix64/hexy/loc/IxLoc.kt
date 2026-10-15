package com.ix64.hexy.loc

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.GeomagneticField
import android.location.Location
import android.net.Uri
import android.os.Build
import android.os.Looper
import android.provider.Settings
import android.util.Log
import android.view.Surface
import androidx.core.content.ContextCompat
import com.google.android.gms.location.FusedLocationProviderClient
import com.google.android.gms.location.LocationCallback
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationResult
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.sin

/**
 * THE VERSION THIS AAR ANSWERS TO. Bump the number with ANY change to the seam
 * this plugin presents to GDScript — a new @UsedByGodot method, a changed
 * signature, a new or renamed signal — and bump the matching `NEEDS` in every
 * GDScript seam that binds it (`scripts/seam.gd` lists them).
 *
 * WHY IT EXISTS. The AARs are gitignored build output staged by
 * `./gradlew exportAllAars`. A forgotten stage ships an OLD plugin under a NEW
 * script, and the failure is silent: the call lands on a method that is not
 * there, or worse, on one that still is and means something else. The handshake
 * turns that into one loud line at attach and a degrade to the mock.
 *
 * `./gradlew exportAllAars` copies this string into addons/ixloc/bin/VERSION,
 * which IS tracked — so what was staged is readable in a diff.
 */
const val PLUGIN_VERSION = "ixloc/4"

/**
 * Where the owner's *body* is, and which way it is facing, for
 * scripts/social/geo.gd.
 *
 * TWO SENSES, ONE PLUGIN
 * - Position, from FusedLocationProvider.
 * - Heading, from the rotation-vector sensor.
 *
 * ACCURACY IS DUTY-CYCLED, NOT CHOSEN ONCE. The first version asked for
 * PRIORITY_BALANCED_POWER_ACCURACY forever, which never engages GNSS: every fix
 * was a cell/wifi centroid at acc≈2000 m and nothing downstream could place
 * anyone. But battery is a project law (half a day, minimum), and a phone
 * holding GPS open all day is not a companion you wear. So the mode follows the
 * screen: HIGH accuracy at a 2 s interval while the radar dial is open or
 * guidance is running, BALANCED at 10 s the moment it closes. `set_mode(high)`
 * is the whole API; scripts/social/radar.gd calls it on open and close through
 * Geo.
 *
 * HEADING IS TRUE NORTH once a fix has landed. TYPE_ROTATION_VECTOR's azimuth is
 * measured from *magnetic* north, and the field does not point at the pole: the
 * difference is the magnetic declination, +4° in Berlin, -14° in Seattle, past
 * 20° in plenty of inhabited places — larger than the window the radar calls
 * "straight ahead", so it is not noise. `android.hardware.GeomagneticField`
 * evaluates the WMM for a position and a date, so it needs the fix this plugin
 * already has; the declination is recomputed only when the body has moved a
 * kilometre or five minutes have passed, never per sample, and is emitted on its
 * own signal so GDScript can log the number that was actually applied.
 * With no fix yet there is no declination, `declination_changed` has never
 * fired, and the heading stays magnetic and is labelled magnetic all the way to
 * the dial's caption. Nothing here ever silently mislabels which north it means.
 *
 * COMPASS RELIABILITY is reported, not assumed. onAccuracyChanged carries
 * SENSOR_STATUS_ACCURACY_{HIGH,MEDIUM,LOW,UNRELIABLE} for the rotation vector,
 * and a magnetometer that has been near a laptop or a car dashboard says LOW
 * long before it says anything wrong. It is forwarded verbatim; the radar is
 * what decides to stop rotating.
 *
 * Values are low-passed on the shortest way round the circle and only emitted
 * when they have moved, so a phone lying still on a table is silent instead of
 * pushing 50 samples a second into GDScript.
 *
 * PERMISSION: COARSE PLACE ONLY, AND NEVER ASKED HERE (build-order step B3,
 * D33). The port's one requester is the shell's Allow all
 * (scripts/integration/actions.gd), whose one OS request covers every declared
 * permission; this plugin only CHECKS the grant. start() with no grant waits:
 * the updates start from onMainRequestPermissionsResult (any request's answer)
 * or onMainResume (a dialog answered while Godot was paused). A denial is a
 * state, not a crash: the plugin stays quiet, available() keeps answering true
 * (the plugin *is* here), and nothing has a place. ixloc/2: FINE location is
 * neither declared (addons/ixloc/export_plugin.gd) nor asked; has_permission()
 * replaces has_fine_permission(); open_settings() opens this app's own page in
 * Android's settings, where a denied permission is given back.
 */
class IxLoc(godot: Godot) : GodotPlugin(godot) {
	private val failedSignals = ConcurrentHashMap.newKeySet<String>()
	private var destroyed = false

	/** A queued sensor callback can outlive Godot's signal registration. */
	private fun safeEmit(name: String, vararg args: Any) {
		if (destroyed) return
		try {
			emitSignal(name, *args)
		} catch (e: IllegalArgumentException) {
			if (failedSignals.add(name)) Log.w(TAG, "signal $name is not registered", e)
		}
	}

	private var client: FusedLocationProviderClient? = null
	private var pendingStart = false
	private var running = false
	/**
	 * WERE UPDATES RUNNING WHEN WE WENT AWAY, so resume can put them back.
	 *
	 * The pause used to stop only the compass, which meant a trip to the home
	 * screen left the fused provider registered — at HIGH accuracy and a two
	 * second interval if the dial happened to be open — holding GNSS for a phone
	 * in a pocket that nobody is looking at. That is the battery law failing in
	 * the one state the app cannot see, and it is exactly the shape of the bug the
	 * duty cycle exists to prevent, just moved one lifecycle callback along.
	 *
	 * It is a separate flag from [running] on purpose: `running` says the callback
	 * is registered NOW, this says somebody still wants it to be. A resume that
	 * re-registered on `running` alone could not tell "paused mid-session" from
	 * "never started", and would open the location provider for a session that
	 * never asked for one.
	 */
	private var resumeUpdates = false
	/** True while something on screen needs a real GNSS fix. See set_mode. */
	private var highAccuracy = false

	private var sensors: SensorManager? = null
	private var rotationSensor: Sensor? = null
	private var headingRunning = false
	/** Samples seen and samples emitted since the last summary line. */
	private var samplesSeen = 0
	private var samplesSent = 0
	private var summaryAtMs = 0L
	/** The last azimuth straight off the sensor, before smoothing. For the log. */
	private var lastRaw = Double.NaN
	/** Smoothed azimuth in [0,360), or null until the first sample lands. */
	private var heading: Double? = null
	/** Last value actually emitted, so stillness is silent. */
	private var lastSentHeading = Double.NaN
	private var lastSentAtMs = 0L
	/**
	 * "flat" or "upright" — which convention the azimuth above is measured in.
	 *
	 * Starts as neither, so the FIRST sample always announces itself. Starting
	 * it at POSE_FLAT would be the same behaviour and a worse log: a phone that
	 * spent its whole session on a desk would never print a pose line at all,
	 * and a silent log cannot be told apart from a pose classifier that is not
	 * running. It was, briefly, and this is what that cost.
	 */
	private var pose = ""
	/** The tilt that decided `pose`, kept so the handshake can re-send it whole. */
	private var lastPoseTilt = 0.0

	/** Degrees east-positive, added to the magnetic azimuth. */
	private var declination = 0.0
	private var hasDeclination = false
	/** The fix the current declination was computed at, and when. */
	private var declinationAt: Location? = null
	private var declinationAtMs = 0L
	/** Last reliability level forwarded, so a steady sensor is silent. */
	private var lastAccuracy = Int.MIN_VALUE

	companion object {
		private const val TAG = "IxLoc"

		/** Idle: the dial is shut, nobody is being walked anywhere. */
		private const val LOW_INTERVAL_MS = 10000L
		private const val LOW_FASTEST_MS = 5000L
		/** Live: the radar is open. Two seconds is fast enough to feel like now. */
		private const val HIGH_INTERVAL_MS = 2000L
		private const val HIGH_FASTEST_MS = 1000L

		/**
		 * Low-pass weight for the new sample.
		 *
		 * Was 0.15. At SENSOR_DELAY_UI (~60 ms, so ~16 samples a second) that is a
		 * time constant of 1/(0.15*16) ≈ 0.4 s, and about a second before the
		 * needle has actually arrived — which was invisible while the azimuth was
		 * wrong, and is the first thing you feel once it is right: you turn, and
		 * the dial follows a beat late. 0.25 is a ~0.25 s constant, settled in
		 * under half a second, and the jitter it lets through is smaller than the
		 * 1° emit threshold below for a phone that is merely being held still.
		 */
		private const val HEADING_ALPHA = 0.25

		/** The two hold poses. Strings, because they go to GDScript and to logcat. */
		const val POSE_FLAT = "flat"
		const val POSE_UPRIGHT = "upright"
		/**
		 * How far the screen must tilt off horizontal before the azimuth is read
		 * in the upright convention, and how far back before it returns.
		 *
		 * 30° up, 20° down. The two conventions agree at 0° and at 90° and are
		 * furthest apart in between, so the switch point is a taste question, not
		 * a maths one; 30° is roughly "raised to be looked at rather than laid on
		 * a table". The 10° dead band is the point: a phone resting at the switch
		 * point must not flip convention twice a second, because each flip moves
		 * the azimuth and the dial would shiver in the hand.
		 */
		private const val UPRIGHT_ENTER_DEG = 30.0
		private const val UPRIGHT_EXIT_DEG = 20.0
		/** Don't speak unless the needle actually moved this far. */
		private const val HEADING_MIN_DELTA_DEG = 1.0
		/** …and never more often than this, however fast it is moving. */
		private const val HEADING_MIN_GAP_MS = 100L
		/**
		 * …but SAY IT ANYWAY this often, however still the phone is.
		 *
		 * THE BUG THIS EXISTS FOR. The delta gate above is correct about chatter
		 * and catastrophic as the *only* rule, because it turns the stream into a
		 * one-shot: a phone laid on a desk emits its first sample and then never
		 * speaks again for the life of the session. Whoever was listening at that
		 * instant has the heading forever; whoever connects a second later has
		 * nothing, and no later sample will ever correct them. On device that
		 * second listener was scripts/social/geo.gd — see the handshake in
		 * `announceHeadingState` — and the dial sat on a heading of 0.0 for
		 * seventeen minutes while logcat showed the sensor working perfectly.
		 *
		 * One second is slow enough to be free (a still phone sends 1 float a
		 * second instead of 16) and fast enough that the staleness watchdog in
		 * geo.gd, which fires at four, can never trip on a working sensor.
		 */
		private const val HEADING_KEEPALIVE_MS = 1000L
		/** How often to print the "the compass is alive" summary. */
		private const val HEADING_SUMMARY_MS = 5000L

		/**
		 * How far the body must move before the declination is recomputed. The WMM
		 * varies by well under a tenth of a degree per kilometre anywhere on Earth,
		 * so this is already far finer than the compass under it. Mirrors
		 * Geo.DECLINATION_REFRESH_M.
		 */
		private const val DECLINATION_REFRESH_M = 1000.0f
		/**
		 * …and how long before it is recomputed anyway. Declination drifts by a
		 * fraction of a degree per *year*; this is not about the field moving, it is
		 * about a phone carried a long way by a source too coarse to notice.
		 */
		private const val DECLINATION_REFRESH_MS = 300000L

		/** tz_offset_s answers this when it cannot know (an Int no real offset reaches). */
		const val TZ_ABSENT = Int.MIN_VALUE
	}

	override fun getPluginName() = "IxLoc"

	/**
	 * THE HANDSHAKE. Asked once by the GDScript seam at attach, compared with
	 * its own `NEEDS`, and a mismatch degrades that seam to its mock rather
	 * than letting a stale AAR answer new questions. See [PLUGIN_VERSION].
	 */
	@UsedByGodot
	fun plugin_version(): String = PLUGIN_VERSION

	/**
	 * `javaObjectType`, not `Double::class.java`. Kotlin's `Double::class.java`
	 * is the *primitive* `double.class`, and emitSignal's vararg boxes every
	 * argument — so the declared type never matches the argument's and every
	 * fix dies with "Should be of type 'double' but is of type
	 * 'java.lang.Double'". Caught on device (SM-A226B, coarse fix, acc 2000 m).
	 */
	override fun getPluginSignals() = setOf(
		SignalInfo("location_changed",
			Double::class.javaObjectType,
			Double::class.javaObjectType,
			Double::class.javaObjectType),
		SignalInfo("heading_changed", Double::class.javaObjectType),
		SignalInfo("declination_changed", Double::class.javaObjectType),
		// javaObjectType again, for the same reason the doubles above use it:
		// emitSignal's vararg boxes every argument, so a declared `int.class`
		// never matches the java.lang.Integer that actually arrives.
		SignalInfo("heading_accuracy_changed", Int::class.javaObjectType),
		// Which convention the heading above is being measured in, and the tilt
		// that decided it. Emitted only when the pose actually changes.
		SignalInfo("pose_changed", String::class.java, Double::class.javaObjectType),
	)

	/**
	 * COARSE ONLY (D33). Place is used for one thing, to tell a place never
	 * visited, and a ~2 km fix tells it; no precise and no background location
	 * is declared or asked. The fused provider answers a coarse grant with
	 * coarse fixes whatever priority is asked.
	 */
	private fun granted(permission: String): Boolean {
		val ctx = activity ?: return false
		return ContextCompat.checkSelfPermission(ctx, permission) ==
			PackageManager.PERMISSION_GRANTED
	}

	private fun hasAnyLocationPermission(): Boolean =
		granted(Manifest.permission.ACCESS_COARSE_LOCATION)

	/** True when the plugin is present and can be asked. Never a fix claim. */
	@UsedByGodot
	fun available(): Boolean = activity != null

	/** The coarse grant, checked, never asked: the GDScript adapter's gate. */
	@UsedByGodot
	fun has_permission(): Boolean = hasAnyLocationPermission()

	/**
	 * (ixloc/3) THE UTC OFFSET OF A TIME ZONE AT A LOCAL MOMENT, in seconds east
	 * of UTC, from the phone's own time-zone rules (java.time): the offset a clock
	 * on that wall showed then, daylight saving and old rule changes included.
	 * `tz` is an IANA name ("Europe/Lisbon"); the local moment is a civil
	 * date and time. In a clock gap the offset before it answers, in an overlap
	 * the earlier one (java.time's rule). TZ_ABSENT when the name is unknown, the
	 * date is not a date, or the rules are not on this Android (below API 26):
	 * never a guess. Reads no permission, no sensor and no clock.
	 */
	@UsedByGodot
	fun tz_offset_s(tz: String, year: Int, month: Int, day: Int, hour: Int, minute: Int): Int {
		if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return TZ_ABSENT
		return try {
			java.time.ZoneId.of(tz).rules
				.getOffset(java.time.LocalDateTime.of(year, month, day, hour, minute))
				.totalSeconds
		} catch (e: java.time.DateTimeException) {
			TZ_ABSENT
		}
	}

	/**
	 * THIS APP'S OWN PAGE IN ANDROID'S SETTINGS, where a denied or blocked
	 * permission is given back (02's and 08's "denied: open Settings"). Opens a
	 * page; asks nothing. False when there is no activity to start it from.
	 */
	@UsedByGodot
	fun open_settings(): Boolean {
		val act = activity ?: return false
		return try {
			val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
				Uri.fromParts("package", act.packageName, null))
			intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
			runOnUiThread { act.startActivity(intent) }
			true
		} catch (t: Throwable) {
			Log.w(TAG, "open_settings", t)
			false
		}
	}

	@UsedByGodot
	fun start() {
		activity ?: return
		startHeading()
		// THE HANDSHAKE. Whatever the sensor has already said, say it again now,
		// because *now* is the first moment anybody is listening. See below.
		announceHeadingState("start()")
		if (!hasAnyLocationPermission()) {
			// No request here (the shell's Allow all is the one requester): the
			// updates start when a grant arrives, on a request's answer or on
			// resume.
			Log.i(TAG, "coarse location not granted; waiting for a grant")
			pendingStart = true
			return
		}
		startUpdates()
	}

	/**
	 * High accuracy while the dial is open, balanced while it is not.
	 *
	 * Cheap and idempotent: the same mode twice does nothing. A change while
	 * updates are running re-registers the callback with the new request, which
	 * is how FusedLocationProvider is meant to be re-tuned — there is no
	 * "change the priority" call.
	 */
	@UsedByGodot
	fun set_mode(high: Boolean) {
		if (highAccuracy == high) return
		highAccuracy = high
		Log.i(TAG, "mode=" + (if (high) "high (GNSS, ${HIGH_INTERVAL_MS}ms)"
			else "balanced (${LOW_INTERVAL_MS}ms)"))
		if (!running) return
		client?.removeLocationUpdates(callback)
		running = false
		startUpdates()
	}

	@UsedByGodot
	fun high_accuracy(): Boolean = highAccuracy

	private fun buildRequest(): LocationRequest {
		val priority = if (highAccuracy) Priority.PRIORITY_HIGH_ACCURACY
			else Priority.PRIORITY_BALANCED_POWER_ACCURACY
		val interval = if (highAccuracy) HIGH_INTERVAL_MS else LOW_INTERVAL_MS
		val fastest = if (highAccuracy) HIGH_FASTEST_MS else LOW_FASTEST_MS
		return LocationRequest.Builder(priority, interval)
			.setMinUpdateIntervalMillis(fastest)
			.build()
	}

	private fun startUpdates() {
		val activity = activity ?: return
		pendingStart = false
		if (running) return
		if (!hasAnyLocationPermission()) return
		running = true
		Log.i(TAG, "coarse location granted; " +
			"starting updates, mode=" + (if (highAccuracy) "high" else "balanced"))
		client = LocationServices.getFusedLocationProviderClient(activity)
		val request = buildRequest()
		runOnUiThread {
			if (!running || destroyed) return@runOnUiThread
			try {
				client?.requestLocationUpdates(request, callback, Looper.getMainLooper())
					?.addOnFailureListener { Log.w(TAG, "requestLocationUpdates failed", it) }
				// The last known fix answers immediately instead of waiting a
				// whole duty cycle for the first update — but only if it is worth
				// having. A stale 2000 m centroid published here is what makes a
				// fresh GNSS fix look like it never arrived: Geo takes the last
				// thing it was told, the dial parks everyone on the unknown ring,
				// and the good fix that lands eight seconds later is invisible
				// because nobody was still looking. So it is published only when
				// it is at least as good as the gate downstream, and a coarser
				// one is logged and dropped.
				client?.lastLocation?.addOnSuccessListener { last ->
					if (!running || destroyed) return@addOnSuccessListener
					if (last == null) return@addOnSuccessListener
					if (last.accuracy <= PLACEABLE_ACC_M) {
						publish(last)
					} else {
						Log.i(TAG, "cached fix acc=${last.accuracy}m is too coarse " +
							"to seed with; waiting for a real one")
					}
				}
			} catch (e: SecurityException) {
				Log.w(TAG, "location denied under us", e)
				running = false
			}
		}
	}

	/** Any request's answer (the shell's Allow all asks for every declared permission). */
	override fun onMainRequestPermissionsResult(
		requestCode: Int, permissions: Array<out String>?, grantResults: IntArray?
	) {
		if (!pendingStart) return
		if (hasAnyLocationPermission()) {
			startUpdates()
		} else {
			Log.w(TAG, "coarse location not granted — no place")
		}
	}

	/** Safety net: dialog answered while Godot was paused. */
	/**
	 * Safety net: dialog answered while Godot was paused — and the other half of
	 * the compass lifecycle.
	 *
	 * `onMainPause` unregisters the sensor listener, so every trip to the home
	 * screen and back, and every screen-off, ends with no samples arriving. Coming
	 * back has to re-register AND re-announce: GDScript is still connected from
	 * before, holding an azimuth that is now however old the pause was, and the
	 * first fresh sample would otherwise be swallowed by the delta gate if the
	 * phone happened to be put down facing the same way.
	 */
	override fun onMainResume() {
		if (pendingStart && hasAnyLocationPermission()) startUpdates()
		// The position half, symmetric to the heading half below: whatever was
		// registered when we went away is registered again, at whatever mode the
		// screen last asked for. Location goes back FIRST so that `running` is
		// true again by the time the announce condition is read.
		if (resumeUpdates && hasAnyLocationPermission()) {
			resumeUpdates = false
			Log.i(TAG, "resume — re-registering location updates")
			startUpdates()
		}
		val wasRunning = headingRunning
		if (!headingRunning) startHeading()
		if (!wasRunning && running) announceHeadingState("onMainResume")
	}

	/**
	 * A TRIP TO THE HOME SCREEN PUTS BOTH SENSES DOWN, not just the compass.
	 *
	 * Nothing draws a dial while the app is in the background, so a fix arriving
	 * there is a GNSS lock paid for out of the battery and thrown away — see
	 * [resumeUpdates] for the state that gets it back. Unregistering is also what
	 * makes the "location in use" indicator honest: it should be lit while the
	 * radar is open and dark while the phone is in a pocket, and the only way to
	 * mean that is to actually stop asking.
	 */
	override fun onMainPause() {
		if (running) {
			Log.i(TAG, "pause — dropping location updates until resume")
			running = false
			client?.removeLocationUpdates(callback)
			resumeUpdates = true
		}
		stopHeading()
	}

	/**
	 * THE PROCESS IS GOING. Everything this plugin holds is a registration with a
	 * system service that outlives the Activity, so a destroy that only stopped
	 * the compass would leave a location callback pointing into a dead plugin —
	 * and on Godot's restart-in-place path, a second one alongside it.
	 */
	override fun onMainDestroy() {
		destroyed = true
		stop()
		resumeUpdates = false
		client = null
		sensors = null
		rotationSensor = null
	}

	@UsedByGodot
	fun stop() {
		running = false
		client?.removeLocationUpdates(callback)
		pendingStart = false
		// An explicit stop is a decision, not an interruption: a later resume must
		// not undo it.
		resumeUpdates = false
		stopHeading()
	}

	private fun publish(location: Location) {
		Log.i(TAG, "fix acc=${location.accuracy}m " +
			"placeable=${location.accuracy <= PLACEABLE_ACC_M} " +
			"mode=" + (if (highAccuracy) "high" else "balanced"))
		safeEmit(
			"location_changed",
			location.latitude, location.longitude, location.accuracy.toDouble()
		)
		refreshDeclination(location)
	}

	/**
	 * True north needs a position, and this is the only place one arrives.
	 *
	 * NOT PER SAMPLE. GeomagneticField is a spherical-harmonic evaluation of the
	 * WMM and the dial asks for a fix every two seconds while it is open. The
	 * field is smooth — well under 0.1° per kilometre — so it is recomputed only
	 * when the body has actually gone a kilometre, or when five minutes have gone
	 * by and it might have. The first fix of a session is always due.
	 */
	private fun refreshDeclination(location: Location) {
		val now = System.currentTimeMillis()
		val last = declinationAt
		val due = last == null ||
			now - declinationAtMs >= DECLINATION_REFRESH_MS ||
			last.distanceTo(location) >= DECLINATION_REFRESH_M
		if (!due) return
		val field = try {
			GeomagneticField(
				location.latitude.toFloat(),
				location.longitude.toFloat(),
				location.altitude.toFloat(),
				now
			)
		} catch (e: Throwable) {
			// A model that will not evaluate is a state, not a crash: the heading
			// stays magnetic and every caption downstream keeps saying magnetic.
			Log.w(TAG, "GeomagneticField unavailable — heading stays magnetic", e)
			return
		}
		val next = field.declination.toDouble()
		declinationAt = Location(location)
		declinationAtMs = now
		val first = !hasDeclination
		val moved = abs(next - declination) >= 0.05
		declination = next
		hasDeclination = true
		if (!first && !moved) return
		// Locale.US for the same reason as the heading line: this is read back by
		// a machine, and the A22 is on a comma-decimal locale.
		Log.i(TAG, String.format(java.util.Locale.US,
			"declination: %+.2f deg east at %.5f,%.5f alt=%.0fm — heading is now TRUE north",
			next, location.latitude, location.longitude, location.altitude))
		safeEmit("declination_changed", next)
		// The dial is pointing somewhere else now and no sensor sample is owed —
		// a phone lying still would otherwise keep the old caption forever.
		val h = heading
		if (h != null) {
			Log.i(TAG, String.format(java.util.Locale.US,
				"heading: %.1f magnetic -> %.1f true (decl %+.2f)",
				h, (h + next + 360.0) % 360.0, next))
		}
	}

	private val callback = object : LocationCallback() {
		override fun onLocationResult(result: LocationResult) {
			if (!running || destroyed) return
			val last = result.lastLocation ?: return
			publish(last)
		}
	}

	// ── heading ──────────────────────────────────────────────────────────────

	/**
	 * The rotation vector, not the accelerometer+magnetometer pair.
	 *
	 * TYPE_ROTATION_VECTOR is already sensor-fused by the platform, so it does
	 * not swing wildly when the phone is tilted or near a laptop, and it does not
	 * need the deprecated getOrientation-on-raw-fields dance. Needs no
	 * permission. Absent on a device without a magnetometer, in which case this
	 * quietly does nothing and the dial stays north-up — the desktop behaviour,
	 * which is a state we already draw correctly.
	 */
	/**
	 * Which fused rotation sensor this device actually has, best first.
	 *
	 * TYPE_ROTATION_VECTOR is accelerometer + gyroscope + magnetometer and is what
	 * we want. TYPE_GEOMAGNETIC_ROTATION_VECTOR drops the gyroscope: noisier and
	 * slower to settle, but still referenced to MAGNETIC NORTH, which is the only
	 * property that makes an azimuth mean anything — so it is a real fallback and
	 * cheap phones that ship no gyroscope get a working compass through it.
	 *
	 * TYPE_GAME_ROTATION_VECTOR is deliberately NOT in this list. It is the
	 * rotation vector with the magnetometer *removed* — its yaw origin is wherever
	 * the phone happened to be pointing when the sensor started, and it drifts. It
	 * would make this code look like it was working and make the dial point at
	 * nothing in particular, which is the worst of the three outcomes. A device
	 * with only that sensor has no compass, and north-up is the honest drawing.
	 */
	private fun pickRotationSensor(mgr: SensorManager): Sensor? {
		val wanted = intArrayOf(
			Sensor.TYPE_ROTATION_VECTOR,
			Sensor.TYPE_GEOMAGNETIC_ROTATION_VECTOR,
		)
		for (type in wanted) {
			val s = mgr.getDefaultSensor(type)
			if (s != null) return s
		}
		return null
	}

	private fun sensorLabel(s: Sensor): String = when (s.type) {
		Sensor.TYPE_ROTATION_VECTOR -> "TYPE_ROTATION_VECTOR"
		Sensor.TYPE_GEOMAGNETIC_ROTATION_VECTOR -> "TYPE_GEOMAGNETIC_ROTATION_VECTOR"
		else -> "type ${s.type}"
	}

	private fun startHeading() {
		val ctx = activity ?: return
		if (headingRunning) return
		val mgr = ctx.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
		if (mgr == null) {
			Log.w(TAG, "heading: no SensorManager; the dial stays north-up")
			return
		}
		sensors = mgr
		val sensor = pickRotationSensor(mgr)
		if (sensor == null) {
			val game = mgr.getDefaultSensor(Sensor.TYPE_GAME_ROTATION_VECTOR)
			Log.w(TAG, "heading: NO north-referenced rotation sensor on this device" +
				(if (game != null) " (only TYPE_GAME_ROTATION_VECTOR, which has no north)"
					else "") + "; the dial stays north-up")
			return
		}
		rotationSensor = sensor
		// The result is the point of the line. registerListener returns false when
		// the platform declines, and the old code logged "registered" either way —
		// a listener that was never attached and a listener that is working looked
		// identical in logcat.
		val ok = mgr.registerListener(headingListener, sensor, SensorManager.SENSOR_DELAY_UI)
		headingRunning = ok
		Log.i(TAG, "heading: registerListener(${sensorLabel(sensor)} \"${sensor.name}\") " +
			"-> $ok" + (if (ok) " (magnetic north)" else " — REFUSED, dial stays north-up"))
	}

	private fun stopHeading() {
		if (!headingRunning) return
		headingRunning = false
		sensors?.unregisterListener(headingListener)
		Log.i(TAG, "heading: listener unregistered (samples stop until resume)")
	}

	/**
	 * SAY EVERYTHING AGAIN, because somebody has only just started listening.
	 *
	 * THE BUG THIS EXISTS FOR — defect A, and it was never the arithmetic.
	 * `onMainResume` starts the sensor at Activity resume; scripts/social/geo.gd
	 * connects to `heading_changed` about a second and a half later, when Godot has
	 * loaded the main scene and `start()` finally arrives. On device (A22
	 * R9WT200BA8F) the gap was measured at 1.49 s and held three heading emits,
	 * one pose and one accuracy level. Every one of them was emitted to zero
	 * listeners and lost. Then the phone lay still on a desk, the delta gate in
	 * `publishHeading` suppressed every later sample, and nothing ever spoke again:
	 * GDScript's magnetic azimuth stayed at its initial 0.0 for the whole session,
	 * the declination handler added -21.04 to it, and the dial froze at 339°. The
	 * value was never mangled crossing the boundary — it simply never crossed.
	 *
	 * So `start()` is a handshake, not just a switch. It is the one moment the
	 * plugin knows GDScript is connected, and everything the sensor has said so far
	 * is repeated into it: pose, accuracy, declination, heading. The gate is reset
	 * too, so the very next raw sample is forced through even if the phone has not
	 * moved a hair since.
	 *
	 * Idempotent and cheap. Calling it twice re-sends four values.
	 */
	private fun announceHeadingState(why: String) {
		val h = heading
		Log.i(TAG, "heading: announcing state to a fresh listener ($why) " +
			"pose=" + (if (pose.isEmpty()) "unknown" else pose) +
			" accuracy=" + (if (lastAccuracy == Int.MIN_VALUE) "unknown" else "$lastAccuracy") +
			" heading=" + (if (h == null) "none yet" else String.format(
				java.util.Locale.US, "%.1f magnetic", h)) +
			" declination=" + (if (hasDeclination) String.format(
				java.util.Locale.US, "%+.2f", declination) else "none"))
		if (pose.isNotEmpty()) safeEmit("pose_changed", pose, lastPoseTilt)
		if (lastAccuracy != Int.MIN_VALUE) safeEmit("heading_accuracy_changed", lastAccuracy)
		if (hasDeclination) safeEmit("declination_changed", declination)
		if (h != null) safeEmit("heading_changed", h)
		// Whatever the gate remembers is about a listener that is gone. Forget it,
		// so the next sample is news again.
		lastSentHeading = Double.NaN
		lastSentAtMs = 0L
	}

	/**
	 * Screen rotation, so a heading is the direction the *top of the dial* points
	 * and not the direction the phone's long axis happens to lie in. On a Fold
	 * this matters twice over — the inner screen is landscape-natural.
	 */
	private fun displayRotation(): Int {
		val ctx = activity ?: return Surface.ROTATION_0
		return try {
			@Suppress("DEPRECATION")
			ctx.windowManager.defaultDisplay.rotation
		} catch (_: Throwable) {
			Surface.ROTATION_0
		}
	}

	/**
	 * How far the screen is tilted off horizontal, in degrees, 0 (lying flat,
	 * either face) to 90 (standing on edge).
	 *
	 * `m[8]` is the world-up component of the device's own z axis — the screen
	 * normal — because Android's rotation matrix takes device vectors to the
	 * world, so its third row dotted with (0,0,1) is exactly that. Flat gives
	 * ±1, on-edge gives 0. The absolute value is deliberate: a phone face-down
	 * on a table is still flat, and the azimuth is still measured the flat way.
	 */
	private fun screenTiltDeg(m: FloatArray): Double {
		val up = abs(m[8]).toDouble().coerceIn(0.0, 1.0)
		return Math.toDegrees(kotlin.math.acos(up))
	}

	/**
	 * Which convention to read the azimuth in, given the tilt and the pose we
	 * were last in. Schmitt trigger, not a threshold: only a tilt past 30° enters
	 * upright and only a tilt back under 20° leaves it, so everything inside the
	 * dead band keeps whatever pose it already had.
	 */
	private fun classifyPose(tiltDeg: Double, previous: String): String = when {
		tiltDeg >= UPRIGHT_ENTER_DEG -> POSE_UPRIGHT
		tiltDeg <= UPRIGHT_EXIT_DEG -> POSE_FLAT
		else -> previous
	}

	/**
	 * WHY THIS EXISTS AT ALL — the bug this fixes.
	 *
	 * `getOrientation()[0]` is a rotation *about the device's z axis*. Lying flat
	 * that axis points at the sky, and the rotation about it is precisely what a
	 * compass means by heading. Held upright to be looked at — the only pose the
	 * radar is ever actually used in — the device z axis is horizontal, pointing
	 * at the user's face, and the azimuth is measuring a rotation about a
	 * horizontal axis. It is not "wrong by an offset": it degenerates. Held
	 * exactly vertical, `atan2(m[1], m[4])` is `atan2(0, 0)`, and the number that
	 * comes out is noise defended by zero. Distance was always right because
	 * distance never touched this.
	 *
	 * The display-rotation remap that was here already does NOT help. It only
	 * says which edge of the screen is "up" to the user in the plane of the
	 * screen — portrait versus landscape — and leaves z as z. It assumes flat.
	 *
	 * `remapCoordinateSystem(m, AXIS_X, AXIS_Z, out)` is the fix: it hands
	 * getOrientation a frame in which the device's *y* axis — the top edge of the
	 * phone, which when held upright points where the user is looking — plays the
	 * part z played before. So the azimuth becomes "the direction the top of the
	 * phone points", which upright is the gaze direction, which is what the dial
	 * has always claimed to draw.
	 *
	 * This also matters past this one fix: worn as a necklace the phone hangs
	 * near-vertical, and used as a mirror it is vertical and facing back. Both
	 * are the upright branch.
	 */
	private val headingListener = object : SensorEventListener {
		private val matrix = FloatArray(9)
		private val remapped = FloatArray(9)
		private val posed = FloatArray(9)
		private val orientation = FloatArray(3)

		/**
		 * The compass saying how much it can be believed. Forwarded verbatim —
		 * this plugin does not decide what LOW means, the radar does.
		 *
		 * Deduplicated, because the platform re-asserts an unchanged level freely,
		 * and logged every time it moves, because "the arrow went away" needs a
		 * line in logcat explaining itself.
		 */
		override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {
			if (!headingRunning || destroyed) return
			// Against the sensor we actually registered, not a hardcoded type. The
			// fallback path registers TYPE_GEOMAGNETIC_ROTATION_VECTOR, and a
			// hardcoded TYPE_ROTATION_VECTOR here would have silently dropped every
			// event from it — a fallback that compiles and does nothing.
			if (sensor == null || sensor.type != rotationSensor?.type) return
			if (accuracy == lastAccuracy) return
			lastAccuracy = accuracy
			val name = when (accuracy) {
				SensorManager.SENSOR_STATUS_ACCURACY_HIGH -> "high"
				SensorManager.SENSOR_STATUS_ACCURACY_MEDIUM -> "medium"
				SensorManager.SENSOR_STATUS_ACCURACY_LOW -> "low"
				SensorManager.SENSOR_STATUS_UNRELIABLE -> "unreliable"
				else -> "unknown($accuracy)"
			}
			Log.i(TAG, "heading accuracy: $name ($accuracy)")
			safeEmit("heading_accuracy_changed", accuracy)
		}

		override fun onSensorChanged(event: SensorEvent?) {
			if (!headingRunning || destroyed) return
			val e = event ?: return
			if (e.sensor?.type != rotationSensor?.type) return
			samplesSeen++
			SensorManager.getRotationMatrixFromVector(matrix, e.values)
			// Remap for how the user is holding it; otherwise a phone in
			// landscape reads 90° off and the dial confidently points sideways.
			val (axisX, axisY) = when (displayRotation()) {
				Surface.ROTATION_90 -> SensorManager.AXIS_Y to SensorManager.AXIS_MINUS_X
				Surface.ROTATION_180 -> SensorManager.AXIS_MINUS_X to SensorManager.AXIS_MINUS_Y
				Surface.ROTATION_270 -> SensorManager.AXIS_MINUS_Y to SensorManager.AXIS_X
				else -> SensorManager.AXIS_X to SensorManager.AXIS_Y
			}
			if (!SensorManager.remapCoordinateSystem(matrix, axisX, axisY, remapped)) return
			// Pose second, composed on top of the display remap rather than
			// instead of it — the display remap only permutes within the screen
			// plane and leaves z alone, so the tilt is the same either side of it
			// and the two corrections answer two different questions.
			// A first sample landing inside the dead band has no previous pose to
			// keep, and flat is the right guess: it is the convention the dial
			// behaved as if it were in for its entire life before this.
			val tilt = screenTiltDeg(remapped)
			val nextPose = classifyPose(tilt, if (pose.isEmpty()) POSE_FLAT else pose)
			val frame = if (nextPose == POSE_UPRIGHT) {
				if (!SensorManager.remapCoordinateSystem(
						remapped, SensorManager.AXIS_X, SensorManager.AXIS_Z, posed)) return
				posed
			} else {
				remapped
			}
			SensorManager.getOrientation(frame, orientation)
			val raw = (Math.toDegrees(orientation[0].toDouble()) + 360.0) % 360.0
			publishPose(nextPose, tilt)
			publishHeading(raw)
		}
	}

	/**
	 * Say the pose out loud when it changes — to logcat, and to GDScript.
	 *
	 * Silent on every unchanged sample, because the pose is recomputed 16 times a
	 * second and only its edges are news. Nothing here is a secret: the meaning
	 * of the azimuth just changed, and a heading whose definition moves without
	 * announcing itself is exactly the kind of thing that took a fortnight to
	 * find the first time.
	 *
	 * The smoothing is deliberately NOT reset across the flip. The two
	 * conventions differ by little near the switch point, the dead band keeps the
	 * flip from repeating, and letting the existing low-pass carry the small step
	 * is gentler than snapping the needle to a fresh reading.
	 */
	private fun publishPose(next: String, tiltDeg: Double) {
		lastPoseTilt = tiltDeg
		if (next == pose) return
		pose = next
		Log.i(TAG, String.format(java.util.Locale.US,
			"pose=%s pitch=%.1f (screen tilted off horizontal)", next, tiltDeg))
		safeEmit("pose_changed", next, tiltDeg)
	}

	/**
	 * Low-pass on the circle. Averaging degrees directly is the classic bug: a
	 * needle crossing north would take the long way round through 180° because
	 * 359 and 1 average to 180. Smoothing the unit vector instead has no seam at
	 * all, so a turn past north is as smooth as a turn past east.
	 */
	private fun publishHeading(raw: Double) {
		lastRaw = raw
		val prev = heading
		val next = if (prev == null) {
			raw
		} else {
			val pr = Math.toRadians(prev)
			val rr = Math.toRadians(raw)
			val x = cos(pr) * (1.0 - HEADING_ALPHA) + cos(rr) * HEADING_ALPHA
			val y = sin(pr) * (1.0 - HEADING_ALPHA) + sin(rr) * HEADING_ALPHA
			(Math.toDegrees(atan2(y, x)) + 360.0) % 360.0
		}
		heading = next

		val now = System.currentTimeMillis()
		summarise(now)
		// THE FIRST SAMPLE IS NEVER THROTTLED — lastSentHeading is NaN until one has
		// been sent, and `announceHeadingState` puts it back to NaN whenever the set
		// of listeners changes. Everything after that passes on movement OR on the
		// keepalive, so a phone lying perfectly still still speaks once a second and
		// the dial downstream is never older than that.
		if (!lastSentHeading.isNaN()) {
			var d = abs(next - lastSentHeading)
			if (d > 180.0) d = 360.0 - d
			val keepalive = now - lastSentAtMs >= HEADING_KEEPALIVE_MS
			if (!keepalive) {
				if (d < HEADING_MIN_DELTA_DEG) return
				if (now - lastSentAtMs < HEADING_MIN_GAP_MS) return
			}
		}
		lastSentHeading = next
		lastSentAtMs = now
		samplesSent++
		// Locale.US, not the device's. The A22 is on a comma-decimal locale and
		// logged `heading: 41,0 (magnetic)` while the Fold logged `41.0` — the
		// same code, two formats, and every log grep that reads a number back
		// out has to know which phone wrote it. A machine-read line is not prose.
		// Both numbers, always, and which one the dial is showing. A log that said
		// only "true" could never be checked against the sensor, and one that said
		// only "magnetic" would not prove the correction was applied at all.
		if (hasDeclination) {
			Log.i(TAG, String.format(java.util.Locale.US,
				"heading: %.1f true (%.1f magnetic %+.2f decl)",
				(next + declination + 360.0) % 360.0, next, declination))
		} else {
			Log.i(TAG, String.format(java.util.Locale.US,
				"heading: %.1f (magnetic — no fix yet, so no declination)", next))
		}
		// The MAGNETIC azimuth goes on the wire. GDScript owns the correction, so
		// there is exactly one place it is applied and exactly one place it can be
		// wrong — and a heading that arrived before the first fix does not have to
		// be retracted when the declination lands.
		safeEmit("heading_changed", next)
	}

	/**
	 * One line every five seconds saying the compass is alive, and at what rate.
	 *
	 * A FROZEN DIAL MUST BE VISIBLE IN LOGCAT WITHOUT A DEBUGGER. Twice now this
	 * project shipped a heading that had silently stopped, and both times the log
	 * was not wrong — it was *empty*, and an empty log reads exactly like a phone
	 * that is not being turned. So the rate goes in the log whether or not anything
	 * moved: `seen` is what the sensor delivered, `sent` is what crossed into
	 * GDScript, and `sent=0` over five seconds is now a sentence rather than a
	 * silence. The two numbers differing is normal and healthy — that is the
	 * throttle earning its keep.
	 */
	private fun summarise(now: Long) {
		if (summaryAtMs == 0L) {
			summaryAtMs = now
			return
		}
		if (now - summaryAtMs < HEADING_SUMMARY_MS) return
		val secs = (now - summaryAtMs) / 1000.0
		Log.i(TAG, String.format(java.util.Locale.US,
			"heading: %.1f samples/s seen, %.1f/s sent (%d/%d in %.1fs) " +
				"raw=%.1f smoothed=%.1f pose=%s",
			samplesSeen / secs, samplesSent / secs, samplesSeen, samplesSent, secs,
			lastRaw, heading ?: Double.NaN, if (pose.isEmpty()) "unknown" else pose))
		samplesSeen = 0
		samplesSent = 0
		summaryAtMs = now
	}
}

/**
 * Mirrors Geo.PLACEABLE_ACC_M in scripts/social/geo.gd — the accuracy below
 * which a fix can say where in a room somebody stands. Kept here only so the
 * plugin can decline to seed Geo with a useless cached centroid; GDScript
 * remains the authority on what is placeable.
 */
private const val PLACEABLE_ACC_M = 50.0f
