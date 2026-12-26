package tech.softwareologists.phr

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong

internal object LlmNative {
    private val loaded: Boolean = try {
        System.loadLibrary("phr_llm_jni")
        true
    } catch (error: UnsatisfiedLinkError) {
        false
    }

    val available: Boolean get() = loaded

    @JvmStatic external fun isSupported(): Boolean
    @JvmStatic external fun load(path: ByteArray, contextTokens: Int, threads: Int): Long
    @JvmStatic external fun generate(
        handle: Long,
        system: ByteArray,
        user: ByteArray,
        schema: ByteArray?,
        maxTokens: Int,
        temperature: Float,
        stats: LongArray,
    ): ByteArray
    @JvmStatic external fun backendInfo(handle: Long): String
    @JvmStatic external fun cancel(handle: Long)
    @JvmStatic external fun resetCancel(handle: Long)
    @JvmStatic external fun unload(handle: Long)
}

/**
 * Serves the local_llm channel. All native work runs on one executor thread, so calls are
 * serialized and never block the main thread. Logs carry the model file name, counts and
 * durations, never prompt or output text.
 */
internal class LocalLlmBridge(@Suppress("unused") private val context: Context) {
    private val executor = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    // Touched only on the executor thread.
    private var handle = 0L
    private var loadedPath: String? = null

