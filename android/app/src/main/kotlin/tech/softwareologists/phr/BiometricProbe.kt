package tech.softwareologists.phr

/** The androidx.biometric strong-authenticator probe policy by Android SDK level. */
enum class BiometricProbe {
    NONE,
    BIOMETRIC_STRONG;

    companion object {
        fun forSdk(sdkInt: Int): BiometricProbe =
            if (sdkInt >= 23) BIOMETRIC_STRONG else NONE
    }
}
