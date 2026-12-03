import XCTest
import TrustPinKit

/// Swift counterpart of `TrustPinErrorMappingTest.kt`.
final class TrustPinErrorMappingTests: XCTestCase {

    func testPlatformTrustFailedMapsToOwnCode() {
        XCTAssertEqual(mapTrustPinError(.platformTrustFailed), "PLATFORM_TRUST_FAILED")
    }

    func testEveryCaseMapped() {
        let expected: [(TrustPinErrors, String)] = [
            (.invalidProjectConfig, "INVALID_PROJECT_CONFIG"),
            (.alreadyInitialized, "ALREADY_INITIALIZED"),
            (.errorFetchingPinningInfo, "ERROR_FETCHING_PINNING_INFO"),
            (.invalidServerCert, "INVALID_SERVER_CERT"),
            (.pinsMismatch, "PINS_MISMATCH"),
            (.allPinsExpired, "ALL_PINS_EXPIRED"),
            (.configurationValidationFailed, "CONFIGURATION_VALIDATION_FAILED"),
            (.domainNotRegistered, "DOMAIN_NOT_REGISTERED"),
            (.timeout, "FETCH_CERTIFICATE_TIMEOUT"),
            (.configIntegrityFailed, "CONFIG_INTEGRITY_FAILED"),
            (.platformTrustFailed, "PLATFORM_TRUST_FAILED"),
        ]
        for (error, code) in expected {
            XCTAssertEqual(mapTrustPinError(error), code, "\(error)")
        }
    }
}
