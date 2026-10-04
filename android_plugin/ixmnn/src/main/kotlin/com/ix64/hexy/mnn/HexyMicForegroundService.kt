package com.ix64.hexy.mnn

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log
import androidx.core.app.NotificationCompat

internal class GenerationRegistry<T> {
    private data class Entry<T>(val generation: Long, val owner: T)
    private val lock = Any()
    private var nextGeneration = 0L
    private var active: Entry<T>? = null

    fun register(owner: T, onRegistered: (Long) -> Unit): Long = synchronized(lock) {
        Entry(++nextGeneration, owner).also {
            active = it
            onRegistered(it.generation)
        }.generation
    }

    fun ownerFor(generation: Long): T? = synchronized(lock) {
        active?.takeIf { it.generation == generation }?.owner
    }

    fun matches(owner: T, generation: Long): Boolean = synchronized(lock) {
        active?.let { it.owner === owner && it.generation == generation } == true
    }

    fun clear(generation: Long): Boolean = synchronized(lock) {
        if (active?.generation != generation) false
        else {
            active = null
            true
        }
    }

    fun consume(generation: Long): T? = synchronized(lock) {
        active?.takeIf { it.generation == generation }?.owner?.also { active = null }
    }
}

/** Owns the foreground lifetime required by physical microphone capture. */
class HexyMicForegroundService : Service() {

    interface CaptureOwner {
        /** Called only after startForeground succeeds. */
        fun onMicForegroundReady(generation: Long): Boolean
        fun onMicForegroundStartFailed(generation: Long, message: String)
        fun onMicForegroundLost(generation: Long)
    }

    companion object {
        private const val TAG = "HexyMicForegroundSvc"
        private const val CHANNEL_ID = "hexy_watcher_channel"
        private const val NOTIFICATION_ID = 64002
        const val ACTION_START = "com.ix64.hexy.ACTION_START_MIC_WATCHER"
        private const val ACTION_STOP = "com.ix64.hexy.ACTION_STOP_MIC_WATCHER"
        private const val EXTRA_GENERATION = "com.ix64.hexy.extra.MIC_GENERATION"

        private val owners = GenerationRegistry<CaptureOwner>()

        /** True means Android accepted the request; capture starts in onStartCommand. */
        fun startService(
            context: Context,
            captureOwner: CaptureOwner,
            onRegistered: (Long) -> Unit
        ): Boolean {
            val generation = owners.register(captureOwner, onRegistered)
            val intent = Intent(context, HexyMicForegroundService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_GENERATION, generation)
            }
            return try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
                true
            } catch (t: Throwable) {
                owners.clear(generation)
                Log.e(TAG, "Foreground-service request failed", t)
                try {
                    captureOwner.onMicForegroundStartFailed(generation, t.message ?: t.javaClass.simpleName)
                } catch (callbackError: Throwable) {
                    Log.e(TAG, "Foreground-service failure callback failed", callbackError)
                }
                false
            }
        }

        fun stopService(context: Context, captureOwner: CaptureOwner, generation: Long): Boolean {
            val shouldStop = owners.matches(captureOwner, generation)
            if (!shouldStop) return false
            val intent = Intent(context, HexyMicForegroundService::class.java).apply {
                action = ACTION_STOP
                putExtra(EXTRA_GENERATION, generation)
            }
            return try {
                // A generation-scoped command cannot tear down a newer run,
                // even if Android delivers it after the next START command.
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
                true
            } catch (t: Throwable) {
                Log.e(TAG, "Foreground-service stop request failed", t)
                false
            }
        }

    }

    private var serviceGeneration = 0L

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val generation = intent?.getLongExtra(EXTRA_GENERATION, 0L) ?: 0L
        if (intent?.action == ACTION_STOP) {
            val stopped = owners.clear(generation)
            if (stopped) stopSelfResult(startId)
            return START_NOT_STICKY
        }
        val captureOwner = owners.ownerFor(generation)
        if (intent?.action != ACTION_START || captureOwner == null) {
            stopSelfResult(startId)
            return START_NOT_STICKY
        }
        serviceGeneration = generation
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            failStart(generation, captureOwner, "RECORD_AUDIO permission not granted", startId)
            return START_NOT_STICKY
        }

        try {
            val notification = buildNotification()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            Log.i(TAG, "HexyMicForegroundService started in foreground")
        } catch (t: Throwable) {
            Log.e(TAG, "Failed to startForeground for mic service", t)
            failStart(generation, captureOwner, t.message ?: t.javaClass.simpleName, startId)
            return START_NOT_STICKY
        }

        val captureStarted = try {
            captureOwner.onMicForegroundReady(generation)
        } catch (t: Throwable) {
            Log.e(TAG, "Capture owner failed during foreground startup", t)
            failStart(generation, captureOwner, t.message ?: t.javaClass.simpleName, startId)
            return START_NOT_STICKY
        }
        if (!captureStarted) {
            owners.clear(generation)
            stopSelfResult(startId)
        }
        return START_NOT_STICKY
    }

    private fun failStart(generation: Long, captureOwner: CaptureOwner, message: String, startId: Int) {
        owners.clear(generation)
        try {
            captureOwner.onMicForegroundStartFailed(generation, message)
        } catch (callbackError: Throwable) {
            Log.e(TAG, "Foreground-service failure callback failed", callbackError)
        }
        stopSelfResult(startId)
    }

    override fun onDestroy() {
        val destroyedGeneration = serviceGeneration
        val lostOwner = owners.consume(destroyedGeneration)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        super.onDestroy()
        try {
            lostOwner?.onMicForegroundLost(destroyedGeneration)
        } catch (callbackError: Throwable) {
            Log.e(TAG, "Foreground-service loss callback failed", callbackError)
        }
        Log.i(TAG, "HexyMicForegroundService destroyed")
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Hexy Physical Watcher",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Persistent indicator while Hexy is actively watching physical space"
                setShowBadge(false)
            }
            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
                .createNotificationChannel(channel)
        }
    }

    private fun buildNotification(): Notification = NotificationCompat.Builder(this, CHANNEL_ID)
        .setContentTitle("Hexy Watcher Active")
        .setContentText("Actively observing physical space via microphone")
        .setSmallIcon(android.R.drawable.ic_btn_speak_now)
        .setPriority(NotificationCompat.PRIORITY_LOW)
        .setOngoing(true)
        .build()
}
