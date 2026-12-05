# TrustPin SDK for React Native

[![npm](https://img.shields.io/npm/v/@trustpin/react-native.svg)](https://www.npmjs.com/package/@trustpin/react-native)
[![platform](https://img.shields.io/badge/platform-react--native-blue)](https://reactnative.dev)
[![platform](https://img.shields.io/badge/platform-ios%20%7C%20android-blue)](https://reactnative.dev)

SSL/TLS certificate pinning for **[TrustPin](https://trustpin.cloud)**, enforced
**inside the TLS handshake** by the native TrustPin SDKs. It protects your app's
React Native networking against man-in-the-middle attacks by validating server
certificates against cryptographically signed, remotely managed public-key pins.

> Get started at [TrustPin.cloud](https://trustpin.cloud) | Manage your projects in the [Cloud Console](https://app.trustpin.cloud)

Pinning is configured and activated in **native code, before any JavaScript
runs**, so it cannot be weakened from JS — including from over-the-air JS
updates. The JavaScript API is observe-only: it reports readiness and events but
holds no lever that disables or reconfigures pinning.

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
- [Coverage and boundaries](#coverage-and-boundaries)
- [Example apps](#example-apps)
- [License](#license)

## Requirements

| | Minimum |
|---|---|
| React Native | **0.85** (New Architecture only) |
| iOS | 15.0+ |
| Android | minSdk 25 (Android 7.1), **Kotlin 2.2.0+**, **OkHttp 4.12.0** |
| Node | 22.11+ |

On Android the package raises React Native's OkHttp to 4.12.0 (an app already
on a later OkHttp, 5.x included, keeps its version). If an app holds OkHttp
below 4.12.0, for example with `strictly`, `force` or an exclusion,
`TrustPinReactNative.start` refuses to start: it throws an
`IllegalStateException` naming the version found, and React Native's network
requests fail until the app allows 4.12.0 or later.

This package targets the current React Native app model and is intended for
application integrations rather than multi-tenant library consumption. macOS
support will follow once react-native-macos reaches the RN 0.85 line.

## Migrating to 8.0.0

8.0.0 requires the TrustPin native SDKs 8.0.x. Going back from 8.0.0 to a 7.x
release of this package is not supported.

**Build changes**

- iOS: the native SDK comes from the
  [swift.sdk](https://github.com/trustpin-cloud/swift.sdk) Swift package,
  which the package's podspec adds at `pod install`. CocoaPods trunk no longer
  carries TrustPin. Remove any `pod 'TrustPinKit'` or `pod 'TrustPinAttestKit'`
  line from your Podfile.
- iOS, bare React Native: add `trustpin_post_install(installer)` to the
  Podfile's `post_install` block (see [step 3](#3-ios--embed-the-native-sdk)),
  then run `pod install`. Without it the build stops with an error naming
  the missing line. Expo apps get the line from the config plugin at
  `npx expo prebuild`; apps on React Native's Swift Package Manager mode need
  nothing extra.

**Code changes**

- `validateConnection` resolves with the verification outcome (see
  [API reference](#api-reference)) instead of `undefined`. Code that ignores
  the value needs no change.
- `validateConnection` takes a bare host name in ASCII form or an IP address.
  A URL, a port, a path, user information or whitespace is rejected with
  `INVALID_ARGUMENTS`; nothing is trimmed or rewritten. Pass the port as the
  second argument, and an internationalized name in its `xn--` form.
  `validateConnection('https://api.example.com')` worked on Android in 7.x and
  is now rejected on both platforms.
- A server that the system does not trust, or whose certificate is not valid
  for the host, is reported as `PLATFORM_TRUST_FAILED`. In 7.x,
  `validateConnection` checked the pins only, and a connection refused for
  this reason sent no validation event. Treat it as a possible interception
  attempt, not as a setup problem.
- Android: the app runs OkHttp 4.12.0 or later (see
  [Requirements](#requirements)).
- iPhone and iPad apps that also run on a Mac with Apple silicon must be
  signed with the application identifier entitlement of their own App ID; an
  app with a legacy App ID prefix lists
  `$(AppIdentifierPrefix)$(PRODUCT_BUNDLE_IDENTIFIER)` first. Without it,
  setup fails on the Mac with `CONFIG_INTEGRITY_FAILED` and every pinned
  connection is refused there.

**Behaviour changes**

1. A configuration published for another project is refused
   (`CONFIG_INTEGRITY_FAILED`).
2. An [embedded configuration](#embedded-configuration) must be a copy of one
   published for the project. A downloaded configuration older than it, or of
   the same version with other content, is refused.
3. A server that the system does not trust, or whose certificate is not valid
   for the host, is refused in every mode, `permissive` included, and appears
   in the validation events as `PLATFORM_TRUST_FAILED`.
4. A server certificate must list the host among its subject alternative
   names. A certificate that names the host only as its common name is
   refused.
5. A configuration that lists a domain twice fails verification
   (`CONFIGURATION_VALIDATION_FAILED`).
6. A configuration served from `configurationUrl` must be the exact signed
   file published for the project.
7. Attested hosts are written in ASCII form (`@trustpin/react-native-attest`).
8. Certificate authority policies apply only where the platform supports
   them: iOS and iPadOS 17.5 and later, and Android 10 and later. Elsewhere,
   only the leaf pins of a domain apply.
9. The limits that apply to every pinned connection, described in
   [Coverage and boundaries](#coverage-and-boundaries): an open connection to a
   host may carry further requests after a configuration change; a WebSocket
   is checked when it opens; a request already sent is not recalled. On iOS,
   WebSockets are not pinned at all.

## Installation

```bash
npm install @trustpin/react-native
# or
yarn add @trustpin/react-native
```

Then follow the setup for your project type below.

On iOS the native SDK comes from the
[swift.sdk](https://github.com/trustpin-cloud/swift.sdk) Swift package, which
Xcode downloads from GitHub on the first build:

- **CocoaPods** (React Native's default, Expo included): the podspec adds the
  package at `pod install`. Bare apps add one line to the Podfile (setup step 3
  below); the Expo config plugin adds it for you.
- **React Native's Swift Package Manager mode** (React Native 0.88 and later,
  `npx react-native spm add`): both packages ship a `Package.swift`, which
  React Native's autolinking picks up. Nothing extra to do. Get your credentials by
creating a project in the [TrustPin Cloud Console](https://app.trustpin.cloud):
an **Organization ID**, a **Project ID**, and a base64 **Public Key**.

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
platforms, adds the Podfile call that embeds the iOS native SDK, and raises the Android toolchain to the SDK's minimums (Kotlin
2.2.0, minSdk 25). It never lowers them: an app already on a newer Kotlin
(set in `android/build.gradle` or through `expo-build-properties`) or a higher
minSdk keeps its own. Expo Go cannot run pinning — it is native code — so use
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
| `configurationUrl` | string | Optional. HTTPS endpoint for a self-hosted signed config. Must point at a public host: loopback and private addresses are rejected by the native SDK. |
| `logLevel` | `none` \| `error` \| `info` \| `debug` | Passed to the native init helper, so it also covers startup logging. |
| `embeddedConfigurationFile` | string | Optional. Path to a signed configuration bundled as a last-resort fallback. See [Embedded configuration](#embedded-configuration). |
| `ios.configFile` | string | Path to an existing `TrustPin-Info.plist` instead of generating one. |
| `android.configFile` | string | Path to an existing `trustpin.json` instead of generating one. |
| `android.allowNonOemImages` | boolean | Default `false`. Allows release builds on non-OEM device OS images (real devices only, not emulators). |

Inline credentials and a `configFile` for the same platform are rejected rather
than silently resolved, and partial credentials are rejected too, naming what
is missing.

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
| configuration URL | no | HTTPS URL on a public host for a self-hosted signed config (loopback/private addresses are rejected) |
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

The function comes with `@trustpin/react-native` (no `require` needed). It
links and embeds TrustPinKit, and TrustPinAttestKit when
`@trustpin/react-native-attest` is installed, in the app target; running
`pod install` again changes nothing. Without it the build stops with an error
naming this line, instead of an app that fails at launch.

### 4. Android — align the Kotlin toolchain

The native runtime requires an Android Kotlin toolchain version compatible with
its shipped metadata. In your Android Gradle setup, align the Kotlin plugin
version used by the app build with the runtime requirement.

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

TrustPin fetches its signed pinning configuration online and keeps the last
validated one on the device. For the one case where neither exists, the app's
**very first start while every configuration source is unreachable**, you can
ship a signed configuration inside the app as a last-resort fallback.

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

It cannot be combined with `ios.configFile` / `android.configFile`: the plugin
only adds the key to files it generates. With your own config files, declare
the key yourself and ship the payload as shown below.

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
  self-protection) that guards bundled resources against modification. An
  unprotected app must not ship an embedded configuration.
- **The file must be the unmodified signed payload** from the dashboard. It is
  verified against `publicKey` during native setup; a file that is missing,
  unreadable, or fails verification fails startup with
  `INVALID_PROJECT_CONFIG`.
- **Regenerate it in CI on every release**, so it is never older than the app
  that ships it. Pins expire on their own schedule, and an embedded configuration
  whose pins have all expired is equivalent to having no fallback.

### Behaviour

- It is never preferred over an online source or over a configuration the SDK
  has already fetched and validated.
- It is subject to the same integrity checks as any other configuration: a
  device that has already trusted a newer configuration will not accept an
  older embedded one.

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

To see how each verification was decided, which kind of pin matched and
whether the domain's certificate authority policy matched, subscribe to the
outcomes. They arrive on their own subscription, one per verification,
accepted or refused; validation events are unchanged.

```ts
TrustPin.onVerificationOutcome(({ domain, outcome }) => {
  console.log(domain, outcome.isAccepted, outcome.matchedPin, outcome.caCoverage);
});
```

The outcome describes a decision already taken: reading it never changes
whether a connection is accepted.

## API reference

Import the default export, or named members:

```ts
import TrustPin, { TrustPinError, TrustPinErrorCodes } from '@trustpin/react-native';
```

| Method | Description |
|--------|-------------|
| `awaitConfiguration(timeoutMs?)` | Fail-closed readiness gate. Resolves once the signed configuration is fetched, verified, and active. Rejects `FETCH_CERTIFICATE_TIMEOUT` on timeout. The native side clamps the timeout to 10–120 s. |
| `isConfigurationLoaded()` | `Promise<boolean>` — whether a validated configuration is currently loaded. |
| `validateConnection(host, port?, timeoutMs?)` | Opens a TLS connection to `host:port` (`port` defaults to 443) and validates it: system trust, the host name, then the pins. Resolves with a `TrustPinVerificationOutcome`; rejects with a stable code otherwise. `host` is a bare host name in ASCII form or an IP address (see below). This validates that connection only, not any other connection your app opens. |
| `setLogLevel(level)` | Sets native log verbosity: `'none' \| 'error' \| 'info' \| 'debug'`. |
| `onValidationEvent(listener)` | Subscribes to definitive pin verdicts. Returns `{ remove() }`. |
| `onVerificationOutcome(listener)` | Subscribes to verification outcomes, one per verification, accepted or refused. Returns `{ remove() }`. |
| `onLogEvent(listener)` | Subscribes to native TrustPin log output. Returns `{ remove() }`. |

**Host names.** `validateConnection` rejects a value containing `://`, `/`,
`@`, whitespace, or `:` (other than in an IPv6 address) with
`INVALID_ARGUMENTS` and the message "pass the host only, in ASCII form". It
never rewrites the value. Write an internationalized name in its `xn--` form.
Any other value that is not a valid host name or IP address, a name written
in Unicode for example, is refused by the native SDK with
`INVALID_SERVER_CERT`.

**Timeouts.** `timeoutMs` bounds the whole call. Undefined or not positive
uses the default of 30 seconds; other values are clamped to 10–120 seconds,
so a value under 10 seconds waits 10 seconds. On timeout the call rejects with
`FETCH_CERTIFICATE_TIMEOUT`, the same code as `awaitConfiguration` and as a
connection that waited for the configuration.

Events buffered before JavaScript is alive (cold-start pin failures) are
replayed to the first subscriber of each stream.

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
[trustpin-cloud.github.io/react-native.sdk](https://trustpin-cloud.github.io/react-native.sdk/modules.html).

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
    case TrustPinErrorCodes.PLATFORM_TRUST_FAILED: // not trusted by the system, or not valid for the host
    case TrustPinErrorCodes.PINS_MISMATCH:        // certificate matched no pin — possible MITM
    case TrustPinErrorCodes.DOMAIN_NOT_REGISTERED: // strict mode: domain not in your config
    case TrustPinErrorCodes.ALL_PINS_EXPIRED:      // every pin for the domain has expired
    default:
      console.error(error.code, error.message);
  }
}
```

Common codes: `PLATFORM_TRUST_FAILED`, `PINS_MISMATCH`, `ALL_PINS_EXPIRED`,
`DOMAIN_NOT_REGISTERED`, `INVALID_SERVER_CERT`, `FETCH_CERTIFICATE_TIMEOUT`,
`CONFIG_INTEGRITY_FAILED`, `CONFIGURATION_VALIDATION_FAILED`,
`INVALID_PROJECT_CONFIG` (also raised if the native init helper was never
wired), and `INVALID_ARGUMENTS`.

`PLATFORM_TRUST_FAILED` means the server's certificate is not trusted by the
system, or is not valid for the host. It is reported in every mode and may
indicate an interception attempt; do not handle it as a setup problem.
`FETCH_CERTIFICATE_TIMEOUT` covers `validateConnection`, `awaitConfiguration`
and connections that waited for the configuration.
Android additionally surfaces `UNSUPPORTED_DEVICE`, `SETUP_IN_PROGRESS`,
`LOCK_TIMEOUT`, and `SSL_CONTEXT_SETUP_FAILED`.

## App attestation

App attestation proves to your API that a request comes from your genuine app
on a genuine device. It is a separate package,
[`@trustpin/react-native-attest`](attest/README.md), so apps that only pin
don't take on the attestation libraries. Set it up natively right after
pinning; from then on `fetch`, `XMLHttpRequest` and axios requests to your
attested hosts carry the `TrustPin-Attestation` header, with nothing else to
change. A redirect carries only the header for its own URL.

## Coverage and boundaries

**What is pinned.**

- **iOS:** every `https` request that goes through React Native's networking:
  `fetch`, `XMLHttpRequest` (and libraries built on them, such as axios) and
  images loaded through it. **WebSockets on iOS are not pinned.**
- **Android:** every request made with React Native's OkHttp clients: `fetch`,
  `XMLHttpRequest`, images, and WebSockets, which are checked when they open.

Each pinned connection is checked in its own TLS handshake, and each redirect
hop is a new pinned request.

**Limits.** These apply to every pinned connection on both platforms:

- A connection that is already open to a host may carry further requests to
  that host after the pinning configuration changes.
- A WebSocket is checked when it opens. A change of configuration does not
  close it.
- A request that has already been sent is not recalled.

**Android: custom network clients.** Pinning is installed on React Native's
OkHttp client factory when `TrustPinReactNative.start` runs. Do not replace
that factory afterwards, and do not set a custom `sslSocketFactory` or
`hostnameVerifier` on a client built from it, for example through a custom
client builder on React Native's networking module: such a client is not
supported and may not be pinned.

## Example apps

Two runnable samples live in this repository:

- [`example/`](example) — bare React Native.
- [`example-expo/`](example-expo) — Expo dev-client, which doubles as the config
  plugins' living test.

Both have two tabs, as the native and Flutter samples do: **Pinning** and
**Attestation**, each with its own log. The Attestation tab makes a protected
call with a token bound to the `Authorization` header and a sensitive call with
an assertion, signs out and resets, and logs the attestation state and events.

## License

TrustPin Binary License Agreement — see [LICENSE](LICENSE).
