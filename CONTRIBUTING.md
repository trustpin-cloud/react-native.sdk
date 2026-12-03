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
```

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

### iOS: `TRUSTPIN_SWIFT_LOCAL`

`example/ios/Podfile` takes `TrustPinKit` and `TrustPinAttestKit` from a local
directory when `TRUSTPIN_SWIFT_LOCAL` is set, and is unchanged otherwise. The
directory holds both xcframeworks and their podspecs.

```bash
cd example/ios
TRUSTPIN_SWIFT_LOCAL=/path/to/swift.sdk pod install
```

Do not commit the `Podfile.lock` written this way: restore it with
`git checkout example/ios/Podfile.lock`.

### Version lockstep while the native release is unpublished

`scripts/check-version-lockstep.sh` fails while the committed
`example/ios/Podfile.lock` still resolves the previous native line (for 8.0.0,
TrustPinKit 7.1.0). That failure is intended: the lock can only move to the new
line once the native SDKs are published, because a lock written against local
artifacts is never committed. Do not relax the check or commit a local lock to
make it pass; run `pod update TrustPinKit TrustPinAttestKit` in `example/ios`
and commit that lock after the native release is public.
