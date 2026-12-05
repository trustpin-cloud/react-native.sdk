package cloud.trustpin.reactnative

import cloud.trustpin.kotlin.sdk.TrustPinError
import kotlin.test.Test
import kotlin.test.assertEquals

class TrustPinErrorMappingTest {

    @Test
    fun platformTrustFailedMapsToOwnCode() {
        assertEquals("PLATFORM_TRUST_FAILED", mapTrustPinError(TrustPinError.PlatformTrustFailed))
    }

    @Test
    fun everyCaseMapped() {
        val expected = mapOf<TrustPinError, String>(
            TrustPinError.InvalidProjectConfig to "INVALID_PROJECT_CONFIG",
            TrustPinError.SetupInProgress to "SETUP_IN_PROGRESS",
            TrustPinError.AlreadyInitialized to "ALREADY_INITIALIZED",
            TrustPinError.LockTimeout to "LOCK_TIMEOUT",
            TrustPinError.NotInitialized to "INVALID_PROJECT_CONFIG",
            TrustPinError.ErrorFetchingPinningInfo to "ERROR_FETCHING_PINNING_INFO",
            TrustPinError.InvalidServerCert to "INVALID_SERVER_CERT",
            TrustPinError.PlatformTrustFailed to "PLATFORM_TRUST_FAILED",
            TrustPinError.PinsMismatch to "PINS_MISMATCH",
            TrustPinError.AllPinsExpired to "ALL_PINS_EXPIRED",
            TrustPinError.ConfigurationValidationFailed to "CONFIGURATION_VALIDATION_FAILED",
            TrustPinError.DomainNotRegistered to "DOMAIN_NOT_REGISTERED",
            TrustPinError.Timeout to "FETCH_CERTIFICATE_TIMEOUT",
            TrustPinError.SSLContextSetupFailed to "SSL_CONTEXT_SETUP_FAILED",
            TrustPinError.UnsupportedDevice to "UNSUPPORTED_DEVICE",
            TrustPinError.ConfigIntegrityError to "CONFIG_INTEGRITY_FAILED",
        )
        expected.forEach { (error, code) -> assertEquals(code, mapTrustPinError(error), "$error") }
    }
}
