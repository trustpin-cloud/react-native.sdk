import XCTest
import TrustPinKit

/// Swift counterpart of `OutcomeWireTest.kt`: the wire strings are the Swift
/// case names, which the TypeScript unions mirror.
final class TrustPinOutcomeWireTests: XCTestCase {

    private let matchedPins: [(TrustPinMatchedPin, String)] = [
        (.leafCertificate, "leafCertificate"),
        (.leafKey, "leafKey"),
        (.issuerKey, "issuerKey"),
        (.rootKey, "rootKey"),
        (.noPin, "noPin"),
    ]

    private let coverages: [(TrustPinCACoverage, String)] = [
        (.matched, "matched"),
        (.notMatched, "notMatched"),
        (.notConfigured, "notConfigured"),
        (.unsupported, "unsupported"),
        (.expired, "expired"),
        (.ineligibleOrigin, "ineligibleOrigin"),
        (.invalidPolicy, "invalidPolicy"),
        (.unavailable, "unavailable"),
    ]

    func testEveryMatchedPinMapped() {
        for (pin, name) in matchedPins {
            XCTAssertEqual(wireName(for: pin), name)
        }
        XCTAssertEqual(Set(matchedPins.map { wireName(for: $0.0) }).count, matchedPins.count)
    }

    func testEveryCoverageMapped() {
        for (coverage, name) in coverages {
            XCTAssertEqual(wireName(for: coverage), name)
        }
        XCTAssertEqual(Set(coverages.map { wireName(for: $0.0) }).count, coverages.count)
    }

    func testOutcomeWireCarriesTheThreeFields() {
        let outcome = TrustPinVerificationOutcome(isAccepted: false, matchedPin: .noPin, caCoverage: .notMatched)
        let wire = outcome.wire
        XCTAssertEqual(wire.count, 3)
        XCTAssertEqual(wire[TrustPinEventKey.isAccepted] as? Bool, false)
        XCTAssertEqual(wire[TrustPinEventKey.matchedPin] as? String, "noPin")
        XCTAssertEqual(wire[TrustPinEventKey.caCoverage] as? String, "notMatched")
    }
}
