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
import android.util.Log
import androidx.core.app.NotificationCompat
import java.util.concurrent.atomic.AtomicInteger

/** Foreground lifetime and one-second native proof. It does not move a sensor or mesh loop. */
class HexyKeepService : Service() {
    companion object {
        private const val TAG = "HexyKeep"
        private const val CHANNEL = "hexy_keep"
        private const val NOTICE = 64013
        private val beats = AtomicInteger(0)
        @Volatile private var active = false
        @Volatile var onBeat: ((Int) -> Unit)? = null
        fun count(): Int = beats.get()
        fun running(): Boolean = active
        fun missingGrants(context: Context): List<String> {
            val required = mutableListOf(Manifest.permission.CHANGE_WIFI_STATE)
            if (Build.VERSION.SDK_INT >= 28) required += Manifest.permission.FOREGROUND_SERVICE
            if (Build.VERSION.SDK_INT >= 34) required += Manifest.permission.FOREGROUND_SERVICE_CONNECTED_DEVICE
            if (Build.VERSION.SDK_INT >= 31) {
                required += listOf(Manifest.permission.BLUETOOTH_ADVERTISE,
                    Manifest.permission.BLUETOOTH_CONNECT, Manifest.permission.BLUETOOTH_SCAN)
            } else if (Build.VERSION.SDK_INT >= 29) {
                required += Manifest.permission.ACCESS_FINE_LOCATION
            }
            if (Build.VERSION.SDK_INT >= 33) required += Manifest.permission.NEARBY_WIFI_DEVICES
            return required.filter { context.checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
        }
        fun start(context: Context) {
            val intent = Intent(context, HexyKeepService::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent)
            else context.startService(intent)
        }
        fun stop(context: Context) {
            context.stopService(Intent(context, HexyKeepService::class.java))
        }
    }

    @Volatile private var beatThread: Thread? = null

    override fun onCreate() {
        super.onCreate()
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(NotificationChannel(CHANNEL,
                getString(R.string.keep_channel), NotificationManager.IMPORTANCE_LOW))
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val missing = missingGrants(this)
        if (missing.isNotEmpty()) {
            Log.w(TAG, "service not started; missing grants: ${missing.joinToString()}")
            stopSelf()
            return START_NOT_STICKY
        }
        if (active) return START_STICKY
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
        active = true
        beatThread = Thread({
            while (active && !Thread.currentThread().isInterrupted) {
                try { Thread.sleep(1000) } catch (_: InterruptedException) { break }
                if (!active) break
                val count = beats.incrementAndGet()
                Log.i(TAG, "svc count=$count wall_ms=${System.currentTimeMillis()}")
                try { onBeat?.invoke(count) } catch (e: Exception) {
                    Log.e(TAG, "beat callback failed", e)
                }
            }
        }, "hexy-keep").also { it.start() }
        return START_STICKY
    }

    override fun onDestroy() {
        active = false
        beatThread?.interrupt()
        beatThread = null
        super.onDestroy()
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
