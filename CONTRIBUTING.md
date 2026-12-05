# Contributing

## Checks

```bash
npm ci
npm run typecheck && npm run lint && npm test
./scripts/check-version-lockstep.sh

# Kotlin unit tests, through the bare example (it supplies React Native's Gradle plugin)
(cd example && npm ci)
(cd example/android && ./gradlew :trustpin_react-native:testDebugUnitTest :trustpin_react-native-attest:testDebugUnitTest)

# Swift unit tests, through the bare example
(cd example/ios && pod install)
scripts/test-ios.sh

# Launch check: the Release example app must still be running after launch
(cd example/ios && xcodebuild build -workspace TrustPinExample.xcworkspace \
  -scheme TrustPinExample -configuration Release \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/launch-check CODE_SIGNING_ALLOWED=NO)
scripts/ios-launch-check.sh example/ios/build/launch-check/Build/Products/Release-iphonesimulator/TrustPinExample.app
```

## iOS packaging

The native SDK reaches an app three ways, and all three name the same
swift.sdk package and requirement (`scripts/check-version-lockstep.sh`):

- the podspecs, through React Native's `spm_dependency` helper;
- `scripts/trustpin_pods.rb`, loaded by `TrustPinReactNative.podspec` and
  called by apps as `trustpin_post_install(installer)`, which embeds the
  frameworks in the app target (the Expo config plugin writes the call);
- `Package.swift` and `attest/Package.swift`, for React Native's Swift Package
  Manager mode. They resolve only inside an app, where React Native's packages
  sit at fixed paths relative to `build/generated/autolinking/libs/<name>`.

## Building against unreleased native SDKs

The packages depend on the published native SDKs only. To build the example
against a native release that is not published yet, point the build at local
artifacts without changing any committed manifest. Nothing built this way is
published.

### Android: a Gradle init script

Keep the init script outside the repository and pass it per invocation; do not
install it into `~/.gradle/init.d`:

```groovy
// trustpin-local.init.gradle
def localRepo = new File("/path/to/local/m2").toURI()
allprojects {
    repositories {
        maven {
            url = localRepo
            content { includeGroup "cloud.trustpin" }
        }
    }
}
```

```bash
cd example/android
./gradlew -I /path/to/trustpin-local.init.gradle :app:assembleDebug
```

The dependencies are declared as ranges (`strictly("[X.Y.0, X.(Y+1).0)")`),
which Gradle resolves from a repository's `maven-metadata.xml`. A directory
filled by `publishToMavenLocal` has `maven-metadata-local.xml` instead; for
such a directory declare `mavenLocal { content { includeGroup "cloud.trustpin" } }`
in the init script and run Gradle with `-Dmaven.repo.local=/path/to/local/m2`.

### iOS: a local Swift package

`TrustPinKit` and `TrustPinAttestKit` come from the
[swift.sdk](https://github.com/trustpin-cloud/swift.sdk) Swift package, which
both podspecs add through React Native's `spm_dependency` helper at
`pod install`. To build against an unpublished native release, open
`example/ios/TrustPinExample.xcworkspace` in Xcode and add a local checkout of
the package (a directory named `swift.sdk` whose `Package.swift` points at the
local xcframeworks) with File > Add Package Dependencies > Add Local: a local
package with the same identity replaces the remote one for that workspace.
Do not commit the workspace or `Package.resolved` changes this makes.
