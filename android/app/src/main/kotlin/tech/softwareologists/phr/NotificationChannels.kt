package tech.softwareologists.phr

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.os.Build

/**
 * Registers all WellStrand notification categories once so users can manage them
 * independently in Android system settings.
 */
internal object NotificationChannels {
    const val MODEL_DOWNLOAD = "model_download"
    const val REPORT_PROCESSING = "report_processing"
    const val REPORT_READY = "report_ready"

    const val IMPORT_PROCESSING_NOTIFICATION_ID = 20401
    const val IMPORT_READY_NOTIFICATION_ID = 20402

    fun ensureAll(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager =
            context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                ?: return
        manager.createNotificationChannels(
            listOf(
                NotificationChannel(
                    MODEL_DOWNLOAD,
                    "Model downloads",
                    NotificationManager.IMPORTANCE_LOW,
                ).apply {
                    description = "Progress while downloading on-device AI models."
                    setShowBadge(false)
                },
                NotificationChannel(
                    REPORT_PROCESSING,
                    "Lab report processing",
                    NotificationManager.IMPORTANCE_LOW,
                ).apply {
                    description =
                        "Live progress while WellStrand refines a lab report in the background."
                    setShowBadge(false)
                },
                NotificationChannel(
                    REPORT_READY,
                    "Lab report ready",
                    NotificationManager.IMPORTANCE_DEFAULT,
                ).apply {
                    description = "Alerts when a background lab report import is ready to review."
                    setShowBadge(true)
                },
            ),
        )
    }
}
