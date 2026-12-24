package tech.softwareologists.phr

import androidx.biometric.AuthenticationResult
import androidx.biometric.BiometricPrompt

internal object BiometricAuthOutcome {
    fun fromResult(result: AuthenticationResult): String = when (result) {
        is AuthenticationResult.Success -> "authenticated"
        is AuthenticationResult.CustomFallbackSelected -> "cancelled"
        is AuthenticationResult.Error -> when (result.errorCode) {
            BiometricPrompt.ERROR_CANCELED,
            BiometricPrompt.ERROR_USER_CANCELED,
            BiometricPrompt.ERROR_NEGATIVE_BUTTON -> "cancelled"
            BiometricPrompt.ERROR_LOCKOUT,
            BiometricPrompt.ERROR_LOCKOUT_PERMANENT -> "lockedOut"
            BiometricPrompt.ERROR_NO_BIOMETRICS,
            BiometricPrompt.ERROR_HW_NOT_PRESENT,
            BiometricPrompt.ERROR_HW_UNAVAILABLE -> "notAvailable"
            else -> "failed"
        }
    }
}
