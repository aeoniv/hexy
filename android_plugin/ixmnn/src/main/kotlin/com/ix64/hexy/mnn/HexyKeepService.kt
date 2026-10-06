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
import java.util.concurrent.atomic.AtomicReference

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
        private val requestedRun = AtomicInteger(0)
        private val requestLock = Any()
        @Volatile private var instance: HexyKeepService? = null
        @Volatile var onBeat: ((Int, Int) -> Unit)? = null
        fun count(): Int = beats.get()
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
                context.stopService(Intent(context, HexyKeepService::class.java))
            }
        }
    }

    private class BeatRun(val number: Int) {
        lateinit var thread: Thread
    }

    private val beatRun = AtomicReference<BeatRun?>(null)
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
        if (intent == null || intent.action != ACTION_START || requestedRun.get() == 0 ||
            intent.getIntExtra(EXTRA_RUN, 0) != requestedRun.get()) {
            if (requestedRun.get() == 0) stopSelfResult(startId)
            return START_NOT_STICKY
        }
        serviceRun = intent.getIntExtra(EXTRA_RUN, 0)
        val missing = missingGrants(this)
        if (missing.isNotEmpty()) {
            Log.w(TAG, "service not started; missing grants: ${missing.joinToString()}")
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
        if (instance === this) instance = null
        super.onDestroy()
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        synchronized(requestLock) {
            if (requestedRun.compareAndSet(serviceRun, 0)) {
                stopBeats(serviceRun)
                stopSelf()
            }
        }
        super.onTaskRemoved(rootIntent)
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
