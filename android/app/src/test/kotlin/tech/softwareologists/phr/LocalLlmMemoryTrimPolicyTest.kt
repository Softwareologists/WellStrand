package tech.softwareologists.phr

import android.content.ComponentCallbacks2
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LocalLlmMemoryTrimPolicyTest {
    @Test
    @Suppress("DEPRECATION")
    fun keepsModelLoadedDuringRoutineBackgroundTrimWhenWorkIsActive() {
        assertFalse(
            LocalLlmMemoryTrimPolicy.shouldUnload(
                ComponentCallbacks2.TRIM_MEMORY_RUNNING_MODERATE,
                backgroundWorkActive = true,
            ),
        )
        assertFalse(
            LocalLlmMemoryTrimPolicy.shouldUnload(
                ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW,
                backgroundWorkActive = true,
            ),
        )
        assertFalse(
            LocalLlmMemoryTrimPolicy.shouldUnload(
                ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN,
                backgroundWorkActive = true,
            ),
        )
        assertFalse(
            LocalLlmMemoryTrimPolicy.shouldUnload(
                ComponentCallbacks2.TRIM_MEMORY_BACKGROUND,
                backgroundWorkActive = true,
            ),
        )
        assertFalse(
            LocalLlmMemoryTrimPolicy.shouldUnload(
                ComponentCallbacks2.TRIM_MEMORY_MODERATE,
                backgroundWorkActive = true,
            ),
        )
        assertTrue(
            LocalLlmMemoryTrimPolicy.shouldUnload(
                ComponentCallbacks2.TRIM_MEMORY_RUNNING_CRITICAL,
                backgroundWorkActive = true,
            ),
        )
        assertTrue(
            LocalLlmMemoryTrimPolicy.shouldUnload(
                ComponentCallbacks2.TRIM_MEMORY_COMPLETE,
                backgroundWorkActive = true,
            ),
        )
    }

    @Test
    @Suppress("DEPRECATION")
    fun unloadsAtRunningLowAndAboveWhenNoBackgroundWorkIsActive() {
        assertFalse(
            LocalLlmMemoryTrimPolicy.shouldUnload(
                ComponentCallbacks2.TRIM_MEMORY_RUNNING_MODERATE,
                backgroundWorkActive = false,
            ),
        )
        assertTrue(
            LocalLlmMemoryTrimPolicy.shouldUnload(
                ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW,
                backgroundWorkActive = false,
            ),
        )
        assertTrue(
            LocalLlmMemoryTrimPolicy.shouldUnload(
                ComponentCallbacks2.TRIM_MEMORY_RUNNING_CRITICAL,
                backgroundWorkActive = false,
            ),
        )
        assertTrue(
            LocalLlmMemoryTrimPolicy.shouldUnload(
                ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN,
                backgroundWorkActive = false,
            ),
        )
        assertTrue(
            LocalLlmMemoryTrimPolicy.shouldUnload(
                ComponentCallbacks2.TRIM_MEMORY_BACKGROUND,
                backgroundWorkActive = false,
            ),
        )
        assertTrue(
            LocalLlmMemoryTrimPolicy.shouldUnload(
                ComponentCallbacks2.TRIM_MEMORY_MODERATE,
                backgroundWorkActive = false,
            ),
        )
        assertTrue(
            LocalLlmMemoryTrimPolicy.shouldUnload(
                ComponentCallbacks2.TRIM_MEMORY_COMPLETE,
                backgroundWorkActive = false,
            ),
        )
    }
}
