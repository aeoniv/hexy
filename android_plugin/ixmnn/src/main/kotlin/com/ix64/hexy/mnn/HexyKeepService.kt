package com.ix64.hexy.mnn

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.display.DisplayManager
import android.os.Build
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import android.view.Display
import android.view.Surface
import android.util.Log
import androidx.core.app.NotificationCompat
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicReference
import org.json.JSONArray
import org.json.JSONObject

/**
 * Foreground lifetime and the one-second beat. (B13 slice 2) While it runs it
 * also reads motion and compass itself, since the engine's own readings stop
 * when the activity pauses: accelerometer, gyroscope, magnetic field and
 * gravity at SENSOR_DELAY_NORMAL, registered at start and unregistered at stop.
 * Each sample is kept in the engine's own units, axes and signs (see
 * [engineAxes]) with its instant on the boot clock; [sensorsJson] hands them
 * to GDScript. A sensor the phone lacks is never registered, so never present.
 */
class HexyKeepService : Service(), SensorEventListener {
    companion object {
        private const val TAG = "HexyKeep"
        private const val CHANNEL = "hexy_keep"
        private const val NOTICE = 64013
        private const val ACTION_START = "com.ix64.hexy.START_KEEP"
        private const val EXTRA_RUN = "com.ix64.hexy.KEEP_RUN"
        private val beats = AtomicInteger(0)
        private val nextRun = AtomicInteger(0)
        private val requestedRun = AtomicInteger(0)
        private val requestLock = Any()
        @Volatile private var instance: HexyKeepService? = null
        @Volatile var onBeat: ((Int, Int) -> Unit)? = null
        fun count(): Int = beats.get()
        /**
         * (cu1) THE CATCH-UP ROWS: one row per beat, {run, count, mono_ms
         * (SystemClock.elapsedRealtime at the beat), sensors (sensorsJson then)},
         * kept natively while the engine's loop is stopped. Bounded: at
         * ROWS_CAP (8 h of beats) the oldest row is dropped. Cleared on read
         * ([drainRows]) only, never by a stop: the rows of a run that just ended
         * are what the screen replays on its return.
         */
        const val ROWS_CAP = 28_800
        /** At most this many rows per drain call; the reader calls again until []. */
        const val DRAIN_MAX = 3_600
        private val rows = ArrayDeque<JSONObject>()
        fun appendRow(run: Int, count: Int) {
            val row = JSONObject().put("run", run).put("count", count)
                .put("mono_ms", SystemClock.elapsedRealtime())
                .put("sensors", JSONObject(sensorsJson()))
            synchronized(rows) {
                while (rows.size >= ROWS_CAP) rows.removeFirst()
                rows.addLast(row)
            }
        }
        /**
         * The oldest rows held (at most DRAIN_MAX), as a JSON array, removed.
         * Each row also carries `age_ms` = elapsedRealtime now - mono_ms, so the
         * reader turns it into its own clock's instant against ITS now (the two
         * clocks differ by deep sleep, which elapsedRealtime counts and the
         * engine's monotonic clock may not).
         */
        fun drainRows(): String {
            val now = SystemClock.elapsedRealtime()
            val out = JSONArray()
            synchronized(rows) {
                var n = 0
                while (n < DRAIN_MAX && rows.isNotEmpty()) {
                    val row = rows.removeFirst()
                    out.put(JSONObject(row.toString()).put("age_ms", (now - row.getLong("mono_ms")).coerceAtLeast(0L)))
                    n++
                }
            }
            return out.toString()
        }
        fun rowCount(): Int = synchronized(rows) { rows.size }
        /** The four sensors, by the names GDScript reads them under. */
        private val SENSORS = linkedMapOf(
            Sensor.TYPE_ACCELEROMETER to "accelerometer",
            Sensor.TYPE_GYROSCOPE to "gyroscope",
            Sensor.TYPE_MAGNETIC_FIELD to "magnetometer",
            Sensor.TYPE_GRAVITY to "gravity")
        /** (rk1) The light sensor's latest value, lux, and its boot-clock ns; null before any. */
        @Volatile private var luxSample: DoubleArray? = null
        /** name -> [x, y, z, boot-clock ns], already in the engine's frame. */
        private val samples = java.util.concurrent.ConcurrentHashMap<String, DoubleArray>()
        /**
         * The latest sample of each sensor the service reads now, with its age:
         * {"accelerometer": {"x", "y", "z", "age_ms"}, ...}. A sensor not read
         * (the phone lacks it, the service is stopped, no sample yet) is left out.
         * (rk1) Plus "lux": {"value", "age_ms"} from the light sensor, the same
         * rule (left out with no light sensor or no event yet).
         */
        fun sensorsJson(): String {
            val now = SystemClock.elapsedRealtimeNanos()
            val out = JSONObject()
            for (name in SENSORS.values) {
                val v = samples[name] ?: continue
                out.put(name, JSONObject().put("x", v[0]).put("y", v[1]).put("z", v[2])
                    .put("age_ms", ((now - v[3].toLong()) / 1_000_000L).coerceAtLeast(0L)))
            }
            luxSample?.let {
                out.put("lux", JSONObject().put("value", it[0])
                    .put("age_ms", ((now - it[1].toLong()) / 1_000_000L).coerceAtLeast(0L)))
            }
            return out.toString()
        }
        /**
         * THE ENGINE'S CONVERSION (Godot 4 Android, org/godotengine/godot/Godot.kt
         * onSensorChanged and getRotatedValues): the device axes are first turned
         * by the display's rotation (0: x, y; 90: -y, x; 180: -x, -y; 270: y, -x;
         * z kept), then accelerometer, gravity and magnetic field are negated on
         * all three axes and the gyroscope is passed as it is. Units unchanged:
         * m/s^2, rad/s, microtesla.
         */
        fun engineAxes(type: Int, values: FloatArray, rotation: Int): DoubleArray {
            val x = values[0].toDouble(); val y = values[1].toDouble(); val z = values[2].toDouble()
            val r = when (rotation) {
                Surface.ROTATION_90 -> doubleArrayOf(-y, x, z)
                Surface.ROTATION_180 -> doubleArrayOf(-x, -y, z)
                Surface.ROTATION_270 -> doubleArrayOf(y, -x, z)
                else -> doubleArrayOf(x, y, z)
            }
            return if (type == Sensor.TYPE_GYROSCOPE) r else doubleArrayOf(-r[0], -r[1], -r[2])
        }
        fun running(): Boolean = instance?.beatRun?.get()?.number == requestedRun.get() && requestedRun.get() != 0
        fun currentRun(): Int = requestedRun.get()
        fun missingGrants(context: Context): List<String> {
            val required = mutableListOf(Manifest.permission.CHANGE_WIFI_STATE)
            if (Build.VERSION.SDK_INT >= 28) required += Manifest.permission.FOREGROUND_SERVICE
            if (Build.VERSION.SDK_INT >= 34) required += Manifest.permission.FOREGROUND_SERVICE_CONNECTED_DEVICE
            return required.filter { context.checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
        }
        fun start(context: Context): Int {
            synchronized(requestLock) {
                val current = requestedRun.get()
                if (current != 0) return current
                val run = nextRun.incrementAndGet()
                requestedRun.set(run)
                val intent = Intent(context, HexyKeepService::class.java).apply {
                    action = ACTION_START
                    putExtra(EXTRA_RUN, run)
                }
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent)
                    else context.startService(intent)
                } catch (e: Exception) {
                    requestedRun.compareAndSet(run, 0)
                    throw e
                }
                return run
            }
        }
        fun stop(context: Context, run: Int) {
            synchronized(requestLock) {
                if (run == 0 || !requestedRun.compareAndSet(run, 0)) return
                instance?.stopBeats(run)
                instance?.stopSensors()
                context.stopService(Intent(context, HexyKeepService::class.java))
            }
        }
    }

    private class BeatRun(val number: Int) {
        lateinit var thread: Thread
    }

    private val beatRun = AtomicReference<BeatRun?>(null)
    private var serviceRun = 0
    @Volatile private var sensorManager: SensorManager? = null
    @Volatile private var keepDisplay: Display? = null

    /** Register the four sensors the phone has, at the slow rate. Idempotent. */
    private fun startSensors() {
        if (sensorManager != null) return
        val manager = getSystemService(Context.SENSOR_SERVICE) as? SensorManager ?: return
        keepDisplay = (getSystemService(Context.DISPLAY_SERVICE) as? DisplayManager)?.getDisplay(Display.DEFAULT_DISPLAY)
        sensorManager = manager
        for (type in SENSORS.keys) {
            val sensor = manager.getDefaultSensor(type) ?: continue
            manager.registerListener(this, sensor, SensorManager.SENSOR_DELAY_NORMAL)
        }
        // (rk1) The light sensor too (on change; absent on a phone without one).
        manager.getDefaultSensor(Sensor.TYPE_LIGHT)?.let {
            manager.registerListener(this, it, SensorManager.SENSOR_DELAY_NORMAL)
        }
    }

    /** Unregister and forget every sample: a stopped service holds no reading. */
    fun stopSensors() {
        sensorManager?.unregisterListener(this)
        sensorManager = null
        samples.clear()
        luxSample = null
    }

    override fun onSensorChanged(event: SensorEvent) {
        if (event.sensor.type == Sensor.TYPE_LIGHT) {
            if (event.values.isNotEmpty()) luxSample = doubleArrayOf(event.values[0].toDouble(), SystemClock.elapsedRealtimeNanos().toDouble())
            return
        }
        val name = SENSORS[event.sensor.type] ?: return
        if (event.values.size < 3) return
        val v = engineAxes(event.sensor.type, event.values, keepDisplay?.rotation ?: Surface.ROTATION_0)
        samples[name] = doubleArrayOf(v[0], v[1], v[2], SystemClock.elapsedRealtimeNanos().toDouble())
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    override fun onCreate() {
        super.onCreate()
        instance = this
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(NotificationChannel(CHANNEL,
                getString(R.string.keep_channel), NotificationManager.IMPORTANCE_LOW))
        }
    }

    // (b181, A22 crash: ForegroundServiceDidNotStartInTimeException) every start by
    // startForegroundService() is promoted at once, before any check; a start that is then
    // refused leaves the foreground again (stopForeground) and stops.
    private fun promoteNow(): Boolean = try {
        val notice = NotificationCompat.Builder(this, CHANNEL)
            .setSmallIcon(android.R.drawable.stat_notify_sync)
            .setContentTitle(getString(R.string.keep_title))
            .setContentText(getString(R.string.keep_text))
            .setOngoing(true).build()
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(NOTICE, notice, ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
        } else startForeground(NOTICE, notice)
        true
    } catch (e: Exception) {
        Log.e(TAG, "early foreground promote failed", e)
        false
    }

    private fun leaveForeground() {
        try {
            if (Build.VERSION.SDK_INT >= 24) stopForeground(STOP_FOREGROUND_REMOVE)
            else @Suppress("DEPRECATION") stopForeground(true)
        } catch (_: Exception) {}
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val promoted = promoteNow()
        val r = startChecked(intent, flags, startId)
        if (r == START_NOT_STICKY && beatRun.get()?.number != serviceRun && promoted) leaveForeground()
        return r
    }

    private fun startChecked(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null || intent.action != ACTION_START || requestedRun.get() == 0 ||
            intent.getIntExtra(EXTRA_RUN, 0) != requestedRun.get()) {
            if (requestedRun.get() == 0) stopSelfResult(startId)
            return START_NOT_STICKY
        }
        serviceRun = intent.getIntExtra(EXTRA_RUN, 0)
        val missing = missingGrants(this)
        if (missing.isNotEmpty()) {
            Log.w(TAG, "service not started; missing grants: ${missing.joinToString()}")
            Log.i(TAG, "refusal count=0 wall_ms=${System.currentTimeMillis()} missing_grants=${missing.joinToString()}")
            synchronized(requestLock) {
                if (requestedRun.compareAndSet(serviceRun, 0)) stopSelfResult(startId)
            }
            return START_NOT_STICKY
        }
        val previous = beatRun.get()
        if (previous?.number == serviceRun) return START_NOT_STICKY
        if (previous != null) stopBeats(previous.number)
        try {
            val notice = NotificationCompat.Builder(this, CHANNEL)
                .setSmallIcon(android.R.drawable.stat_notify_sync)
                .setContentTitle(getString(R.string.keep_title))
                .setContentText(getString(R.string.keep_text))
                .setOngoing(true).build()
            if (Build.VERSION.SDK_INT >= 29) {
                startForeground(NOTICE, notice, ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
            } else startForeground(NOTICE, notice)
        } catch (e: Exception) {
            Log.e(TAG, "foreground start failed", e)
            // The refusal in the probe's line shape (a SecurityException on API 34+ without the type's prerequisite).
            Log.i(TAG, "refusal count=0 wall_ms=${System.currentTimeMillis()} foreground_failed=${e.javaClass.simpleName}")
            synchronized(requestLock) {
                if (requestedRun.compareAndSet(serviceRun, 0)) stopSelfResult(startId)
            }
            return START_NOT_STICKY
        }
        val run = BeatRun(serviceRun)
        run.thread = Thread({
            while (requestedRun.get() == run.number && !Thread.currentThread().isInterrupted) {
                try { Thread.sleep(1000) } catch (_: InterruptedException) { break }
                if (requestedRun.get() != run.number) break
                val count = beats.incrementAndGet()
                if (requestedRun.get() == run.number) {
                    Log.i(TAG, "svc count=$count wall_ms=${System.currentTimeMillis()}")
                }
                try {
                    if (requestedRun.get() == run.number) appendRow(run.number, count)
                    if (requestedRun.get() == run.number) onBeat?.invoke(run.number, count)
                } catch (e: Exception) {
                    Log.e(TAG, "beat callback failed", e)
                }
            }
        }, "hexy-keep")
        if (requestedRun.get() != run.number) {
            synchronized(requestLock) {
                if (requestedRun.get() == 0) stopSelfResult(startId)
            }
            return START_NOT_STICKY
        }
        beatRun.set(run)
        run.thread.start()
        startSensors()
        return START_NOT_STICKY
    }

    private fun stopBeats(number: Int) {
        val run = beatRun.get() ?: return
        if (run.number != number || !beatRun.compareAndSet(run, null)) return
        val thread = run.thread.also { it.interrupt() }
        val join = {
            try { thread.join(1500) } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
            }
        }
        // onDestroy and resume run on Android's main thread. Never join there.
        if (Looper.myLooper() == Looper.getMainLooper()) Thread({ join() }, "hexy-keep-join").start()
        else join()
    }

    override fun onDestroy() {
        requestedRun.compareAndSet(serviceRun, 0)
        stopBeats(serviceRun)
        stopSensors()
        if (instance === this) instance = null
        super.onDestroy()
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        synchronized(requestLock) {
            if (requestedRun.compareAndSet(serviceRun, 0)) {
                stopBeats(serviceRun)
                stopSensors()
                stopSelf()
            }
        }
        super.onTaskRemoved(rootIntent)
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
