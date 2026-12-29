package tech.softwareologists.phr

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class HealthConnectCursorTest {
    private fun cursor(hasHistory: Boolean = false) = HealthConnectCursor.fromFields(
        version = 1,
        key = "Steps",
        kind = "changes",
        token = "tok-1",
        hasHistory = hasHistory,
    )

    @Test fun cursorWithoutHistoryExpiresWhenHistoryGranted() {
        assertTrue(cursor(hasHistory = false).shouldExpireForHistory(grantedHistory = true))
    }

    @Test fun cursorWithHistoryDoesNotExpireWhenHistoryGranted() {
        assertFalse(cursor(hasHistory = true).shouldExpireForHistory(grantedHistory = true))
    }

    @Test fun cursorWithoutHistoryDoesNotExpireWhenHistoryNotGranted() {
        assertFalse(cursor(hasHistory = false).shouldExpireForHistory(grantedHistory = false))
    }

    @Test fun cursorJsonMapRecordsHistoryFlag() {
        val map = cursor(hasHistory = true).toJsonMap()
        assertEquals(true, map["history"])
        assertEquals("changes", map["kind"])
        assertEquals("Steps", map["key"])
    }
}
