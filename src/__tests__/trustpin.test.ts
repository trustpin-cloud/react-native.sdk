type Listener<T> = (payload: T) => void;
type ValidationPayload = { domain: string; code?: string; timestampMs: number };
type LogPayload = { level: string; message: string; timestampMs: number };
type OutcomePayload = {
  domain: string;
  isAccepted: boolean;
  matchedPin: string;
  caCoverage: string;
  timestampMs: number;
};

const ACCEPTED_OUTCOME = { isAccepted: true, matchedPin: 'leafKey', caCoverage: 'notConfigured' };

function makeNativeMock() {
  const validationListeners: Listener<ValidationPayload>[] = [];
  const logListeners: Listener<LogPayload>[] = [];
  const outcomeListeners: Listener<OutcomePayload>[] = [];
  return {
    awaitConfiguration: jest.fn().mockResolvedValue(undefined),
    isConfigurationLoaded: jest.fn().mockResolvedValue(true),
    validateConnection: jest.fn().mockResolvedValue(ACCEPTED_OUTCOME),
    setLogLevel: jest.fn().mockResolvedValue(undefined),
    flushEarlyValidationEvents: jest.fn(),
    flushEarlyLogEvents: jest.fn(),
    flushEarlyOutcomeEvents: jest.fn(),
    onValidationEvent: jest.fn((listener: Listener<ValidationPayload>) => {
      validationListeners.push(listener);
      return { remove: jest.fn() };
    }),
    onLogEvent: jest.fn((listener: Listener<LogPayload>) => {
      logListeners.push(listener);
      return { remove: jest.fn() };
    }),
    onVerificationOutcome: jest.fn((listener: Listener<OutcomePayload>) => {
      outcomeListeners.push(listener);
      return { remove: jest.fn() };
    }),
    emitValidation(payload: ValidationPayload) {
      validationListeners.forEach(l => l(payload));
    },
    emitLog(payload: LogPayload) {
      logListeners.forEach(l => l(payload));
    },
    emitOutcome(payload: OutcomePayload) {
      outcomeListeners.forEach(l => l(payload));
    },
  };
}

// The wrapper resolves the native module at import time, so each scenario
// re-imports it against a freshly mocked 'react-native'.
async function importTrustPin(nativeModule: unknown) {
  jest.resetModules();
  jest.doMock('react-native', () => ({
    TurboModuleRegistry: { get: jest.fn(() => nativeModule) },
  }));
  return import('../index');
}

describe('error codes', () => {
  it('exposes PLATFORM_TRUST_FAILED as its own code', async () => {
    const { TrustPinErrorCodes } = await importTrustPin(makeNativeMock());
    expect(TrustPinErrorCodes.PLATFORM_TRUST_FAILED).toBe('PLATFORM_TRUST_FAILED');
  });
});

describe('D6 — native module missing', () => {
  const expectRejection = async (promise: Promise<unknown>) => {
    await expect(promise).rejects.toMatchObject({
      name: 'TrustPinError',
      code: 'INVALID_PROJECT_CONFIG',
      message: expect.stringContaining('TrustPinReactNative.start('),
    });
  };

  it('rejects every promise method with INVALID_PROJECT_CONFIG naming the init step', async () => {
    const { TrustPin } = await importTrustPin(null);
    await expectRejection(TrustPin.awaitConfiguration());
    await expectRejection(TrustPin.isConfigurationLoaded());
    await expectRejection(TrustPin.validateConnection('example.com'));
    await expectRejection(TrustPin.setLogLevel('error'));
  });

  it('mentions both native init sites in the message', async () => {
    const { TrustPin } = await importTrustPin(null);
    const error: Error = await TrustPin.awaitConfiguration().then(
      () => {
        throw new Error('expected rejection');
      },
      (e: Error) => e,
    );
    expect(error.message).toContain('didFinishLaunchingWithOptions');
    expect(error.message).toContain('onCreate');
  });

  it('throws synchronously from event subscriptions', async () => {
    const { TrustPin } = await importTrustPin(null);
    expect(() => TrustPin.onValidationEvent(() => {})).toThrow(
      expect.objectContaining({ code: 'INVALID_PROJECT_CONFIG' }),
    );
    expect(() => TrustPin.onLogEvent(() => {})).toThrow(
      expect.objectContaining({ code: 'INVALID_PROJECT_CONFIG' }),
    );
    expect(() => TrustPin.onVerificationOutcome(() => {})).toThrow(
      expect.objectContaining({ code: 'INVALID_PROJECT_CONFIG' }),
    );
  });
});

