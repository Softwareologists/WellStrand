package tech.softwareologists.phr

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.work.CoroutineWorker
import androidx.work.ForegroundInfo
import androidx.work.WorkerParameters
import androidx.work.workDataOf
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext

/**
 * Downloads one model file to the part path, resuming with a Range request. It never hashes or
 * activates the file; Dart does that. Logs carry the model id and byte counts, never the URL.
 */
class ModelDownloadWorker(context: Context, params: WorkerParameters) :
    CoroutineWorker(context, params) {

    companion object {
        const val KEY_MODEL_ID = "modelId"
        const val KEY_URL = "url"
        const val KEY_PART_PATH = "partPath"
        const val KEY_RECEIVED = "received"
        const val KEY_TOTAL = "total"
        const val TAG = "model-download"
        private const val LOG_TAG = "PhrLlm"
        private const val MAX_ATTEMPTS = 5
        private const val PROGRESS_INTERVAL_MS = 500L
    }

    private class HttpFailure(val code: Int) : IOException("HTTP $code")

    override suspend fun doWork(): Result {
        val modelId = inputData.getString(KEY_MODEL_ID) ?: return Result.failure()
        val url = inputData.getString(KEY_URL) ?: return Result.failure()
        val partPath = inputData.getString(KEY_PART_PATH) ?: return Result.failure()
        val store = ModelDownloadStore(applicationContext)
        if (!url.startsWith("https://", ignoreCase = true)) {
            return fail(store, modelId, "HTTPS required")
        }
        try {
            setForeground(foregroundInfo(modelId, 0, 0))
        } catch (error: Exception) {
            Log.w(LOG_TAG, "download foreground not started: ${error.javaClass.simpleName}")
        }
        return try {
            val (received, total) = withContext(Dispatchers.IO) {
                download(store, modelId, url, File(partPath))
            }
            store.clearValidator(modelId)
            store.putState(modelId, ModelDownloadStore.COMPLETED, received, total, null)
            Log.i(LOG_TAG, "download completed model=$modelId bytes=$received")
            Result.success()
        } catch (error: HttpFailure) {
            val retryable = error.code >= 500 || error.code == 408 || error.code == 429
            if (retryable && runAttemptCount < MAX_ATTEMPTS) return Result.retry()
            fail(store, modelId, "HTTP ${error.code}")
        } catch (error: IOException) {
            if (runAttemptCount < MAX_ATTEMPTS) return Result.retry()
            fail(store, modelId, error.javaClass.simpleName)
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            fail(store, modelId, error.javaClass.simpleName)
        }
    }

    private fun fail(store: ModelDownloadStore, modelId: String, message: String): Result {
        store.putState(modelId, ModelDownloadStore.FAILED, 0, 0, message)
        Log.w(LOG_TAG, "download failed model=$modelId reason=$message")
        return Result.failure()
    }

    private suspend fun download(
        store: ModelDownloadStore,
        modelId: String,
        url: String,
        part: File,
    ): Pair<Long, Long> {
        part.parentFile?.mkdirs()
        var restarted = false
        while (true) {
            val offset = if (part.exists()) part.length() else 0L
            val parsedUrl = URL(url)
            if (!parsedUrl.protocol.equals("https", ignoreCase = true)) {
                throw IOException("HTTPS required")
            }
            val connection = parsedUrl.openConnection() as HttpURLConnection
            try {
                connection.connectTimeout = 30_000
                connection.readTimeout = 30_000
                if (offset > 0) {
                    connection.setRequestProperty("Range", "bytes=$offset-")
                    store.validator(modelId)?.let { validator ->
                        connection.setRequestProperty("If-Range", validator)
                    }
                }
                val code = connection.responseCode
                if (code == 416 && offset > 0 && !restarted) {
                    part.delete()
                    store.clearValidator(modelId)
                    restarted = true
                    continue
                }
                if (code != 200 && code != 206) throw HttpFailure(code)
                val validator = connection.getHeaderField("ETag")
                    ?.takeIf { it.isNotBlank() && !it.startsWith("W/") }
                    ?: connection.getHeaderField("Last-Modified")?.takeIf { it.isNotBlank() }
                if (validator != null) {
                    store.putValidator(modelId, validator)
                }
                val resumed = code == 206 && offset > 0
                val start = if (resumed) offset else 0L
                val total = totalBytes(connection, start)
                Log.i(LOG_TAG, "download start model=$modelId resumeOffset=$start total=$total")
                var received = start
                var lastReport = 0L
                FileOutputStream(part, resumed).use { out ->
                    connection.inputStream.use { input ->
                        val buffer = ByteArray(64 * 1024)
                        while (true) {
                            currentCoroutineContext().ensureActive()
                            val n = input.read(buffer)
                            if (n < 0) break
                            out.write(buffer, 0, n)
                            received += n
                            val now = System.currentTimeMillis()
                            if (now - lastReport >= PROGRESS_INTERVAL_MS) {
                                lastReport = now
                                setProgress(workDataOf(KEY_RECEIVED to received, KEY_TOTAL to total))
                                try {
                                    setForeground(foregroundInfo(modelId, received, total))
                                } catch (_: Exception) {
                                }
                            }
                        }
                    }
                }
                if (total > 0 && received != total) throw IOException("Truncated download")
                return received to (if (total > 0) total else received)
            } finally {
                connection.disconnect()
            }
        }
    }

    private fun totalBytes(connection: HttpURLConnection, start: Long): Long {
        val range = connection.getHeaderField("Content-Range")
        if (range != null) {
            val slash = range.lastIndexOf('/')
            if (slash >= 0) range.substring(slash + 1).toLongOrNull()?.let { return it }
        }
        val length = connection.contentLengthLong
        return if (length >= 0) start + length else 0L
    }

    private fun foregroundInfo(modelId: String, received: Long, total: Long): ForegroundInfo {
        NotificationChannels.ensureAll(applicationContext)
        val id = 30000 + (modelId.hashCode() and 0x7FFF)
        val launchIntent = Intent(applicationContext, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingIntent = PendingIntent.getActivity(
            applicationContext,
            id,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val percent = if (total > 0) (received * 100 / total).toInt() else 0
        val notification = NotificationCompat.Builder(applicationContext, NotificationChannels.MODEL_DOWNLOAD)
            .setSmallIcon(R.drawable.ic_stat_wellstrand)
            .setContentTitle("Downloading on-device AI model")
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(pendingIntent)
            .setProgress(100, percent, total <= 0)
            .build()
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ForegroundInfo(id, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            ForegroundInfo(id, notification)
        }
    }
}
