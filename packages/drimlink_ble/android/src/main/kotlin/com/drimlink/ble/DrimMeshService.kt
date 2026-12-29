package com.drimlink.ble

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import java.util.Locale

/**
 * Keeps the app process alive while it is in the background, so the Bluetooth work in
 * [DrimLinkBlePlugin] goes on receiving messages. It does no Bluetooth work itself.
 * Swiping the app away ends the Flutter engine, so the service stops with it.
 */
class DrimMeshService : Service() {

    companion object {
        private const val CHANNEL = "drimlink_background"
        private const val NOTIFICATION_ID = 7400

        fun start(context: Context) {
            try {
                // The app is on screen when Bluetooth starts, so a plain start is allowed. Unlike
                // startForegroundService() it cannot crash the app if it is stopped right away.
                context.startService(Intent(context, DrimMeshService::class.java))
            } catch (e: Exception) {
                // Android refuses this when the app is already in the background.
                Log.w("DrimLink", "Background service not started: ${e.message}")
            }
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, DrimMeshService::class.java))
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val isThai = Locale.getDefault().language == "th"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL,
                if (isThai) "รับข้อความเบื้องหลัง" else "Background messages",
                NotificationManager.IMPORTANCE_LOW
            )
            channel.setShowBadge(false)
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
        val open = packageManager.getLaunchIntentForPackage(packageName)?.let {
            PendingIntent.getActivity(this, 0, it, PendingIntent.FLAG_IMMUTABLE)
        }
        val notification = NotificationCompat.Builder(this, CHANNEL)
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle(if (isThai) "DrimLink พร้อมรับข้อความ" else "DrimLink is ready for messages")
            .setOngoing(true)
            .setContentIntent(open)
            .build()
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
        } else {
            0
        }
        try {
            ServiceCompat.startForeground(this, NOTIFICATION_ID, notification, type)
        } catch (e: Exception) {
            Log.w("DrimLink", "Background service refused: ${e.message}")
            stopSelf()
        }
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        stopSelf()
    }
}
