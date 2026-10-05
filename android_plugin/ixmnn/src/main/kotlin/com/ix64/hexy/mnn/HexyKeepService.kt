package com.ix64.hexy.mnn

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.content.pm.PackageManager
import android.os.Build
import android.os.IBinder
import android.os.Looper
import android.util.Log
import androidx.core.app.NotificationCompat
import java.util.concurrent.atomic.AtomicInteger

/** Foreground lifetime and one-second native proof. It does not move a sensor or mesh loop. */
class HexyKeepService : Service() {
    companion object {
        private const val TAG = "HexyKeep"
        private const val CHANNEL = "hexy_keep"
        private const val NOTICE = 64013
        private const val ACTION_START = "com.ix64.hexy.START_KEEP"
        private const val EXTRA_RUN = "com.ix64.hexy.KEEP_RUN"
        private val beats = AtomicInteger(0)
        private val nextRun = AtomicInteger(0)
        @Volatile private var requestedRun = 0
        @Volatile private var active = false
        @Volatile private var instance: HexyKeepService? = null
        @Volatile var onBeat: ((Int) -> Unit)? = null
        fun count(): Int = beats.get()
        fun running(): Boolean = active
        fun missingGrants(context: Context): List<String> {
            val required = mutableListOf(Manifest.permission.CHANGE_WIFI_STATE)
            if (Build.VERSION.SDK_INT >= 28) required += Manifest.permission.FOREGROUND_SERVICE
            if (Build.VERSION.SDK_INT >= 34) required += Manifest.permission.FOREGROUND_SERVICE_CONNECTED_DEVICE
            return required.filter { context.checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
        }
        fun start(context: Context) {
            val run = nextRun.incrementAndGet()
            requestedRun = run
            val intent = Intent(context, HexyKeepService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_RUN, run)
            }
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent)
                else context.startService(intent)
            } catch (e: Exception) {
                if (requestedRun == run) requestedRun = 0
                throw e
            }
        }
        fun stop(context: Context) {
            requestedRun = 0
            // Close the emission gate before returning to the activity.
            instance?.stopBeats()
            context.stopService(Intent(context, HexyKeepService::class.java))
        }
    }

    private class BeatRun {
        @Volatile var open = true
        lateinit var thread: Thread
    }

    private val beatLock = Any()
    private var beatRun: BeatRun? = null
    private var serviceRun = 0

    override fun onCreate() {
        super.onCreate()
        instance = this
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(NotificationChannel(CHANNEL,
                getString(R.string.keep_channel), NotificationManager.IMPORTANCE_LOW))
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null || intent.action != ACTION_START || requestedRun == 0 ||
            intent.getIntExtra(EXTRA_RUN, 0) != requestedRun) {
            stopSelfResult(startId)
            return START_NOT_STICKY
        }
        serviceRun = requestedRun
        val missing = missingGrants(this)
        if (missing.isNotEmpty()) {
            Log.w(TAG, "service not started; missing grants: ${missing.joinToString()}")
            stopSelf()
            return START_NOT_STICKY
        }
        if (active) return START_NOT_STICKY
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
            stopSelf()
            return START_NOT_STICKY
        }
        val run = BeatRun()
        run.thread = Thread({
            while (run.open && !Thread.currentThread().isInterrupted) {
                try { Thread.sleep(1000) } catch (_: InterruptedException) { break }
                synchronized(beatLock) {
                    if (!run.open) return@Thread
                    val count = beats.incrementAndGet()
                    Log.i(TAG, "svc count=$count wall_ms=${System.currentTimeMillis()}")
                    try { onBeat?.invoke(count) } catch (e: Exception) {
                        Log.e(TAG, "beat callback failed", e)
                    }
                }
            }
        }, "hexy-keep")
        synchronized(beatLock) {
            // A stop may have arrived while startForeground was in progress.
            if (requestedRun != serviceRun) {
                stopSelfResult(startId)
                return START_NOT_STICKY
            }
            active = true
            beatRun = run
            run.thread.start()
        }
        return START_NOT_STICKY
    }

    private fun stopBeats() {
        val thread = synchronized(beatLock) {
            val run = beatRun ?: return
            run.open = false
            active = false
            beatRun = null
            run.thread.also { it.interrupt() }
        }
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
        stopBeats()
        if (requestedRun == serviceRun) requestedRun = 0
        if (instance === this) instance = null
        super.onDestroy()
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        requestedRun = 0
        stopBeats()
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
