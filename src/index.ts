/**
 * TrustPin certificate pinning for React Native, enforced inside the TLS handshake by the native SDKs.
 *
 * @module @trustpin/react-native
 */

import NativeTrustPinReactNative from './NativeTrustPinReactNative';
import type {
  Spec,
  ValidationEventPayload,
  LogEventPayload,
  OutcomeEventPayload,
  VerificationOutcomePayload,
} from './NativeTrustPinReactNative';
import { TrustPinError, TrustPinErrorCodes, NOT_INITIALIZED_MESSAGE } from './errors';
import type { TrustPinErrorCode } from './errors';

/** Log verbosity accepted by {@link TrustPin.setLogLevel}. */
export type TrustPinLogLevel = 'none' | 'error' | 'info' | 'debug';

/**
 * A definitive pin-validation verdict: domain + code + timestamp only — the
 * presented certificate never crosses into JS.
 */
export interface TrustPinValidationEvent {
  domain: string;
  /** Stable error code of the failure verdict, or `null` for a success event. */
  code: string | null;
  timestampMs: number;
}

/** The kind of pin that accepted a server, or `noPin`. */
export type TrustPinMatchedPin = 'leafCertificate' | 'leafKey' | 'issuerKey' | 'rootKey' | 'noPin';

/** Whether the domain's certificate authority policy matched, and if not, why it could not. */
export type TrustPinCACoverage =
  | 'matched'
  | 'notMatched'
  | 'notConfigured'
  | 'unsupported'
  | 'expired'
  | 'ineligibleOrigin'
  | 'invalidPolicy'
  | 'unavailable';

/**
 * How a verification was decided. It describes a decision already taken:
 * reading it never changes whether a connection is accepted.
 */
export interface TrustPinVerificationOutcome {
  isAccepted: boolean;
  matchedPin: TrustPinMatchedPin;
  caCoverage: TrustPinCACoverage;
}

/** One verification outcome, delivered for every verdict, accepted or refused. */
export interface TrustPinOutcomeEvent {
  domain: string;
  outcome: TrustPinVerificationOutcome;
  timestampMs: number;
}

/** One native TrustPin log message. */
export interface TrustPinLogEvent {
  level: Exclude<TrustPinLogLevel, 'none'>;
  message: string;
  timestampMs: number;
}

export interface TrustPinEventSubscription {
  remove(): void;
}

const LOG_LEVELS: readonly TrustPinLogLevel[] = ['none', 'error', 'info', 'debug'];

const MATCHED_PINS: readonly TrustPinMatchedPin[] = [
  'leafCertificate',
  'leafKey',
  'issuerKey',
  'rootKey',
  'noPin',
];

const CA_COVERAGES: readonly TrustPinCACoverage[] = [
  'matched',
  'notMatched',
  'notConfigured',
  'unsupported',
  'expired',
  'ineligibleOrigin',
  'invalidPolicy',
  'unavailable',
];

/**
 * Decodes a native outcome. A value this version does not know (a newer
 * native SDK) reads as `noPin` / `unavailable`, never as a match.
 */
function decodeOutcome(payload: VerificationOutcomePayload): TrustPinVerificationOutcome {
  return {
    isAccepted: payload.isAccepted === true,
    matchedPin: (MATCHED_PINS as readonly string[]).includes(payload.matchedPin)
      ? (payload.matchedPin as TrustPinMatchedPin)
      : 'noPin',
    caCoverage: (CA_COVERAGES as readonly string[]).includes(payload.caCoverage)
      ? (payload.caCoverage as TrustPinCACoverage)
      : 'unavailable',
  };
}

const HOST_ONLY_MESSAGE = 'pass the host only, in ASCII form (for example "api.example.com")';

/** A bare IPv6 literal: hex digits, colons and an optional dotted IPv4 tail. */
const IPV6_LITERAL = /^[0-9A-Fa-f:]*:[0-9A-Fa-f:]*(?:\d{1,3}(?:\.\d{1,3}){3})?$/;

