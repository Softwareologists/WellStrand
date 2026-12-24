package tech.softwareologists.phr

import android.Manifest
import android.app.ForegroundServiceStartNotAllowedException
import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Keeps the process alive with a partial wake lock and an ongoing notification while
 * on-device AI refines an imported lab report. Notification copy must stay privacy-safe
 * (no lab names, test names, or values).
 */
class ImportProcessingService : Service() {
    companion object {
        const val ACTION_START = "tech.softwareologists.phr.action.IMPORT_START"
        const val ACTION_UPDATE = "tech.softwareologists.phr.action.IMPORT_UPDATE"
        const val ACTION_STOP = "tech.softwareologists.phr.action.IMPORT_STOP"

        private const val EXTRA_TITLE = "title"
        private const val EXTRA_BODY = "body"
        private const val EXTRA_CURRENT = "current"
        private const val EXTRA_TOTAL = "total"
        private const val LOG_TAG = "PhrImportService"
        private const val WAKE_LOCK_TAG = "WellStrand:ImportAiProcessing"
        private const val WAKE_LOCK_TIMEOUT_MS = 15L * 60L * 1000L

        private val running = AtomicBoolean(false)
        @Volatile private var activeInstance: ImportProcessingService? = null

        fun start(context: Context, title: String, body: String, current: Int, total: Int) {
            running.set(true)
            val intent = Intent(context, ImportProcessingService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_TITLE, title)
                putExtra(EXTRA_BODY, body)
                putExtra(EXTRA_CURRENT, current)
                putExtra(EXTRA_TOTAL, total)
            }
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
            } catch (error: Exception) {
                running.set(false)
                Log.w(LOG_TAG, "Unable to start foreground service: ${error.javaClass.simpleName}")
            }
        }

        fun update(context: Context, title: String, body: String, current: Int, total: Int) {
            if (!running.get()) return
            activeInstance?.renewWakeLock()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                ContextCompat.checkSelfPermission(
                    context,
                    Manifest.permission.POST_NOTIFICATIONS,
                ) != PackageManager.PERMISSION_GRANTED
            ) {
                return
            }
            val manager =
                context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                    ?: return
            NotificationChannels.ensureAll(context)
            manager.notify(
                NotificationChannels.IMPORT_PROCESSING_NOTIFICATION_ID,
                buildNotification(context, title, body, current, total),
            )
        }

        fun stop(context: Context) {
            running.set(false)
            try {
                context.stopService(Intent(context, ImportProcessingService::class.java))
            } catch (error: Exception) {
                Log.w(LOG_TAG, "Unable to stop foreground service: ${error.javaClass.simpleName}")
            }
            val manager =
                context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            manager?.cancel(NotificationChannels.IMPORT_PROCESSING_NOTIFICATION_ID)
        }

        private fun buildNotification(
            context: Context,
            title: String,
            body: String,
            current: Int,
            total: Int,
        ): Notification {
            val launchIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pendingIntent = PendingIntent.getActivity(
                context,
                NotificationChannels.IMPORT_PROCESSING_NOTIFICATION_ID,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            val safeTotal = total.coerceAtLeast(0)
            val safeCurrent = if (safeTotal > 0) current.coerceIn(0, safeTotal) else 0
            return NotificationCompat.Builder(context, NotificationChannels.REPORT_PROCESSING)
                .setSmallIcon(android.R.drawable.stat_notify_sync)
                .setContentTitle(title)
                .setContentText(body)
                .setCategory(NotificationCompat.CATEGORY_PROGRESS)
                .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setContentIntent(pendingIntent)
                .setProgress(safeTotal, safeCurrent, safeTotal == 0)
                .build()
        }
    }

    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        activeInstance = this
        NotificationChannels.ensureAll(this)
        promoteToForeground(
            buildNotification(
                this,
                "Processing lab report",
                "Refining results on device...",
                0,
                0,
            ),
        )
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        NotificationChannels.ensureAll(this)
        when (intent?.action) {
            ACTION_STOP -> {
                running.set(false)
                releaseWakeLock()
                stopForegroundCompat()
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_START, ACTION_UPDATE -> {
                if (!running.get() && intent.action == ACTION_UPDATE) {
                    stopSelf()
                    return START_NOT_STICKY
                }
                val title = intent.getStringExtra(EXTRA_TITLE) ?: "Processing lab report"
                val body = intent.getStringExtra(EXTRA_BODY) ?: "Refining results on device..."
                val current = intent.getIntExtra(EXTRA_CURRENT, 0)
                val total = intent.getIntExtra(EXTRA_TOTAL, 0)
                acquireWakeLock()
                val notification = buildNotification(this, title, body, current, total)
                if (!promoteToForeground(notification)) {
                    running.set(false)
                    releaseWakeLock()
                    stopSelf()
                    return START_NOT_STICKY
                }
            }
        }
        return START_NOT_STICKY
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        running.set(false)
        releaseWakeLock()
        stopForegroundCompat()
        stopSelf()
    }

    override fun onDestroy() {
        if (activeInstance === this) activeInstance = null
        running.set(false)
        releaseWakeLock()
        stopForegroundCompat()
        super.onDestroy()
    }

    private fun promoteToForeground(notification: Notification): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NotificationChannels.IMPORT_PROCESSING_NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
                )
            } else {
                startForeground(
                    NotificationChannels.IMPORT_PROCESSING_NOTIFICATION_ID,
                    notification,
                )
            }
            true
        } catch (error: SecurityException) {
            Log.w(LOG_TAG, "Foreground service denied: ${error.javaClass.simpleName}")
            false
        } catch (error: Exception) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                error is ForegroundServiceStartNotAllowedException
            ) {
                Log.w(LOG_TAG, "Foreground service start not allowed")
            } else {
                Log.w(LOG_TAG, "startForeground failed: ${error.javaClass.simpleName}")
            }
            false
        }
    }

    private fun stopForegroundCompat() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
    }

    @Synchronized
    private fun acquireWakeLock() {
        val current = wakeLock
        if (current != null && current.isHeld) return
        val manager = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
        val lock = manager.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, WAKE_LOCK_TAG).apply {
            setReferenceCounted(false)
            acquire(WAKE_LOCK_TIMEOUT_MS)
        }
        wakeLock = lock
    }

    @Synchronized
    private fun renewWakeLock() {
        val current = wakeLock
        if (current != null) {
            current.acquire(WAKE_LOCK_TIMEOUT_MS)
            return
        }
        val manager = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
        wakeLock = manager.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, WAKE_LOCK_TAG).apply {
            setReferenceCounted(false)
            acquire(WAKE_LOCK_TIMEOUT_MS)
        }
    }

    @Synchronized
    private fun releaseWakeLock() {
        val lock = wakeLock ?: return
        if (lock.isHeld) {
            try {
                lock.release()
            } catch (_: RuntimeException) {
            }
        }
        wakeLock = null
    }
}
