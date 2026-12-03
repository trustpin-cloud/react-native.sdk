package cloud.trustpin.reactnative

import cloud.trustpin.kotlin.sdk.TrustPinCACoverage
import cloud.trustpin.kotlin.sdk.TrustPinError
import cloud.trustpin.kotlin.sdk.TrustPinLogLevel
import cloud.trustpin.kotlin.sdk.TrustPinMatchedPin
import cloud.trustpin.kotlin.sdk.TrustPinValidationListener
import cloud.trustpin.kotlin.sdk.TrustPinVerificationOutcome
import java.security.cert.X509Certificate

/**
 * Forwards the native SDK's global validation verdicts into the event hub.
 *
 * The payload carries the domain, the stable error code and a timestamp only:
 * no instance id (this plugin exposes the default instance), no message, and
 * never the presented certificate, which is attacker-supplied data that must
 * not cross into JavaScript.
 */
internal class TrustPinValidationForwarder : TrustPinValidationListener {

    override fun onValidationFailure(
        instanceId: String,
        domain: String,
        error: TrustPinError,
        presentedCertificate: X509Certificate,
    ) {
        TrustPinEventHub.recordValidation(
            mapOf(
                EventKey.DOMAIN to domain,
                EventKey.CODE to mapTrustPinError(error),
                EventKey.TIMESTAMP_MS to nowMs(),
            )
        )
    }

    override fun onValidationSuccess(instanceId: String, domain: String) {
        // A null code marks a success event on the JavaScript side.
        TrustPinEventHub.recordValidation(
            mapOf(
                EventKey.DOMAIN to domain,
                EventKey.CODE to null,
                EventKey.TIMESTAMP_MS to nowMs(),
            )
        )
    }

    /**
     * Called once per verification, separately from the success and failure
     * callbacks, so it goes to its own stream: the validation stream keeps its
     * meaning (`code == null` is a success).
     */
    override fun onValidationOutcome(
        instanceId: String,
        domain: String,
        outcome: TrustPinVerificationOutcome,
    ) {
        TrustPinEventHub.recordOutcome(
            mapOf(EventKey.DOMAIN to domain) + outcome.toWire() + mapOf(EventKey.TIMESTAMP_MS to nowMs())
        )
    }
}

/**
 * The outcome as it crosses the bridge: `{isAccepted, matchedPin, caCoverage}`
 * with the Swift case names, identical on both platforms.
 */
internal fun TrustPinVerificationOutcome.toWire(): Map<String, Any?> =
    outcomeWire(isAccepted, matchedPin, caCoverage)

internal fun outcomeWire(
    isAccepted: Boolean,
    matchedPin: TrustPinMatchedPin,
    caCoverage: TrustPinCACoverage,
): Map<String, Any?> = mapOf(
    EventKey.IS_ACCEPTED to isAccepted,
    EventKey.MATCHED_PIN to matchedPin.toWireName(),
    EventKey.CA_COVERAGE to caCoverage.toWireName(),
)

/** No `else`: a case added by a newer native SDK is a compile error here. */
internal fun TrustPinMatchedPin.toWireName(): String = when (this) {
    TrustPinMatchedPin.LEAF_CERTIFICATE -> "leafCertificate"
    TrustPinMatchedPin.LEAF_KEY -> "leafKey"
    TrustPinMatchedPin.ISSUER_KEY -> "issuerKey"
    TrustPinMatchedPin.ROOT_KEY -> "rootKey"
    TrustPinMatchedPin.NO_PIN -> "noPin"
}

/** No `else`: a case added by a newer native SDK is a compile error here. */
internal fun TrustPinCACoverage.toWireName(): String = when (this) {
    TrustPinCACoverage.MATCHED -> "matched"
    TrustPinCACoverage.NOT_MATCHED -> "notMatched"
    TrustPinCACoverage.NOT_CONFIGURED -> "notConfigured"
    TrustPinCACoverage.UNSUPPORTED -> "unsupported"
    TrustPinCACoverage.EXPIRED -> "expired"
    TrustPinCACoverage.INELIGIBLE_ORIGIN -> "ineligibleOrigin"
    TrustPinCACoverage.INVALID_POLICY -> "invalidPolicy"
    TrustPinCACoverage.UNAVAILABLE -> "unavailable"
}

/**
 * The wire string for a log level, kept in sync with the JavaScript
 * `TrustPinLogLevel` union. `NONE` never reaches a sink; it only filters.
 */
internal fun TrustPinLogLevel.toWireName(): String = when (this) {
    TrustPinLogLevel.ERROR -> "error"
    TrustPinLogLevel.INFO -> "info"
    TrustPinLogLevel.DEBUG -> "debug"
    TrustPinLogLevel.NONE -> "none"
}

/**
 * Maps the JavaScript-side string to an SDK log level. Unknown or absent
 * values fall back to `ERROR`.
 */
internal fun String?.toTrustPinLogLevel(): TrustPinLogLevel = when (this?.lowercase()) {
    "none" -> TrustPinLogLevel.NONE
    "info" -> TrustPinLogLevel.INFO
    "debug" -> TrustPinLogLevel.DEBUG
    else -> TrustPinLogLevel.ERROR
}

internal fun nowMs(): Double = System.currentTimeMillis().toDouble()
