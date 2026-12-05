# TrustPin SDK for React Native

[![npm](https://img.shields.io/npm/v/@trustpin/react-native.svg)](https://www.npmjs.com/package/@trustpin/react-native)
[![platform](https://img.shields.io/badge/platform-react--native-blue)](https://reactnative.dev)
[![platform](https://img.shields.io/badge/platform-ios%20%7C%20android-blue)](https://reactnative.dev)

SSL/TLS certificate pinning for **[TrustPin](https://trustpin.cloud)**. It
protects your app's React Native networking against man-in-the-middle attacks
by validating server certificates against signed, remotely managed pins.

> Get started at [TrustPin.cloud](https://trustpin.cloud) | Manage your projects in the [Cloud Console](https://app.trustpin.cloud) | Read the docs at [docs.trustpin.cloud](https://docs.trustpin.cloud)

Pinning is configured and activated in **native code, before any JavaScript
runs**. The JavaScript API only observes it: it reports readiness and events.

## Table of Contents

- [Requirements](#requirements)
- [Migrating to 8.0.0](#migrating-to-800)
- [Installation](#installation)
- [Setup — Expo](#setup--expo)
- [Setup — bare React Native](#setup--bare-react-native)
- [Embedded configuration](#embedded-configuration)
- [Using the SDK](#using-the-sdk)
- [API reference](#api-reference)
- [Error handling](#error-handling)
- [App attestation](#app-attestation)
- [What is pinned](#what-is-pinned)
- [Example apps](#example-apps)
- [License](#license)

## Requirements

| | Minimum |
|---|---|
| React Native | **0.85** (New Architecture only) |
| iOS | 15.0+ |
| Android | minSdk 25 (Android 7.1), **Kotlin 2.2.0+**, **OkHttp 4.12.0** |
| Node | 22.11+ |

On Android the package raises React Native's OkHttp to 4.12.0. If the app
holds OkHttp below 4.12.0, `TrustPinReactNative.start` refuses to start.

## Migrating to 8.0.0

8.0.0 requires the TrustPin native SDKs 8.0.x. Downgrading to 7.x is not
supported.

**Build changes**

- iOS: the native SDK is installed through Swift Package Manager by the
  package's podspec. Remove any `pod 'TrustPinKit'` or
  `pod 'TrustPinAttestKit'` line from your Podfile.
- iOS, bare React Native: add `trustpin_post_install(installer)` to the
  Podfile's `post_install` block (see [step 3](#3-ios--embed-the-native-sdk)),
  then run `pod install`. The Expo config plugin adds it for Expo apps.
- Android: the app must allow OkHttp 4.12.0 or later.

**Code changes**

- `validateConnection` takes a host name or an IP address, not a URL. Pass the
  port as the second argument.
- `validateConnection` resolves with a `TrustPinVerificationOutcome` instead
  of `undefined`.
- Handle the new error code `PLATFORM_TRUST_FAILED`. Server validation is
  stricter and applies in every mode, `permissive` included.
- iOS apps running on a Mac with Apple silicon must be signed with the
  application identifier entitlement of their own App ID.

## Installation

```bash
npm install @trustpin/react-native
# or
yarn add @trustpin/react-native
```

Then follow the setup for your project type below.

On iOS the native SDK comes from the
[swift.sdk](https://github.com/trustpin-cloud/swift.sdk) Swift package, which
Xcode downloads on the first build. With CocoaPods (React Native's default,
Expo included), bare apps add one line to the Podfile (setup step 3 below);
the Expo config plugin adds it for you. React Native's Swift Package Manager
mode (React Native 0.88 and later) is supported experimentally.

Get your credentials by creating a project in the
[TrustPin Cloud Console](https://app.trustpin.cloud): an **Organization ID**,
a **Project ID**, and a base64 **Public Key**.

## Setup — Expo

Add the config plugin to `app.json` / `app.config.js` with your credentials:

```json
{
  "expo": {
    "plugins": [
      ["@trustpin/react-native", {
        "organizationId": "your-org-id",
        "projectId": "your-project-id",
        "publicKey": "LS0tLS1CRUdJTi...",
        "mode": "strict"
      }]
    ]
  }
}
```

Then generate the native projects:

```bash
npx expo prebuild
npx expo run:ios      # or: npx expo run:android
```

The plugin writes the native config files, wires the native init call on both
platforms, adds the `trustpin_post_install(installer)` Podfile call, and raises
the Android toolchain to the SDK's minimums (Kotlin 2.2.0, minSdk 25) without
lowering newer values. Expo Go cannot run pinning — it is native code — so use
a development build.

Credentials are not secret, but they identify your project; keep them out of
public source with `app.config.js` and environment variables.

The config plugin accepts these props:

| Prop | Type | Notes |
|------|------|-------|
| `organizationId` | string | Required unless using `configFile`. |
| `projectId` | string | Required unless using `configFile`. |
| `publicKey` | string | Base64 verification key. Required unless using `configFile`. |
| `mode` | `strict` \| `permissive` | Defaults to `strict`. |
| `configurationUrl` | string | Optional. HTTPS endpoint for a self-hosted signed config. |
| `logLevel` | `none` \| `error` \| `info` \| `debug` | Passed to the native init helper, so it also covers startup logging. |
| `embeddedConfigurationFile` | string | Optional. Path to a signed configuration bundled as a fallback. See [Embedded configuration](#embedded-configuration). |
| `ios.configFile` | string | Path to an existing `TrustPin-Info.plist` instead of generating one. |
| `android.configFile` | string | Path to an existing `trustpin.json` instead of generating one. |
| `android.allowNonOemImages` | boolean | Default `false`. Allows release builds on non-OEM device OS images (real devices only, not emulators). |

Use either inline credentials or a `configFile` for each platform, not both.

## Setup — bare React Native

Bare apps ship the native config files, add one native init call per
platform, and one line to the iOS Podfile.

### 1. Ship the configuration files

**iOS** — add `ios/<YourApp>/TrustPin-Info.plist` and add it to the app target's
**Copy Bundle Resources** phase in Xcode:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>OrganizationId</key>
  <string>your-org-id</string>
  <key>ProjectId</key>
  <string>your-project-id</string>
  <key>PublicKey</key>
  <string>LS0tLS1CRUdJTi...</string>
  <key>Mode</key>
  <string>strict</string>
</dict>
</plist>
```

**Android** — add `android/app/src/main/assets/trustpin.json` (Gradle bundles it
automatically):

```json
{
  "organization_id": "your-org-id",
  "project_id": "your-project-id",
  "public_key": "LS0tLS1CRUdJTi...",
  "mode": "strict"
}
```

| Field | Required | Notes |
|-------|----------|-------|
| organization ID | yes | non-empty string |
| project ID | yes | non-empty string |
| public key | yes | base64-encoded verification key |
| mode | no | `strict` (default, production) or `permissive` |
| configuration URL | no | HTTPS URL for a self-hosted signed config |
| embedded configuration | no | `EmbeddedConfigurationFile` (plist) / `embedded_configuration_asset` (JSON). See [Embedded configuration](#embedded-configuration) |

### 2. Call the native init helper

TrustPin is bootstrapped during native app startup, before the JavaScript
runtime does any networking.

**iOS** — in your native app bootstrap, such as `AppDelegate.swift`:

```swift
import TrustPinReactNative

func application(
  _ application: UIApplication,
  didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
) -> Bool {
  TrustPinReactNative.start()          // or: .start(logLevel: .debug)
  // ...existing React Native setup...
}
```

**Android** — in your native app bootstrap, such as `MainApplication.kt`:

```kotlin
import cloud.trustpin.reactnative.TrustPinReactNative

override fun onCreate() {
  TrustPinReactNative.start(this)      // or: .start(this, TrustPinLogLevel.DEBUG)
  super.onCreate()
  loadReactNative(this)
}
```

### 3. iOS — embed the native SDK

Call `trustpin_post_install` at the end of the `post_install` block in
`ios/Podfile`:

```ruby
post_install do |installer|
  react_native_post_install(
    installer,
    config[:reactNativePath],
    :mac_catalyst_enabled => false,
  )
  trustpin_post_install(installer)
end
```

The function comes with `@trustpin/react-native` (no `require` needed) and
also covers `@trustpin/react-native-attest` when it is installed. Without it
the build stops with an error naming this line.

### 4. Android — align the Kotlin toolchain

The native runtime requires Kotlin 2.2.0 or newer. In your Android Gradle
setup, align the Kotlin plugin version used by the app build:

```groovy
buildscript {
    ext {
        kotlinVersion = "2.2.0"
        minSdkVersion = 25   // TrustPin requires 25; RN's default is 24
    }
    dependencies {
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:2.2.0")
    }
}
```

Then `cd ios && pod install`, and rebuild the app.

## Embedded configuration

You can ship a signed configuration inside the app as a last-resort fallback
for when no configuration is available yet.

Download the signed configuration for your project from the TrustPin dashboard,
then:

**Expo**: point the plugin at it; prebuild copies it into both native projects
and adds the matching key to the generated config files:

```json
["@trustpin/react-native", {
  "organizationId": "your-org-id",
  "projectId": "your-project-id",
  "publicKey": "LS0tLS1CRUdJTi...",
  "embeddedConfigurationFile": "./trustpin-seed.b64"
}]
```

It cannot be combined with `ios.configFile` / `android.configFile`. With your
own config files, declare the key yourself and ship the payload as shown below.

**Bare React Native**: ship the file and reference it by name:

- **iOS**: add `ios/<YourApp>/trustpin-seed.b64` to the app target's **Copy
  Bundle Resources**, then add to `TrustPin-Info.plist`:
  ```xml
  <key>EmbeddedConfigurationFile</key>
  <string>trustpin-seed.b64</string>
  ```
- **Android**: add `android/app/src/main/assets/trustpin-seed.b64`, then add to
  `trustpin.json`:
  ```json
  "embedded_configuration_asset": "trustpin-seed.b64"
  ```

### Requirements

- **Use it only in apps protected by RASP** (runtime application
  self-protection) that guards bundled resources against modification.
- **The file must be the unmodified signed payload** from the dashboard.
- **Regenerate it in CI on every release**, so it is never older than the app
  that ships it.

## Using the SDK

Pinning is already active — ordinary requests are validated with no extra code:

```ts
// This request is pinned inside the TLS handshake. A pin mismatch fails it.
const response = await fetch('https://api.example.com/data');
```

The JavaScript API is for **observing** that enforcement. A common pattern is to
hold first requests until the signed configuration is verified, and to log
validation events:

```ts
import TrustPin from '@trustpin/react-native';

// Fail-closed readiness gate: resolves once the configuration is verified.
try {
  await TrustPin.awaitConfiguration(10_000);
} catch (error) {
  // Do NOT fall through to an unpinned client — treat this as a hard stop.
  console.error('TrustPin configuration unavailable', error);
}

// Definitive pin verdicts (domain + code + timestamp; no certificate material).
const subscription = TrustPin.onValidationEvent(event => {
  if (event.code) {
    console.warn(`Pinning rejected ${event.domain}: ${event.code}`);
  }
});
// subscription.remove() when you are done.
```

To see how each verification was decided, subscribe to the outcomes, one per
verification, accepted or refused:

```ts
TrustPin.onVerificationOutcome(({ domain, outcome }) => {
  console.log(domain, outcome.isAccepted, outcome.matchedPin, outcome.caCoverage);
});
```

Reading an outcome never changes whether a connection is accepted.

## API reference

Import the default export, or named members:

```ts
import TrustPin, { TrustPinError, TrustPinErrorCodes } from '@trustpin/react-native';
```

| Method | Description |
|--------|-------------|
| `awaitConfiguration(timeoutMs?)` | Resolves once the signed configuration is verified and active; rejects on timeout. |
| `isConfigurationLoaded()` | `Promise<boolean>` — whether a validated configuration is currently loaded. |
| `validateConnection(host, port?, timeoutMs?)` | Validates a TLS connection to `host` (a host name or an IP address; `port` defaults to 443) and resolves with a `TrustPinVerificationOutcome`. |
| `setLogLevel(level)` | Sets native log verbosity: `'none' \| 'error' \| 'info' \| 'debug'`. |
| `onValidationEvent(listener)` | Subscribes to definitive pin verdicts. Returns `{ remove() }`. |
| `onVerificationOutcome(listener)` | Subscribes to verification outcomes, accepted or refused. Returns `{ remove() }`. |
| `onLogEvent(listener)` | Subscribes to native TrustPin log output. Returns `{ remove() }`. |

Events from before JavaScript is running are replayed to the first subscriber
of each stream.

```ts
interface TrustPinValidationEvent {
  domain: string;
  code: string | null;   // null = success; else a failure code (see below)
  timestampMs: number;
}

interface TrustPinVerificationOutcome {
  isAccepted: boolean;
  matchedPin: 'leafCertificate' | 'leafKey' | 'issuerKey' | 'rootKey' | 'noPin';
  caCoverage: 'matched' | 'notMatched' | 'notConfigured' | 'unsupported'
    | 'expired' | 'ineligibleOrigin' | 'invalidPolicy' | 'unavailable';
}

interface TrustPinOutcomeEvent {
  domain: string;
  outcome: TrustPinVerificationOutcome;
  timestampMs: number;
}

interface TrustPinLogEvent {
  level: 'error' | 'info' | 'debug';
  message: string;
  timestampMs: number;
}
```

The full generated API reference is published at
[trustpin-cloud.github.io/react-native.sdk](https://trustpin-cloud.github.io/react-native.sdk/modules.html),
and guides at [docs.trustpin.cloud](https://docs.trustpin.cloud).

## Error handling

Every rejection carries a stable string `code`. JS-side failures are a
`TrustPinError`; native rejections carry the same `{ code, message }` shape, so
`error.code` works uniformly:

```ts
import { TrustPinErrorCodes } from '@trustpin/react-native';

try {
  await TrustPin.validateConnection('api.example.com');
} catch (error) {
  switch (error.code) {
    case TrustPinErrorCodes.PLATFORM_TRUST_FAILED: // server not trusted by the system
    case TrustPinErrorCodes.PINS_MISMATCH:        // certificate matched no pin
    case TrustPinErrorCodes.DOMAIN_NOT_REGISTERED: // strict mode: domain not in your config
    case TrustPinErrorCodes.ALL_PINS_EXPIRED:      // every pin for the domain has expired
    default:
      console.error(error.code, error.message);
  }
}
```

| Code | Meaning |
|---|---|
| `INVALID_PROJECT_CONFIG` | The project configuration is missing or invalid, or the native init helper was never called |
| `ERROR_FETCHING_PINNING_INFO` | The pinning configuration could not be fetched |
| `CONFIGURATION_VALIDATION_FAILED` | The pinning configuration failed verification |
| `CONFIG_INTEGRITY_FAILED` | The pinning configuration was refused |
| `INVALID_SERVER_CERT` | The server certificate could not be validated |
| `PLATFORM_TRUST_FAILED` | The server is not trusted by the system; treat it as a possible interception |
| `PINS_MISMATCH` | The server certificate matched no pin |
| `ALL_PINS_EXPIRED` | Every pin for the domain has expired |
| `DOMAIN_NOT_REGISTERED` | Strict mode: the domain is not in your configuration |
| `FETCH_CERTIFICATE_TIMEOUT` | The operation timed out |
| `ALREADY_INITIALIZED` | Setup ran twice |
| `INVALID_ARGUMENTS` | An argument was rejected |
| `CANCELLED` | The operation was cancelled |
| `SETUP_IN_PROGRESS` | Android: setup has not finished yet |
| `LOCK_TIMEOUT` | Android: an internal operation timed out |
| `SSL_CONTEXT_SETUP_FAILED` | Android: TLS setup failed |
| `UNSUPPORTED_DEVICE` | Android: the device is not supported |
| `AWAIT_CONFIGURATION_ERROR` | `awaitConfiguration` failed for another reason |
| `VALIDATE_CONNECTION_ERROR` | `validateConnection` failed for another reason |
| `SET_LOG_LEVEL_ERROR` | `setLogLevel` failed for another reason |

## App attestation

App attestation proves to your API that a request comes from your genuine app
on a genuine device. It is a separate package,
[`@trustpin/react-native-attest`](attest/README.md). Once it is set up,
`fetch`, `XMLHttpRequest` and axios requests to your attested hosts carry the
`TrustPin-Attestation` header, with nothing else to change.

## What is pinned

- **iOS:** every `https` request that goes through React Native's networking:
  `fetch`, `XMLHttpRequest` (and libraries built on them, such as axios) and
  images loaded through it. **WebSockets on iOS are not pinned.**
- **Android:** every request made with React Native's OkHttp clients: `fetch`,
  `XMLHttpRequest`, images, and WebSockets.

**Android:** do not replace React Native's OkHttp client factory after
`TrustPinReactNative.start` runs; a client built outside it may not be pinned.

## Example apps

Two runnable samples live in this repository:

- [`example/`](example) — bare React Native.
- [`example-expo/`](example-expo) — Expo dev-client, which doubles as the config
  plugins' living test.

Both have two tabs: **Pinning** and **Attestation**, each with its own log.

## License

TrustPin Binary License Agreement — see [LICENSE](LICENSE).
