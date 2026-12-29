package dev.leonardobani.unifycloud

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Color
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat

/**
 * Lightweight native Android foreground service used solely to keep the app
 * process alive during active cloud transfers and sync jobs without spawning
 * a second Flutter Engine or Dart isolate.
 */
class TransferForegroundService : Service() {
    companion object {
        const val CHANNEL_ID = "unifycloud_transfers"
        const val NOTIFICATION_ID = 9876
        const val ACTION_START_OR_UPDATE = "dev.leonardobani.unifycloud.action.START_OR_UPDATE_TRANSFER"
        const val ACTION_STOP = "dev.leonardobani.unifycloud.action.STOP_TRANSFER"
        const val EXTRA_TITLE = "title"
        const val EXTRA_CONTENT = "content"

        @Volatile
        var isRunning: Boolean = false
            private set
    }

    private var foregroundStarted = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null || intent.action == ACTION_STOP) {
            stopAndClear()
            return START_NOT_STICKY
        }

        ensureNotificationChannel()
        val title = intent.getStringExtra(EXTRA_TITLE)?.takeIf { it.isNotBlank() } ?: "UnifyCloud"
        val content = intent.getStringExtra(EXTRA_CONTENT)?.takeIf { it.isNotBlank() }
            ?: "Transferring files..."

        val notification = buildNotification(title, content)
        if (!foregroundStarted) {
            val fgsType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            } else {
                0
            }
            ServiceCompat.startForeground(this, NOTIFICATION_ID, notification, fgsType)
            foregroundStarted = true
            isRunning = true
        } else {
            val nm = getSystemService(NotificationManager::class.java)
            nm?.notify(NOTIFICATION_ID, notification)
        }
        return START_NOT_STICKY
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NotificationManager::class.java) ?: return
            if (manager.getNotificationChannel(CHANNEL_ID) == null) {
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    "UnifyCloud Transfers",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    description = "Shows progress for background cloud file transfers"
                    setShowBadge(false)
                }
                manager.createNotificationChannel(channel)
            }
        }
    }

    private fun buildNotification(title: String, content: String): Notification {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val pendingIntent = PendingIntent.getActivity(this, 0, launchIntent, piFlags)

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_unifycloud)
            .setColor(Color.parseColor("#00A8C6"))
            .setContentTitle(title)
            .setContentText(content)
            .setContentIntent(pendingIntent)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .build()
    }

    private fun stopAndClear() {
        foregroundStarted = false
        isRunning = false
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        foregroundStarted = false
        isRunning = false
        super.onDestroy()
    }
}