/**
 * Returns why `host` is not a bare host name or IP address, or `null` when it
 * is. The value is never rewritten: the native SDK refuses what it cannot use.
 */
function hostProblem(host: string): string | null {
  if (host.length === 0) return 'host must be a non-empty string';
  if (/\s/.test(host)) return 'host contains whitespace';
  if (host.includes('://')) return 'host is a URL';
  if (host.includes('/')) return 'host contains a path';
  if (host.includes('@')) return 'host contains user information';
  if (host.includes(':') && !((host.match(/:/g) ?? []).length >= 2 && IPV6_LITERAL.test(host))) {
    return 'host contains a port';
  }
  return null;
}

/**
 * Tracks whether each event stream has already replayed its buffered startup
 * notifications to a JS listener.
 */
const earlyEventsFlushed = { validation: false, log: false, outcome: false };

function native(): Spec {
  if (NativeTrustPinReactNative == null) {
    throw new TrustPinError(TrustPinErrorCodes.INVALID_PROJECT_CONFIG, NOT_INITIALIZED_MESSAGE);
  }
  return NativeTrustPinReactNative;
}

function rejectWith<T>(code: TrustPinErrorCode, message: string): Promise<T> {
  return Promise.reject(new TrustPinError(code, message));
}

/**
 * Timeout convention: `undefined` or a non-positive/non-finite value defers to
 * the native SDK's default.
 */
function normalizeTimeout(timeoutMs: number | undefined): number | undefined {
  return typeof timeoutMs === 'number' && Number.isFinite(timeoutMs) && timeoutMs > 0
    ? timeoutMs
    : undefined;
}

function subscribe(
  stream: 'validation' | 'log' | 'outcome',
  attach: (native: Spec) => { remove(): void },
): TrustPinEventSubscription {
  const module = native();
  const subscription = attach(module);
  // Replay this stream's buffered events only after its listener is attached,
  // so startup notifications reach the first subscriber instead of being lost.
  if (!earlyEventsFlushed[stream]) {
    earlyEventsFlushed[stream] = true;
    if (stream === 'validation') {
      module.flushEarlyValidationEvents();
    } else if (stream === 'log') {
      module.flushEarlyLogEvents();
    } else {
      module.flushEarlyOutcomeEvents();
    }
  }
  return subscription;
}

