package tech.softwareologists.phr

import androidx.biometric.AuthenticationRequest
import androidx.biometric.AuthenticationResult
import androidx.biometric.BiometricPrompt
import org.junit.Assert.assertEquals
import org.junit.Test

class BiometricAuthOutcomeTest {
    @Test fun mapsSuccessAndCustomFallback() {
        assertEquals(
            "authenticated",
            BiometricAuthOutcome.fromResult(
                AuthenticationResult.Success(
                    null,
                    BiometricPrompt.AUTHENTICATION_RESULT_TYPE_BIOMETRIC,
                ),
            ),
        )
        assertEquals(
            "cancelled",
            BiometricAuthOutcome.fromResult(
                AuthenticationResult.CustomFallbackSelected(
                    AuthenticationRequest.Biometric.Fallback.CustomOption("Use PIN"),
                ),
            ),
        )
    }

    @Test fun mapsErrorsToChannelOutcomes() {
        val cases = listOf(
            BiometricPrompt.ERROR_CANCELED to "cancelled",
            BiometricPrompt.ERROR_USER_CANCELED to "cancelled",
            BiometricPrompt.ERROR_NEGATIVE_BUTTON to "cancelled",
            BiometricPrompt.ERROR_LOCKOUT to "lockedOut",
            BiometricPrompt.ERROR_LOCKOUT_PERMANENT to "lockedOut",
            BiometricPrompt.ERROR_NO_BIOMETRICS to "notAvailable",
            BiometricPrompt.ERROR_HW_NOT_PRESENT to "notAvailable",
            BiometricPrompt.ERROR_HW_UNAVAILABLE to "notAvailable",
            BiometricPrompt.ERROR_TIMEOUT to "failed",
        )
        for ((errorCode, expected) in cases) {
            assertEquals(
                "errorCode=$errorCode",
                expected,
                BiometricAuthOutcome.fromResult(
                    AuthenticationResult.Error(errorCode, "error"),
                ),
            )
        }
    }
}