describe('method pass-through', () => {
  it('awaitConfiguration forwards a positive timeout and defaults otherwise', async () => {
    const native = makeNativeMock();
    const { TrustPin } = await importTrustPin(native);

    await TrustPin.awaitConfiguration(30_000);
    expect(native.awaitConfiguration).toHaveBeenLastCalledWith(30_000);

    await TrustPin.awaitConfiguration();
    expect(native.awaitConfiguration).toHaveBeenLastCalledWith(undefined);

    await TrustPin.awaitConfiguration(0);
    expect(native.awaitConfiguration).toHaveBeenLastCalledWith(undefined);

    await TrustPin.awaitConfiguration(-5);
    expect(native.awaitConfiguration).toHaveBeenLastCalledWith(undefined);

    await TrustPin.awaitConfiguration(Number.NaN);
    expect(native.awaitConfiguration).toHaveBeenLastCalledWith(undefined);
  });

  it('isConfigurationLoaded resolves the native value', async () => {
    const native = makeNativeMock();
    const { TrustPin } = await importTrustPin(native);
    await expect(TrustPin.isConfigurationLoaded()).resolves.toBe(true);
  });

  it('validateConnection defaults port 443', async () => {
    const native = makeNativeMock();
    const { TrustPin } = await importTrustPin(native);
    await TrustPin.validateConnection('example.com');
    expect(native.validateConnection).toHaveBeenLastCalledWith('example.com', 443, undefined);
  });

  it('validateConnection resolves outcome', async () => {
    const native = makeNativeMock();
    native.validateConnection.mockResolvedValueOnce({
      isAccepted: true,
      matchedPin: 'issuerKey',
      caCoverage: 'matched',
    });
    const { TrustPin } = await importTrustPin(native);
    await expect(TrustPin.validateConnection('api.example.com')).resolves.toEqual({
      isAccepted: true,
      matchedPin: 'issuerKey',
      caCoverage: 'matched',
    });
  });

  it('validateConnection decodes every matchedPin and caCoverage', async () => {
    const native = makeNativeMock();
    const { TrustPin } = await importTrustPin(native);
    const pins = ['leafCertificate', 'leafKey', 'issuerKey', 'rootKey', 'noPin'] as const;
    const coverages = [
      'matched',
      'notMatched',
      'notConfigured',
      'unsupported',
      'expired',
      'ineligibleOrigin',
      'invalidPolicy',
      'unavailable',
    ] as const;
    for (const matchedPin of pins) {
      native.validateConnection.mockResolvedValueOnce({ ...ACCEPTED_OUTCOME, matchedPin });
      await expect(TrustPin.validateConnection('example.com')).resolves.toMatchObject({ matchedPin });
    }
    for (const caCoverage of coverages) {
      native.validateConnection.mockResolvedValueOnce({ ...ACCEPTED_OUTCOME, caCoverage });
      await expect(TrustPin.validateConnection('example.com')).resolves.toMatchObject({ caCoverage });
    }
  });

  it('validateConnection reads an unknown native value as no match', async () => {
    const native = makeNativeMock();
    native.validateConnection.mockResolvedValueOnce({
      isAccepted: true,
      matchedPin: 'futurePin',
      caCoverage: 'futureCoverage',
    });
    const { TrustPin } = await importTrustPin(native);
    await expect(TrustPin.validateConnection('example.com')).resolves.toEqual({
      isAccepted: true,
      matchedPin: 'noPin',
      caCoverage: 'unavailable',
    });
  });

  it('validateConnection reads a missing or non-boolean isAccepted as not accepted', async () => {
    const native = makeNativeMock();
    const { TrustPin } = await importTrustPin(native);
    for (const isAccepted of [undefined, null, 'true', 1]) {
      native.validateConnection.mockResolvedValueOnce({ ...ACCEPTED_OUTCOME, isAccepted });
      await expect(TrustPin.validateConnection('example.com')).resolves.toMatchObject({
        isAccepted: false,
      });
    }
  });

  it('passes timeoutMs through', async () => {
    const native = makeNativeMock();
    const { TrustPin } = await importTrustPin(native);
    await TrustPin.validateConnection('example.com', 8443, 15_000);
    expect(native.validateConnection).toHaveBeenLastCalledWith('example.com', 8443, 15_000);

    await TrustPin.validateConnection('example.com', 443, 0);
    expect(native.validateConnection).toHaveBeenLastCalledWith('example.com', 443, undefined);
  });

  it('setLogLevel forwards valid levels', async () => {
    const native = makeNativeMock();
    const { TrustPin } = await importTrustPin(native);
    await TrustPin.setLogLevel('debug');
    expect(native.setLogLevel).toHaveBeenLastCalledWith('debug');
  });
});

