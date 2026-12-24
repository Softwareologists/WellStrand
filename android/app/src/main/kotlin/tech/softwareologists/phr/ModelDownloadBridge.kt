package tech.softwareologists.phr

import android.content.Context
import androidx.core.content.ContextCompat
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkInfo
import androidx.work.WorkManager
import androidx.work.workDataOf
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

import kotlinx.coroutines.withContext

/** Final download states that outlive the work record, so a launch days later can still read them. */
internal class ModelDownloadStore(context: Context) {
    companion object {
        const val COMPLETED = "completed"
        const val FAILED = "failed"
        private const val PREFS = "phr_model_download"
    }

    private val prefs by lazy { context.getSharedPreferences(PREFS, Context.MODE_PRIVATE) }

    fun putState(modelId: String, state: String, received: Long, total: Long, error: String?) {
        prefs.edit()
            .putString("$modelId.state", state)
            .putLong("$modelId.received", received)
            .putLong("$modelId.total", total)
            .putString("$modelId.error", error)
            .apply()
    }

    fun putValidator(modelId: String, validator: String) {
        prefs.edit().putString("$modelId.validator", validator).apply()
    }

    fun validator(modelId: String): String? = prefs.getString("$modelId.validator", null)

    fun clearValidator(modelId: String) {
        prefs.edit().remove("$modelId.validator").apply()
    }

    fun state(modelId: String): String? = prefs.getString("$modelId.state", null)

    fun received(modelId: String): Long = prefs.getLong("$modelId.received", 0L)

    fun total(modelId: String): Long = prefs.getLong("$modelId.total", 0L)

    fun error(modelId: String): String? = prefs.getString("$modelId.error", null)

    fun clear(modelId: String) {
        prefs.edit()
            .remove("$modelId.state")
            .remove("$modelId.received")
            .remove("$modelId.total")
            .remove("$modelId.error")
            .remove("$modelId.validator")
            .apply()
    }
}

/**
 * Serves the model_download channels. The method channel enqueues, cancels and reads unique
 * WorkManager work named `model-<id>`; the event channel streams status maps built from the
 * work records and the final states kept in [ModelDownloadStore].
 */
internal class ModelDownloadBridge(private val context: Context) : EventChannel.StreamHandler {
    private val store = ModelDownloadStore(context)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var watcher: Job? = null

    private fun workName(modelId: String) = "model-$modelId"

    private fun modelTag(modelId: String) = "model:$modelId"

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        val modelId = call.argument<String>("modelId")
        if (modelId.isNullOrBlank()) {
            result.error("BAD_ARGS", "modelId is required", null)
            return
        }
        when (call.method) {
            "enqueue" -> {
                val url = call.argument<String>("url")
                val partPath = call.argument<String>("partPath")
                if (url.isNullOrBlank() || partPath.isNullOrBlank()) {
                    result.error("BAD_ARGS", "url and partPath are required", null)
                    return
                }
                if (!url.startsWith("https://", ignoreCase = true)) {
                    result.error("BAD_ARGS", "HTTPS URL is required", null)
                    return
                }
                val unmeteredOnly = call.argument<Boolean>("unmeteredOnly") ?: true
                scope.launch {
                    val status = withContext(Dispatchers.IO) {
                        enqueue(modelId, url, partPath, unmeteredOnly)
                        statusMap(modelId, WorkInfo.State.ENQUEUED, 0, 0)
                    }
                    result.success(status)
                }
            }
            "cancel" -> {
                scope.launch {
                    val status = withContext(Dispatchers.IO) {
                        WorkManager.getInstance(context).cancelUniqueWork(workName(modelId))
                        store.clear(modelId)
                        statusMap(modelId, null, 0, 0)
                    }
                    result.success(status)
                }
            }
            "status" -> {
                val infos = WorkManager.getInstance(context).getWorkInfosForUniqueWork(workName(modelId))
                infos.addListener({
                    val info = try {
                        infos.get().firstOrNull()
                    } catch (_: Exception) {
                        null
                    }
                    scope.launch {
                        val status = withContext(Dispatchers.IO) {
                            statusMap(
                                modelId,
                                info?.state,
                                info?.progress?.getLong(ModelDownloadWorker.KEY_RECEIVED, 0L) ?: 0L,
                                info?.progress?.getLong(ModelDownloadWorker.KEY_TOTAL, 0L) ?: 0L,
                            )
                        }
                        result.success(status)
                    }
                }, ContextCompat.getMainExecutor(context))
            }
            else -> result.notImplemented()
        }
    }

    private fun enqueue(modelId: String, url: String, partPath: String, unmeteredOnly: Boolean) {
        store.clear(modelId)
        val constraints = Constraints.Builder()
            .setRequiredNetworkType(if (unmeteredOnly) NetworkType.UNMETERED else NetworkType.CONNECTED)
            .build()
        val request = OneTimeWorkRequestBuilder<ModelDownloadWorker>()
            .setConstraints(constraints)
            .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 30, TimeUnit.SECONDS)
            .addTag(ModelDownloadWorker.TAG)
            .addTag(modelTag(modelId))
            .setInputData(
                workDataOf(
                    ModelDownloadWorker.KEY_MODEL_ID to modelId,
                    ModelDownloadWorker.KEY_URL to url,
                    ModelDownloadWorker.KEY_PART_PATH to partPath,
                ),
            )
            .build()
        WorkManager.getInstance(context)
            .enqueueUniqueWork(workName(modelId), ExistingWorkPolicy.KEEP, request)
    }

    private fun statusMap(modelId: String, workState: WorkInfo.State?, received: Long, total: Long): Map<String, Any?> {
        val stored = store.state(modelId)
        val state: String
        var receivedBytes = received
        var totalBytes = total
        var error: String? = null
        if (stored != null) {
            state = stored
            receivedBytes = store.received(modelId)
            totalBytes = store.total(modelId)
            error = store.error(modelId)
        } else {
            state = when (workState) {
                WorkInfo.State.ENQUEUED, WorkInfo.State.BLOCKED -> "queued"
                WorkInfo.State.RUNNING -> "running"
                else -> "none"
            }
        }
        return mapOf(
            "modelId" to modelId,
            "state" to state,
            "receivedBytes" to receivedBytes,
            "totalBytes" to totalBytes,
            "error" to error,
        )
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        watcher?.cancel()
        watcher = scope.launch {
            WorkManager.getInstance(context).getWorkInfosByTagFlow(ModelDownloadWorker.TAG).collect { infos ->
                for (info in infos) {
                    val modelId = info.tags.firstOrNull { it.startsWith("model:") }?.removePrefix("model:")
                        ?: continue
                    val status = withContext(Dispatchers.IO) {
                        statusMap(
                            modelId,
                            info.state,
                            info.progress.getLong(ModelDownloadWorker.KEY_RECEIVED, 0L),
                            info.progress.getLong(ModelDownloadWorker.KEY_TOTAL, 0L),
                        )
                    }
                    events.success(status)
                }
            }
        }
    }

    fun close() {
        watcher = null
        scope.cancel()
    }

    override fun onCancel(arguments: Any?) {
        watcher?.cancel()
        watcher = null
    }
}