    private val handleLock = Any()
    private var liveHandle = 0L
    private val closed = AtomicBoolean(false)
    private val backgroundWorkActive = AtomicBoolean(false)
    private val issued = AtomicLong()
    private val cancelledUpTo = AtomicLong()

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isSupported" -> run(result) { LlmNative.available && LlmNative.isSupported() }
            "loadModel" -> {
                val path = call.argument<String>("path")
                val contextTokens = call.argument<Int>("contextTokens")
                val threads = call.argument<Int>("threads")
                if (path == null || contextTokens == null || threads == null) {
                    result.error("LOAD_FAILED", "Missing loadModel arguments.", null)
                    return
                }
                runCatching(result, "LOAD_FAILED") { load(path, contextTokens, threads) }
            }
            "generateJson" -> generate(call, result, call.argument<String>("jsonSchema"))
            "getBackendInfo" -> run(result) {
                if (handle != 0L) LlmNative.backendInfo(handle) else ""
            }
            "cancelGeneration" -> {
                cancelGeneration()
                result.success(null)
            }
            "setBackgroundWorkActive" -> {
                backgroundWorkActive.set(call.argument<Boolean>("active") ?: false)
                result.success(null)
            }
            "unloadModel" -> {
                val reason = call.argument<String>("reason") ?: "requested"
                runCatching(result, "INTERNAL") { unload(reason) }
            }
            else -> result.notImplemented()
        }
    }

    fun onTrimMemory(level: Int) {
        if (closed.get() || !LocalLlmMemoryTrimPolicy.shouldUnload(level, backgroundWorkActive.get())) return
        safeExecute { unload("trim_memory_$level") }
    }

    /** Unloads the model and stops the executor; the Activity calls it from onDestroy. */
    fun close() {
        if (!closed.compareAndSet(false, true)) return
        cancelGeneration()
        safeExecute { unload("closed") }
        executor.shutdown()
    }

    private fun safeExecute(task: () -> Unit): Boolean {
        return try {
            executor.execute(task)
            true
        } catch (_: java.util.concurrent.RejectedExecutionException) {
            false
        }
    }

    /**
     * Stops the running generation and any already queued one. Runs on the calling thread because the
     * executor is busy inside native generation.
     */
    private fun cancelGeneration() {
        cancelledUpTo.set(issued.get())
        synchronized(handleLock) {
            if (liveHandle != 0L) LlmNative.cancel(liveHandle)
        }
    }

    private fun generate(call: MethodCall, result: MethodChannel.Result, schema: String?) {
        val system = call.argument<String>("systemPrompt")
        val user = call.argument<String>("userPrompt")
        val maxTokens = call.argument<Int>("maxTokens")
        val temperature = call.argument<Double>("temperature")
        if (system == null || user == null || maxTokens == null || temperature == null ||
            (call.method == "generateJson" && schema == null)
        ) {
            result.error("GENERATE_FAILED", "Missing generate arguments.", null)
            return
        }
        val ticket = issued.incrementAndGet()
        val submitted = safeExecute {
            val outcome = try {
                if (handle != 0L) LlmNative.resetCancel(handle)
                if (ticket <= cancelledUpTo.get()) {
                    Outcome.Failure("CANCELLED", "cancelled")
                } else if (handle == 0L) {
                    Outcome.Failure("NOT_LOADED", "No model is loaded.")
                } else {
                    Outcome.Success(generateLoaded(system, user, schema, maxTokens, temperature.toFloat()))
                }
            } catch (error: Throwable) {
                val message = error.message ?: "Generation failed."
                Outcome.Failure(if (message == "cancelled") "CANCELLED" else "GENERATE_FAILED", message)
            }
            post(result, outcome)
        }
        if (!submitted) {
            post(result, Outcome.Failure("CANCELLED", "cancelled"))
        }
    }

    private fun generateLoaded(
        system: String,
        user: String,
        schema: String?,
        maxTokens: Int,
        temperature: Float,
    ): String {
        val stats = LongArray(4)
        val bytes = LlmNative.generate(
            handle,
            system.toByteArray(Charsets.UTF_8),
            user.toByteArray(Charsets.UTF_8),
            schema?.toByteArray(Charsets.UTF_8),
            maxTokens,
            temperature,
            stats,
        )
        Log.i(
            TAG,
            "generate model=${File(loadedPath ?: "").name} promptTokens=${stats[0]} " +
                "cachedTokens=${stats[3]} outputTokens=${stats[1]} durationMs=${stats[2]} " +
                "grammar=${if (schema != null) "yes" else "no"}",
        )
        return String(bytes, Charsets.UTF_8)
    }

    private fun load(path: String, contextTokens: Int, threads: Int) {
        if (handle != 0L && loadedPath == path) return
        if (handle != 0L) unload("replaced")
        val started = System.nanoTime()
        handle = LlmNative.load(path.toByteArray(Charsets.UTF_8), contextTokens, threads)
        synchronized(handleLock) { liveHandle = handle }
        loadedPath = path
        val backend = LlmNative.backendInfo(handle)
        Log.i(
            TAG,
            "load model=${File(path).name} backend=$backend contextTokens=$contextTokens threads=$threads " +
                "durationMs=${(System.nanoTime() - started) / 1_000_000}",
        )
    }

    private fun unload(reason: String) {
        if (handle == 0L) return
        val name = File(loadedPath ?: "").name
        synchronized(handleLock) { liveHandle = 0L }
        LlmNative.unload(handle)
        handle = 0L
        loadedPath = null
        Log.i(TAG, "unload model=$name reason=$reason")
    }

    private fun run(result: MethodChannel.Result, block: () -> Any?) {
        val submitted = safeExecute {
            post(result, try { Outcome.Success(block()) } catch (error: Throwable) {
                Outcome.Failure("INTERNAL", error.message ?: "Local LLM call failed.")
            })
        }
        if (!submitted) {
            post(result, Outcome.Failure("CANCELLED", "Bridge closed."))
        }
    }

    private fun runCatching(result: MethodChannel.Result, code: String, block: () -> Unit) {
        val submitted = safeExecute {
            post(result, try {
                block()
                Outcome.Success(null)
            } catch (error: Throwable) {
                Outcome.Failure(code, error.message ?: "Local LLM call failed.")
            })
        }
        if (!submitted) {
            post(result, Outcome.Failure("CANCELLED", "Bridge closed."))
        }
    }

    private fun post(result: MethodChannel.Result, outcome: Outcome) {
        main.post {
            when (outcome) {
                is Outcome.Success -> result.success(outcome.value)
                is Outcome.Failure -> result.error(outcome.code, outcome.message, null)
            }
        }
    }

    private sealed interface Outcome {
        class Success(val value: Any?) : Outcome
        class Failure(val code: String, val message: String) : Outcome
    }

    private companion object {
        const val TAG = "PhrLlm"
    }
}