describe('INVALID_ARGUMENTS validation', () => {
  it.each([
    ['empty host', () => ({ host: '', port: 443 })],
    ['blank host', () => ({ host: '   ', port: 443 })],
    ['port 0', () => ({ host: 'example.com', port: 0 })],
    ['port > 65535', () => ({ host: 'example.com', port: 70_000 })],
    ['fractional port', () => ({ host: 'example.com', port: 44.3 })],
  ])('rejects validateConnection with %s', async (_label, args) => {
    const native = makeNativeMock();
    const { TrustPin } = await importTrustPin(native);
    const { host, port } = args();
    await expect(TrustPin.validateConnection(host, port)).rejects.toMatchObject({
      code: 'INVALID_ARGUMENTS',
    });
    expect(native.validateConnection).not.toHaveBeenCalled();
  });

  const expectHostRejected = async (host: string) => {
    const native = makeNativeMock();
    const { TrustPin } = await importTrustPin(native);
    await expect(TrustPin.validateConnection(host)).rejects.toMatchObject({
      name: 'TrustPinError',
      code: 'INVALID_ARGUMENTS',
      message: expect.stringContaining('pass the host only, in ASCII form'),
    });
    expect(native.validateConnection).not.toHaveBeenCalled();
  };

  it.each(['https://api.example.com', 'api.example.com/path', 'api.example.com/', 'wss://x.example.com'])(
    'rejects url (%s)',
    async host => {
      await expectHostRejected(host);
    },
  );

  it.each(['api.example.com:443', 'api.example.com:', '127.0.0.1:8443', '[::1]:443'])(
    'rejects host with port (%s)',
    async host => {
      await expectHostRejected(host);
    },
  );

  it.each(['user@api.example.com', 'user:pass@api.example.com', '@api.example.com'])(
    'rejects userinfo (%s)',
    async host => {
      await expectHostRejected(host);
    },
  );

  it.each([' api.example.com', 'api.example.com ', 'api .example.com', 'api.example.com\n'])(
    'rejects whitespace (%j)',
    async host => {
      await expectHostRejected(host);
    },
  );

  it.each(['::1', '2001:db8::1', 'fe80::1:2:3:4', '::ffff:192.0.2.1', '192.0.2.1', 'xn--bcher-kva.example'])(
    'accepts IPv6 literal, IPv4 and ASCII hosts (%s)',
    async host => {
      const native = makeNativeMock();
      const { TrustPin } = await importTrustPin(native);
      await TrustPin.validateConnection(host);
      expect(native.validateConnection).toHaveBeenLastCalledWith(host, 443, undefined);
    },
  );

  it('rejects setLogLevel on an unknown level without calling native', async () => {
    const native = makeNativeMock();
    const { TrustPin } = await importTrustPin(native);
    await expect(
      TrustPin.setLogLevel('verbose' as unknown as 'debug'),
    ).rejects.toMatchObject({ code: 'INVALID_ARGUMENTS' });
    expect(native.setLogLevel).not.toHaveBeenCalled();
  });
});

describe('early-event replay trigger', () => {
  it('replays each stream only after that stream has a listener', async () => {
    const native = makeNativeMock();
    const { TrustPin } = await importTrustPin(native);

    expect(native.flushEarlyValidationEvents).not.toHaveBeenCalled();
    expect(native.flushEarlyLogEvents).not.toHaveBeenCalled();

    TrustPin.onValidationEvent(() => {});
    expect(native.flushEarlyValidationEvents).toHaveBeenCalledTimes(1);
    // Subscribing to one stream must not drain the other stream's backlog:
    // it has no listener yet, so those events would be emitted into the void.
    expect(native.flushEarlyLogEvents).not.toHaveBeenCalled();

    TrustPin.onLogEvent(() => {});
    expect(native.flushEarlyLogEvents).toHaveBeenCalledTimes(1);
  });

  it('attaches the listener before triggering the replay', async () => {
    const native = makeNativeMock();
    const { TrustPin } = await importTrustPin(native);

    TrustPin.onLogEvent(() => {});

    expect(native.onLogEvent.mock.invocationCallOrder[0]!).toBeLessThan(
      native.flushEarlyLogEvents.mock.invocationCallOrder[0]!,
    );
  });

  it('replays at most once per stream', async () => {
    const native = makeNativeMock();
    const { TrustPin } = await importTrustPin(native);

    TrustPin.onValidationEvent(() => {});
    TrustPin.onValidationEvent(() => {});
    TrustPin.onLogEvent(() => {});
    TrustPin.onLogEvent(() => {});

    expect(native.flushEarlyValidationEvents).toHaveBeenCalledTimes(1);
    expect(native.flushEarlyLogEvents).toHaveBeenCalledTimes(1);
  });
});

