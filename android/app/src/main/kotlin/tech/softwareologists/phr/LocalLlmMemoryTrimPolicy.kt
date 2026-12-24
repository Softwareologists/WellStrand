package tech.softwareologists.phr

import android.content.ComponentCallbacks2

internal object LocalLlmMemoryTrimPolicy {
    @Suppress("DEPRECATION")
    fun shouldUnload(level: Int, backgroundWorkActive: Boolean): Boolean {
        if (backgroundWorkActive) {
            return level == ComponentCallbacks2.TRIM_MEMORY_RUNNING_CRITICAL ||
                level >= ComponentCallbacks2.TRIM_MEMORY_BACKGROUND
        }
        return level >= ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW
    }
}