export const TrustPin = {
  /**
   * Fail-closed readiness gate: resolves once the signed pinning configuration
   * has been fetched, verified, and activated. `timeoutMs` undefined → native
   * default (the native SDK clamps to its supported range, currently 10–120s).
   * Rejects with `FETCH_CERTIFICATE_TIMEOUT` when the bound is exceeded.
   */
  awaitConfiguration(timeoutMs?: number): Promise<void> {
    let module: Spec;
    try {
      module = native();
    } catch (e) {
      return Promise.reject(e);
    }
    return module.awaitConfiguration(normalizeTimeout(timeoutMs));
  },

  /** Whether a validated configuration is currently loaded. */
  isConfigurationLoaded(): Promise<boolean> {
    let module: Spec;
    try {
      module = native();
    } catch (e) {
      return Promise.reject(e);
    }
    return module.isConfigurationLoaded();
  },

  /**
   * Opens a TLS connection to `host:port` and validates it natively: system
   * trust, the host name, then the pins (certificate material stays native).
   * This validates that connection only, not any other connection the app
   * opens.
   *
   * `host` is a bare host name in ASCII form (an internationalized name in
   * its `xn--` form) or an IP address. A URL, a port, a path, user
   * information or whitespace is rejected with `INVALID_ARGUMENTS`; nothing
   * is rewritten.
   *
   * `timeoutMs` bounds the whole call. Undefined or non-positive uses the
   * native default (30 s); the native SDK clamps other values to 10–120 s.
   * Exceeding it rejects with `FETCH_CERTIFICATE_TIMEOUT`.
   *
   * Resolves with the verification outcome; rejects with a stable code
   * otherwise. Callers that ignore the value need no change.
   */
  validateConnection(
    host: string,
    port: number = 443,
    timeoutMs?: number,
  ): Promise<TrustPinVerificationOutcome> {
    const problem = typeof host === 'string' ? hostProblem(host) : 'host must be a string';
    if (problem !== null) {
      return rejectWith(
        TrustPinErrorCodes.INVALID_ARGUMENTS,
        `validateConnection: ${problem}; ${HOST_ONLY_MESSAGE}.`,
      );
    }
    if (!Number.isInteger(port) || port < 1 || port > 65535) {
      return rejectWith(
        TrustPinErrorCodes.INVALID_ARGUMENTS,
        `validateConnection: port must be an integer in [1, 65535], got ${port}.`,
      );
    }
    let module: Spec;
    try {
      module = native();
    } catch (e) {
      return Promise.reject(e);
    }
    return module
      .validateConnection(host, port, normalizeTimeout(timeoutMs))
      .then(decodeOutcome);
  },

  /**
   * Sets native log verbosity. Full startup coverage requires the native init
   * helper's log-level parameter; this call adjusts verbosity at runtime.
   */
  setLogLevel(level: TrustPinLogLevel): Promise<void> {
    if (!LOG_LEVELS.includes(level)) {
      return rejectWith(
        TrustPinErrorCodes.INVALID_ARGUMENTS,
        `setLogLevel: level must be one of ${LOG_LEVELS.join(', ')}; got ${String(level)}.`,
      );
    }
    let module: Spec;
    try {
      module = native();
    } catch (e) {
      return Promise.reject(e);
    }
    return module.setLogLevel(level);
  },

  /**
   * Subscribes to definitive validation verdicts. Events buffered from before
   * JS was alive are replayed to the first subscriber. Throws
   * TrustPinError(INVALID_PROJECT_CONFIG) if the native module is missing.
   */
  onValidationEvent(
    listener: (event: TrustPinValidationEvent) => void,
  ): TrustPinEventSubscription {
    return subscribe('validation', module =>
      module.onValidationEvent((payload: ValidationEventPayload) => {
        listener({
          domain: payload.domain,
          code: payload.code ?? null,
          timestampMs: payload.timestampMs,
        });
      }),
    );
  },

  /**
   * Subscribes to verification outcomes: one event per verdict, accepted or
   * refused, cached ones included. Separate from {@link onValidationEvent},
   * whose success and failure events keep their meaning. Events buffered from
   * before JS was alive are replayed to the first subscriber. Throws
   * TrustPinError(INVALID_PROJECT_CONFIG) if the native module is missing.
   */
  onVerificationOutcome(
    listener: (event: TrustPinOutcomeEvent) => void,
  ): TrustPinEventSubscription {
    return subscribe('outcome', module =>
      module.onVerificationOutcome((payload: OutcomeEventPayload) => {
        listener({
          domain: payload.domain,
          outcome: decodeOutcome(payload),
          timestampMs: payload.timestampMs,
        });
      }),
    );
  },

  /**
   * Subscribes to native TrustPin log messages (already filtered by the
   * configured log level). Buffered early messages replay to the first
   * subscriber.
   */
  onLogEvent(listener: (event: TrustPinLogEvent) => void): TrustPinEventSubscription {
    return subscribe('log', module =>
      module.onLogEvent((payload: LogEventPayload) => {
        listener({
          level: (payload.level === 'error' || payload.level === 'debug'
            ? payload.level
            : 'info') as TrustPinLogEvent['level'],
          message: payload.message,
          timestampMs: payload.timestampMs,
        });
      }),
    );
  },
};

export { TrustPinError, TrustPinErrorCodes };
export type { TrustPinErrorCode };
export default TrustPin;
