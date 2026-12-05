package cloud.trustpin.reactnative

import cloud.trustpin.kotlin.sdk.TrustPinCACoverage
import cloud.trustpin.kotlin.sdk.TrustPinMatchedPin
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * The wire strings are the Swift case names, which the TypeScript unions
 * mirror. Each native case must map to its own string.
 */
class OutcomeWireTest {

    @Test
    fun everyMatchedPinMapped() {
        val expected = mapOf(
            TrustPinMatchedPin.LEAF_CERTIFICATE to "leafCertificate",
            TrustPinMatchedPin.LEAF_KEY to "leafKey",
            TrustPinMatchedPin.ISSUER_KEY to "issuerKey",
            TrustPinMatchedPin.ROOT_KEY to "rootKey",
            TrustPinMatchedPin.NO_PIN to "noPin",
        )
        assertEquals(TrustPinMatchedPin.entries.toSet(), expected.keys, "a native case has no expected wire name")
        TrustPinMatchedPin.entries.forEach { assertEquals(expected[it], it.toWireName(), "$it") }
    }

    @Test
    fun everyCoverageMapped() {
        val expected = mapOf(
            TrustPinCACoverage.MATCHED to "matched",
            TrustPinCACoverage.NOT_MATCHED to "notMatched",
            TrustPinCACoverage.NOT_CONFIGURED to "notConfigured",
            TrustPinCACoverage.UNSUPPORTED to "unsupported",
            TrustPinCACoverage.EXPIRED to "expired",
            TrustPinCACoverage.INELIGIBLE_ORIGIN to "ineligibleOrigin",
            TrustPinCACoverage.INVALID_POLICY to "invalidPolicy",
            TrustPinCACoverage.UNAVAILABLE to "unavailable",
        )
        assertEquals(TrustPinCACoverage.entries.toSet(), expected.keys, "a native case has no expected wire name")
        TrustPinCACoverage.entries.forEach { assertEquals(expected[it], it.toWireName(), "$it") }
    }

    @Test
    fun outcomeWireCarriesTheThreeFields() {
        assertEquals(
            mapOf<String, Any?>(
                EventKey.IS_ACCEPTED to false,
                EventKey.MATCHED_PIN to "noPin",
                EventKey.CA_COVERAGE to "notMatched",
            ),
            outcomeWire(false, TrustPinMatchedPin.NO_PIN, TrustPinCACoverage.NOT_MATCHED),
        )
    }
}
