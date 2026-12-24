package tech.softwareologists.phr

import org.junit.Assert.assertEquals
import org.junit.Test

class BiometricProbeTest {
    @Test fun mapsSdkLevelsToAndroidXBiometricStrongCheck() {
        assertEquals(BiometricProbe.NONE, BiometricProbe.forSdk(22))
        assertEquals(BiometricProbe.BIOMETRIC_STRONG, BiometricProbe.forSdk(23))
        assertEquals(BiometricProbe.BIOMETRIC_STRONG, BiometricProbe.forSdk(28))
        assertEquals(BiometricProbe.BIOMETRIC_STRONG, BiometricProbe.forSdk(30))
        assertEquals(BiometricProbe.BIOMETRIC_STRONG, BiometricProbe.forSdk(35))
    }
}
