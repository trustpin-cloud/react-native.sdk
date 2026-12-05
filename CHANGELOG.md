# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [8.0.0]

Requires the TrustPin native SDKs 8.0.x. Every item marked **Breaking** has a
migration note in the README ("Migrating to 8.0.0"). Going back from 8.0.0 to
a 7.x release of this package is not supported.

### Added

- `validateConnection` resolves with a `TrustPinVerificationOutcome`: whether
  the server was accepted, which kind of pin matched (`matchedPin`) and whether
  the domain's certificate authority policy matched (`caCoverage`). Code that
  ignores the value needs no change.
- `TrustPin.onVerificationOutcome(listener)`: one event per verification,
  accepted or refused, with the domain and its outcome. Events from before
  JavaScript starts are replayed to the first subscriber.
  `onValidationEvent` is unchanged: a `null` code is still a success.
- The error code `PLATFORM_TRUST_FAILED` (`TrustPinErrorCodes.PLATFORM_TRUST_FAILED`).
- iOS: both packages ship a `Package.swift` for React Native's Swift Package
  Manager mode (React Native 0.88 and later).

### Changed

- **Breaking:** the native iOS SDK now comes through Swift Package Manager
  (swift.sdk) via the library's podspec; CocoaPods trunk no longer carries
  TrustPin.
- **Breaking:** bare React Native apps call `trustpin_post_install(installer)`
  in the `post_install` block of `ios/Podfile`, which embeds TrustPinKit (and
  TrustPinAttestKit) in the app; without it the iOS build fails with an error
  naming the line. The Expo config plugin adds the call at prebuild.
- **Breaking:** a server that the system does not trust, or whose certificate
  is not valid for the host, is refused in every mode, `permissive` included,
  and is reported as `PLATFORM_TRUST_FAILED` by `validateConnection` and in
  the validation events. In 7.x, `validateConnection` checked the pins only,
  and a connection refused for this reason sent no validation event.
- **Breaking:** `validateConnection` takes a bare host name in ASCII form or
  an IP address. A value containing `://`, `/`, `@`, whitespace, or `:` other
  than in an IPv6 address is rejected with `INVALID_ARGUMENTS`; the value is no
  longer trimmed. On Android, 7.x accepted a URL and removed its scheme, port
  and path.
- `validateConnection` validates the server in one native call, in this
  order: system trust, the host name, then the pins. `timeoutMs` bounds the
  whole call: undefined or not positive uses 30 seconds, other values are
  clamped to 10–120 seconds. A timeout rejects with
  `FETCH_CERTIFICATE_TIMEOUT`, which also covers `awaitConfiguration` and
  connections that waited for the configuration.
- **Breaking:** a server certificate must list the host among its subject
  alternative names; a host named only as the common name is refused.
- **Breaking:** a configuration published for another project is refused
  (`CONFIG_INTEGRITY_FAILED`), and a configuration that lists a domain twice
  fails verification (`CONFIGURATION_VALIDATION_FAILED`).
- **Breaking:** a configuration served from `configurationUrl` must be the
  exact signed file. An embedded configuration must be a copy of one
  published for the project; a downloaded configuration older than it, or of
  the same version with other content, is refused.
- Certificate authority policies apply on iOS and iPadOS 17.5 and later and
  on Android 10 and later. Elsewhere, only the leaf pins of a domain apply.
- **Breaking:** Android: requires OkHttp 4.12.0 or later. The package raises
  React Native's OkHttp to 4.12.0; an app on a later version keeps it. If an
  app holds OkHttp below 4.12.0, `TrustPinReactNative.start` throws an
  `IllegalStateException` naming the version found, and React Native's network
  requests fail until it is fixed.
- **Breaking:** iPhone and iPad apps that run on a Mac with Apple silicon must
  be signed with the application identifier entitlement of their own App ID;
  without it, setup fails there with `CONFIG_INTEGRITY_FAILED`.
- Native dependencies: the swift.sdk Swift package (TrustPinKit,
  TrustPinAttestKit) up to the next minor from 8.0.0; `cloud.trustpin:kotlin-sdk` and
  `cloud.trustpin:trustpin-okhttp` `strictly("[8.0.0, 8.1.0)")`.

### Documentation

- README: what is pinned on each platform and the limits of a pinned
  connection. WebSockets on iOS are not pinned; on Android they are checked
  when they open. An open connection to a host may carry further requests
  after a configuration change, and a request already sent is not recalled.
- README: on Android, replacing React Native's OkHttp client factory after
  `TrustPinReactNative.start`, or setting a custom `sslSocketFactory` or
  `hostnameVerifier` on a client built from it, is not supported.

## [7.1.1]

### Changed

- Android: the package requires the native SDK 7.1.1 or later (it accepts
  patch updates within 7.1.x).

## [7.1.0] - 2026-11-02

### Added

- App attestation, with the new companion package
  `@trustpin/react-native-attest`. Once it is set up, React Native's `fetch`,
  `XMLHttpRequest` and axios requests to the attested hosts carry the
  `TrustPin-Attestation` header, added natively; a header the request already
  carries is kept, and a redirect carries only the header for its own URL.
  Without `@trustpin/react-native-attest`, nothing changes.

### Changed

- Updated iOS native SDK to 7.1.0 and Android native SDK to 7.1.0. Native
  dependencies now accept patch updates within 7.1.x only (CocoaPods `~>`,
  Gradle `strictly("[7.1.0, 7.2.0)")`).
- Android: React Native's OkHttp client is now configured through the native
  SDK's OkHttp adapter (`cloud.trustpin:trustpin-okhttp` 7.1.x): the same
  in-handshake pinning, plus the attestation interceptor.

### Fixed

- Expo config plugin: the iOS `import TrustPinReactNative` is no longer
  skipped when another line already starts with that text.

## [6.4.0] - 2026-10-03

### Changed

- Updated iOS native SDK to 6.4.0 and Android native SDK to 6.4.0 (no API
  changes; the bridge and config plugin are unaffected).
- `configurationUrl` must now point at a public host: the native SDK rejects
  loopback and private addresses.

## [6.3.0] - 2026-08-26

### Added

- Embedded configuration: a signed configuration bundled with the app, used
  only when no online source and no previously fetched configuration is
  available, typically the app's very first start during an outage. Expo apps
  set the config-plugin prop `embeddedConfigurationFile`, which copies the file
  into both native projects and writes `EmbeddedConfigurationFile` /
  `embedded_configuration_asset` into the generated config files; bare apps
  ship the file and add the key themselves. Intended only for apps whose
  bundled resources are protected by RASP; see "Embedded configuration" in the
  README.

### Changed

- Updated iOS native SDK to 6.3.0 and Android native SDK to 6.3.0.
- A configuration the SDK has fetched and validated is now retained on the
  device and remains usable after a process restart when every configuration
  source is unreachable.

## [6.2.0] - 2026-07-24

### Changed

- Updated iOS/macOS native SDK to 6.2.0 and Android native SDK to 6.2.0.
  Native dependencies now accept patch updates within 6.2.x instead of an
  exact pin (SwiftPM `upToNextMinor`, CocoaPods `~>`, Gradle
  `strictly("[6.2.0, 6.3.0)")`).
