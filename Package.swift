// swift-tools-version: 6.0
//
// Swift Package Manager manifest for React Native's SwiftPM mode (React Native
// 0.88 and later, `npx react-native spm add`). CocoaPods apps use
// TrustPinReactNative.podspec instead and never read this file.
//
// React Native's autolinker treats a hand-written manifest as self-managed: it
// references it through <app>/build/generated/autolinking/libs/TrustPinReactNative and
// depends on the product named like the package (`swiftpmConfig.name` in
// package.json). SwiftPM resolves the relative paths below against that link,
// so React Native's own packages are at fixed places, as in the manifests
// `npx react-native spm scaffold` writes:
//   ../../../../xcframeworks   React Native (ReactHeaders, ReactNativeHeaders, ...)
//   ../../../ios               the app's codegen package (ReactAppHeaders)
// The manifest therefore resolves inside a React Native app only.
//
// SwiftPM cannot compile Swift and Objective-C++ in one target, so the Swift
// bridge and the TurboModule adapter are two targets behind one product.

import PackageDescription

let package = Package(
  name: "TrustPinReactNative",
  platforms: [.iOS("15.1")],
  products: [
    .library(name: "TrustPinReactNative", targets: ["TrustPinReactNative", "TrustPinReactNativeObjC"]),
  ],
  dependencies: [
    // Same package and requirement as TrustPinReactNative.podspec and
    // scripts/trustpin_pods.rb (scripts/check-version-lockstep.sh asserts it).
    .package(url: "https://github.com/trustpin-cloud/swift.sdk", .upToNextMinor(from: "8.0.0")),
    .package(name: "ReactNative", path: "../../../../xcframeworks"),
    .package(name: "React-GeneratedCode", path: "../../../ios"),
  ],
  targets: [
    // The Swift bridge: the module an app imports to call start(). Its
    // generated -Swift.h header exposes it to the adapter below.
    .target(
      name: "TrustPinReactNative",
      dependencies: [
        .product(name: "TrustPinKit", package: "swift.sdk"),
      ],
      path: "ios",
      sources: [
        "TrustPinBridge.swift",
        "TrustPinErrorMapping.swift",
        "TrustPinEventHub.swift",
        "TrustPinListeners.swift",
        "TrustPinReactNative.swift",
        "TrustPinSessionCoordinator.swift",
      ]
    ),
    // The TurboModule adapter (Objective-C++), registered by name through
    // codegen.
    .target(
      name: "TrustPinReactNativeObjC",
      dependencies: [
        .target(name: "TrustPinReactNative"),
        .product(name: "ReactHeaders", package: "ReactNative"),
        .product(name: "ReactNativeHeaders", package: "ReactNative"),
        .product(name: "ReactNativeDependenciesHeaders", package: "ReactNative"),
        .product(name: "ReactAppHeaders", package: "React-GeneratedCode"),
      ],
      path: "ios",
      sources: [
        "TrustPinReactNativeModule.mm",
        "TrustPinURLRequestHandler.mm",
      ],
      // The adapter headers stay next to their sources, as in the podspec;
      // nothing imports this module, its classes register by name.
      publicHeadersPath: ".",
      cxxSettings: [
        .headerSearchPath("."),
        .define("DEBUG", .when(configuration: .debug)),
        .define("NDEBUG", .when(configuration: .release)),
      ],
      linkerSettings: [.linkedFramework("UIKit"), .linkedFramework("Foundation")]
    ),
  ],
  cxxLanguageStandard: .cxx20
)
