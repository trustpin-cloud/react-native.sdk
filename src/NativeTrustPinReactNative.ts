import type { TurboModule } from 'react-native';
import { TurboModuleRegistry } from 'react-native';
import type { EventEmitter } from 'react-native/Libraries/Types/CodegenTypes';

/**
 * Codegen surface for the observe-only TrustPin module. JS can observe
 * readiness and report streams, but the native runtime owns the actual
 * enforcement and certificate-handling path.
 */

export type ValidationEventPayload = {
  /** The domain the certificate was evaluated against. */
  domain: string;
  /**
   * Stable error code for a definitive failure verdict (PINS_MISMATCH,
   * ALL_PINS_EXPIRED, DOMAIN_NOT_REGISTERED, PLATFORM_TRUST_FAILED). Absent
   * on success events.
   */
  code?: string;
  /** Epoch milliseconds, stamped natively when the event was produced. */
  timestampMs: number;
};

/**
 * The verification outcome as it crosses the bridge. The strings are the
 * native case names: `matchedPin` is one of leafCertificate, leafKey,
 * issuerKey, rootKey, noPin; `caCoverage` one of matched, notMatched,
 * notConfigured, unsupported, expired, ineligibleOrigin, invalidPolicy,
 * unavailable.
 */
export type VerificationOutcomePayload = {
  isAccepted: boolean;
  matchedPin: string;
  caCoverage: string;
};

/** One verification outcome event, flat on the wire. */
export type OutcomeEventPayload = {
  domain: string;
  isAccepted: boolean;
  matchedPin: string;
  caCoverage: string;
  /** Epoch milliseconds, stamped natively when the event was produced. */
  timestampMs: number;
};

export type LogEventPayload = {
  /** 'error' | 'info' | 'debug' — never 'none' (that value only filters). */
  level: string;
  message: string;
  /** Epoch milliseconds, stamped natively when the event was produced. */
  timestampMs: number;
};

export interface Spec extends TurboModule {
  awaitConfiguration(timeoutMs?: number): Promise<void>;
  isConfigurationLoaded(): Promise<boolean>;
  validateConnection(
    host: string,
    port: number,
    timeoutMs?: number,
  ): Promise<VerificationOutcomePayload>;
  setLogLevel(level: string): Promise<void>;
  /**
   * Flushes a buffered stream of early native events to the emitter once a
   * listener has been attached.
   */
  flushEarlyValidationEvents(): void;
  flushEarlyLogEvents(): void;
  flushEarlyOutcomeEvents(): void;
  readonly onValidationEvent: EventEmitter<ValidationEventPayload>;
  readonly onLogEvent: EventEmitter<LogEventPayload>;
  readonly onVerificationOutcome: EventEmitter<OutcomeEventPayload>;
}

export default TurboModuleRegistry.get<Spec>('TrustPinReactNative');
