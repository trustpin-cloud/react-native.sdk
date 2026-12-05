# TrustPin App Attestation for React Native

[![npm](https://img.shields.io/npm/v/@trustpin/react-native-attest.svg)](https://www.npmjs.com/package/@trustpin/react-native-attest)

Proves to your API that a request comes from **your genuine app on a genuine
device** that meets your policy. The device attests to **your own** TrustPin
verifier (Apple App Attest, Android Key Attestation or Play Integrity) and
receives a short-lived token, which travels in the `TrustPin-Attestation`
header; your API or gateway verifies it.

This package wraps the native attestation modules, `TrustPinAttestKit` and
`cloud.trustpin:kotlin-attest` 8.0.x. It requires
[`@trustpin/react-native`](https://www.npmjs.com/package/@trustpin/react-native),
the pinning package.

Attestation is not runtime protection. Setup, the policy, deploying the
verifier and verifying tokens are covered at
[docs.trustpin.cloud](https://docs.trustpin.cloud).

## Requirements

| | Minimum |
|---|---|
| React Native | **0.85** (New Architecture only) |
| `@trustpin/react-native` | the same version, **8.0.x** |
| iOS | 15.0+ |
| Android | minSdk 25 (Android 7.1), **Kotlin 2.2.0+** |
| Verifier | 1.0.0 or later |

## Installation

```bash
npm install @trustpin/react-native @trustpin/react-native-attest
```

Both packages must be on the same version. React Native's Swift Package
Manager mode (React Native 0.88 and later) is supported experimentally.

## Migrating to 8.0.0

8.0.0 requires `@trustpin/react-native` 8.0.x and the TrustPin native SDKs
8.0.x. Downgrading to 7.x is not supported.

- iOS: the native SDK is installed through Swift Package Manager; the
  `trustpin_post_install(installer)` Podfile line from `@trustpin/react-native`
  covers this package too.
- Attested hosts must be written in ASCII form (an internationalized name in
  its `xn--` form).
- Apply the changes listed in "Migrating to 8.0.0" in the
  [`@trustpin/react-native` README](https://github.com/trustpin-cloud/react-native.sdk#migrating-to-800).

## Before you write code

- **The policy:** in the TrustPin console, list your app (Team ID and bundle
  ID, or package name and signing-certificate digests) and publish the policy.
- **Your verifier:** deployed and reachable from the app, and its host
  registered as a domain of your TrustPin project, because verifier calls are
  pinned.
- **iOS:** the **App Attest** capability, which adds the entitlement
  `com.apple.developer.devicecheck.appattest-environment`: `development` for
  builds run from Xcode, `production` for TestFlight and the App Store.
- **Android with Play Integrity:** the number of the Google Cloud project
  linked to the app in Play Console.

## Setup — Expo

List this plugin with the pinning one:

```json
{
  "expo": {
    "plugins": [
      ["@trustpin/react-native", { "organizationId": "…", "projectId": "…", "publicKey": "…" }],
      ["@trustpin/react-native-attest", {
        "verifierUrl": "https://attest.example.com",
        "attestedHosts": ["api.example.com"],
        "appAttestEnvironment": "development"
      }]
    ]
  }
}
```

`npx expo prebuild` adds the attestation keys to the configuration files the
pinning plugin writes, adds the App Attest entitlement, and starts attestation
right after pinning on both platforms. Expo Go cannot run it: use a
development build.

| Prop | Type | Notes |
|------|------|-------|
| `verifierUrl` | string | Your verifier's HTTPS URL. Set it with `attestedHosts`, or neither when your pinning `configFile`s already carry the keys. |
| `attestedHosts` | string[] | The hosts that receive the header, in ASCII form: exact names, or `*.example.com`. No other host receives it. |
| `googleCloudProjectNumber` | string | Android, when the policy uses Play Integrity. |
| `appAttestEnvironment` | `development` \| `production` | The iOS entitlement's value. Defaults to `production`. |
| `logLevel` | `none` \| `error` \| `warning` \| `info` \| `debug` | Passed to the native init helper. |

## Setup — bare React Native

### 1. Add the attestation keys

To the files the pinning setup reads.

**iOS**, `TrustPin-Info.plist`:

```xml
<key>AttestVerifierURL</key>
<string>https://attest.example.com</string>
<key>AttestedHosts</key>
<array>
  <string>api.example.com</string>
</array>
```

**Android**, `assets/trustpin.json`:

```json
"attest_verifier_url": "https://attest.example.com",
"attested_hosts": ["api.example.com"],
"google_cloud_project_number": "123456789012"
```

Leave `google_cloud_project_number` out unless the policy uses Play
Integrity.

### 2. Start attestation after pinning

**iOS**, `AppDelegate.swift`:

```swift
import TrustPinReactNative
import TrustPinReactNativeAttest

TrustPinReactNative.start()
TrustPinReactNativeAttest.start()       // or: .start(logLevel: .debug)
```

**Android**, `MainApplication.kt`:

```kotlin
import cloud.trustpin.reactnative.TrustPinReactNative
import cloud.trustpin.reactnative.attest.TrustPinReactNativeAttest

override fun onCreate() {
  TrustPinReactNative.start(this)
  TrustPinReactNativeAttest.start(this)  // or: .start(this, TrustPinAttestLogLevel.DEBUG)
  super.onCreate()
  loadReactNative(this)
}
```

Then `cd ios && pod install`, and rebuild. The Podfile's
`trustpin_post_install(installer)` line from the
[`@trustpin/react-native` setup](https://github.com/trustpin-cloud/react-native.sdk#3-ios--embed-the-native-sdk)
also covers this package; there is no second line to add. A setup failure
never crashes the app; it shows in the log and the state, and requests go out
without the header.

## Send the header

**Nothing to change.** React Native's networking (`fetch`,
`XMLHttpRequest`, axios) carries the header to the attested hosts, added
natively:

- Requests are never failed by the SDK: when no token is ready, the request
  goes out **without** the header, and your API decides.
- A header the request already carries is kept.
- A redirect never carries the header to another host.

For transports React Native's networking doesn't carry (gRPC, some WebSocket
clients), send `await TrustPinAttest.getToken()` in the `TrustPin-Attestation`
header. For other HTTP clients, `TrustPinAttest.attestationHeaders(url, { headers })`
returns the headers to add.

## Bind tokens to the user's session

```ts
import TrustPinAttest from '@trustpin/react-native-attest';

await TrustPinAttest.bindToHeader('Authorization');
TrustPinAttest.prefetch();
```

Each token is then bound to the request's `Authorization` value, so a token
taken from one session is useless with another. `setTokenBinding(value)` binds
to a fixed value instead; each mode clears the other. `setTokenBinding(null)`
removes the fixed binding only; `bindToHeader(null)` stops header binding and
also clears a fixed binding.

## Sensitive operations: assertions

For an operation that must come from this device, such as a payment, send an
assertion next to the token. It binds the device's attested key to a SHA-256
digest of your choice, typically the request body:

```ts
const body = JSON.stringify({ amount: '1.00', to: 'demo' });
const headers = { Authorization: `Bearer ${session}`, 'Content-Type': 'application/json' };
// With header binding, ask for this request's token first, so it is bound to
// this Authorization value; then add the assertion.
Object.assign(headers, await TrustPinAttest.attestationHeaders(url, { method: 'POST', headers }));
Object.assign(headers, await TrustPinAttest.assertionHeaders(sha256(body))); // 32 bytes
await fetch(url, { method: 'POST', headers, body });
```

- `assertionHeaders` takes the digest as 32 bytes (`Uint8Array` or
  `ArrayBuffer`) or 64 hex characters, and returns both headers: the token and
  `TrustPin-Assertion`. Make one call per operation.
- Your backend passes both headers and its own digest of what it received to
  your verifier.

React Native has no built-in digest API; use your crypto library of choice.

## Simulators, emulators and debug tokens

Simulators and emulators can't produce real evidence. Pass a debug token from
the build, never from a file:

- **iOS simulator:** set `TRUSTPIN_DEBUG_TOKEN` in the Xcode scheme's
  environment, or pass `TrustPinReactNativeAttest.start(debugToken:)` from a
  debug-only build setting. Ignored on devices.
- **Android:** pass `TrustPinReactNativeAttest.start(this, level, debugToken)`
  from a debug-only `BuildConfig` field. Used only in debuggable builds. A
  debug build with an `applicationIdSuffix` must be listed in the policy as
  its own package.

Your policy (**Allow debug tokens**) and your verifier must both allow debug
tokens. Production APIs should refuse them.

## State, events, errors and logging

```ts
const subscription = TrustPinAttest.onStateChange(state => {
  switch (state.status) {
    case 'unavailable': return console.log('No token yet');
    case 'attesting':   return console.log('Attesting…');
    case 'ready':       return console.log('Token ready until', new Date(state.expiresAtMs));
    case 'failed':      return console.log('Failed:', state.error.code, state.retryAtMs ?? 'after restart');
  }
});
```

- `onStateChange` delivers the current state first, then every change.
  `getState()` returns the current state.
- `onEvent` reports what the SDK did, for your monitoring. Events never
  contain a token, a key or a device identifier. New event types can appear
  in a minor release: keep a default case.
- Errors are `TrustPinAttestError` with a stable `code`:

| Code | Meaning |
|---|---|
| `INVALID_CONFIGURATION` | A configuration value was rejected, or the file is missing |
| `ALREADY_INITIALIZED` | Setup ran twice |
| `NOT_SET_UP` | The native init helper never ran |
| `UNSUPPORTED_DEVICE` | This device can't attest the app |
| `EVIDENCE_UNAVAILABLE` | The device can't produce the evidence the policy requires |
| `BINDING_REQUIRED` | The policy requires a binding and none is set yet |
| `ATTESTATION_FAILED` | The verifier refused; see `reasons` |
| `VERIFIER_UNAVAILABLE` | The verifier couldn't be reached |
| `VERIFIER_INCOMPATIBLE` | The verifier is too old for this SDK; update it |
| `INVALID_DIGEST` | `assertionHeaders` got a digest that isn't 32 bytes |
| `INVALID_ARGUMENTS` | An argument was rejected |
| `CANCELLED` | The operation was cancelled |
| `ATTEST_ERROR` | Another attestation error |

  New codes can appear in a minor release: handle unknown ones.

- Logging is off by default: `setLogLevel('debug')` in development, and
  `onLogEvent` to route messages. Logs never contain tokens, key
  certificates, bound values or debug tokens.
- `reset()` discards the device key. It's for support flows, not routine use.

## Backups and privacy

- Device keys are never backed up or synced: a restored app attests again.
- Evidence and tokens go only to your verifier, nothing to TrustPin.
- iOS: the native framework ships a privacy manifest (no tracking, no
  collected data).
- Android: with a Google Cloud project number configured, the app uses the
  Play Integrity API; declare it in Play Console's Data safety form.

## Example apps

The repository's [`example/`](https://github.com/trustpin-cloud/react-native.sdk/tree/main/example)
and [`example-expo/`](https://github.com/trustpin-cloud/react-native.sdk/tree/main/example-expo)
have an **Attestation** tab, next to the **Pinning** one.

## License

See [LICENSE](LICENSE).
