# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [8.0.0]

Requires the native attestation modules 8.0.x and `@trustpin/react-native`
8.0.x, released together. Going back from 8.0.0 to a 7.x release of this
package is not supported.

### Added

- iOS: a `Package.swift` for React Native's Swift Package Manager mode
  (React Native 0.88 and later).

### Changed

- **Breaking:** the native iOS SDK now comes through Swift Package Manager
  (swift.sdk) via the library's podspec; CocoaPods trunk no longer carries
  TrustPin. The `trustpin_post_install(installer)` Podfile line from
  `@trustpin/react-native` 8.0.0 embeds TrustPinAttestKit too.
- **Breaking:** attested hosts are written in ASCII form: an internationalized
  name in its `xn--` form, in `TrustPin-Info.plist`, `trustpin.json` and the
  config plugin.
- Native dependencies: the swift.sdk Swift package (TrustPinAttestKit,
  TrustPinKit) up to the next minor from 8.0.0;
  `cloud.trustpin:kotlin-attest` and `cloud.trustpin:kotlin-sdk`
  `strictly("[8.0.0, 8.1.0)")`. The peer dependency on `@trustpin/react-native`
  is `~8.0.0`.
- Calls to your verifier are pinned with the behaviour of
  `@trustpin/react-native` 8.0.0; see its README, "Migrating to 8.0.0".

## [7.1.1]

### Changed

- Documentation: the minimum attestation verifier is verifier 1.0.0 or later
  (contract version 2). No behaviour change: an older verifier is still
  refused.
- Android: requires the native attestation module 7.1.1 or later, released together
  with `@trustpin/react-native` 7.1.1.

## [7.1.0] - 2026-11-02

### Added

- First release: TrustPin app attestation for React Native on iOS and
  Android, a thin wrapper of the native attestation modules 7.1.x
  (`TrustPinAttestKit`, `cloud.trustpin:kotlin-attest`). Requires
  `@trustpin/react-native` 7.1.x, React Native 0.85 (New Architecture), and a
  verifier at contract version 2 or newer (verifier 0.2.2 or later).
- The native init helper `TrustPinReactNativeAttest.start(...)`, called right
  after `TrustPinReactNative.start(...)`: it sets attestation up from the same
  `TrustPin-Info.plist` / `trustpin.json` as pinning. From then on React
  Native's `fetch`, `XMLHttpRequest` and axios requests to the attested hosts
  carry the `TrustPin-Attestation` header, added natively.
- `TrustPinAttest`: `prefetch`, `getToken`, `attestationHeaders`,
  `assertionHeaders`, `bindToHeader`, `setTokenBinding`, `getState`,
  `onStateChange`, `onEvent`, `onLogEvent`, `reset`, `setLogLevel`, and the
  header names `headerName` and `assertionHeaderName`.
- An Expo config plugin: adds the attestation keys to the configuration
  files, the App Attest entitlement, and the native init call.
- Debug tokens from the build, never from a file: on the iOS simulator and in
  debuggable Android builds.