describe('event decoding', () => {
  it('maps validation payloads: absent code becomes null', async () => {
    const native = makeNativeMock();
    const { TrustPin } = await importTrustPin(native);
    const seen: unknown[] = [];
    TrustPin.onValidationEvent(e => seen.push(e));

    native.emitValidation({ domain: 'api.example.com', timestampMs: 1000 });
    native.emitValidation({ domain: 'evil.example.com', code: 'PINS_MISMATCH', timestampMs: 2000 });

    expect(seen).toEqual([
      { domain: 'api.example.com', code: null, timestampMs: 1000 },
      { domain: 'evil.example.com', code: 'PINS_MISMATCH', timestampMs: 2000 },
    ]);
  });

  it('maps log payloads and coerces unknown levels to info (Flutter parity)', async () => {
    const native = makeNativeMock();
    const { TrustPin } = await importTrustPin(native);
    const seen: unknown[] = [];
    TrustPin.onLogEvent(e => seen.push(e));

    native.emitLog({ level: 'error', message: 'boom', timestampMs: 1 });
    native.emitLog({ level: 'weird', message: 'meh', timestampMs: 2 });

    expect(seen).toEqual([
      { level: 'error', message: 'boom', timestampMs: 1 },
      { level: 'info', message: 'meh', timestampMs: 2 },
    ]);
  });

  it('onVerificationOutcome maps payload', async () => {
    const native = makeNativeMock();
    const { TrustPin } = await importTrustPin(native);
    const seen: unknown[] = [];
    TrustPin.onVerificationOutcome(e => seen.push(e));

    native.emitOutcome({
      domain: 'api.example.com',
      isAccepted: true,
      matchedPin: 'rootKey',
      caCoverage: 'matched',
      timestampMs: 10,
    });
    native.emitOutcome({
      domain: 'evil.example.com',
      isAccepted: false,
      matchedPin: 'noPin',
      caCoverage: 'notMatched',
      timestampMs: 20,
    });

    expect(seen).toEqual([
      {
        domain: 'api.example.com',
        outcome: { isAccepted: true, matchedPin: 'rootKey', caCoverage: 'matched' },
        timestampMs: 10,
      },
      {
        domain: 'evil.example.com',
        outcome: { isAccepted: false, matchedPin: 'noPin', caCoverage: 'notMatched' },
        timestampMs: 20,
      },
    ]);
  });

  it('outcome events do not reach onValidationEvent', async () => {
    const native = makeNativeMock();
    const { TrustPin } = await importTrustPin(native);
    const validation: unknown[] = [];
    TrustPin.onValidationEvent(e => validation.push(e));
    TrustPin.onVerificationOutcome(() => {});

    native.emitOutcome({
      domain: 'api.example.com',
      isAccepted: true,
      matchedPin: 'leafKey',
      caCoverage: 'notConfigured',
      timestampMs: 1,
    });

    expect(validation).toEqual([]);
  });

  it('onVerificationOutcome replays its own backlog once, after attaching', async () => {
    const native = makeNativeMock();
    const { TrustPin } = await importTrustPin(native);

    TrustPin.onValidationEvent(() => {});
    TrustPin.onLogEvent(() => {});
    expect(native.flushEarlyOutcomeEvents).not.toHaveBeenCalled();

    TrustPin.onVerificationOutcome(() => {});
    TrustPin.onVerificationOutcome(() => {});
    expect(native.flushEarlyOutcomeEvents).toHaveBeenCalledTimes(1);
    expect(native.onVerificationOutcome.mock.invocationCallOrder[0]!).toBeLessThan(
      native.flushEarlyOutcomeEvents.mock.invocationCallOrder[0]!,
    );
  });

  it('returns a working unsubscribe handle', async () => {
    const native = makeNativeMock();
    const { TrustPin } = await importTrustPin(native);
    const subscription = TrustPin.onValidationEvent(() => {});
    subscription.remove();
    const nativeSubscription = native.onValidationEvent.mock.results[0]!.value as {
      remove: jest.Mock;
    };
    expect(nativeSubscription.remove).toHaveBeenCalledTimes(1);
  });
});
