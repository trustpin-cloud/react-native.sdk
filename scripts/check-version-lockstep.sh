#!/usr/bin/env bash
# Asserts that every place carrying a version or floor agrees.
#
# Three independent locksteps, each of which can ship a broken SDK silently:
#   1. The native SDK line (plugin X.Y.x <-> native X.Y.x; a release
#      candidate X.Y.Z-rc.N <-> native X.Y.Z.rc.N exactly)
#   2. The Kotlin toolchain floor, required by the native SDK's metadata
#   3. The Android minSdk floor
#
# Run on every pull request, not only at release: drift is cheapest to fix in
# the change that introduces it.
set -euo pipefail

cd "$(dirname "$0")/.."

failures=0

fail() {
  echo "✗ $*" >&2
  failures=$((failures + 1))
}

pass() {
  echo "✓ $*"
}

extract() {
  # extract <file> <sed-expression> — prints the first capture or nothing
  sed -n -E "$2" "$1" | head -1
}

# ---------------------------------------------------------------- native line

PKG_VERSION=$(node -p "require('./package.json').version")
PKG_LINE=${PKG_VERSION%%-*}                      # drop any -dev / -rc.N suffix
PKG_MINOR=${PKG_LINE%.*}                         # 8.0.0 -> 8.0

# A release candidate (X.Y.Z-rc.N, the npm spelling) pins the native release
# candidate exactly: Maven spells it X.Y.Z.rc.N; Swift Package Manager only
# accepts SemVer tags, so swift.sdk is pinned with exactVersion X.Y.Z-rc.N.
# Each package manager orders pre-releases differently, so a range would not
# reliably select the candidate.
NATIVE_RC=""
case "$PKG_VERSION" in
  *-rc.*)
    rc_number=${PKG_VERSION##*-rc.}
    if [[ "$rc_number" =~ ^[0-9]+$ ]]; then
      NATIVE_RC="${PKG_LINE}.rc.${rc_number}"
    else
      fail "package.json version ${PKG_VERSION}: a release candidate is spelled X.Y.Z-rc.N"
    fi
    ;;
esac

# iOS: both podspecs take the native SDK from the swift.sdk Swift package
# through React Native's spm_dependency helper. The helper adds one package
# reference per URL, with the requirement of the first podspec it evaluates,
# so both podspecs must name the same URL and the same requirement.
SPM_URL="https://github.com/trustpin-cloud/swift.sdk"
spm_requirement() {
  # spm_requirement <podspec|helper> — the requirement hash, normalised to "kind version"
  sed -n -E 's/.*(requirement:|REQUIREMENT =) *\{ *kind: *"([A-Za-z]+)", *(minimumVersion|version): *"([^"]+)" *\}.*/\2 \4/p' "$1" | head -1
}
SPM_REQ=$(spm_requirement TrustPinReactNative.podspec)
SPM_REQ_ATTEST=$(spm_requirement attest/TrustPinReactNativeAttest.podspec)
# The Podfile helper adds the same package to the app target, and the
# Package.swift manifests (React Native's SwiftPM mode) declare it themselves.
SPM_REQ_HELPER=$(spm_requirement scripts/trustpin_pods.rb)
swift_requirement() {
  # swift_requirement <Package.swift> — the swift.sdk requirement as "kind version"
  sed -n -E \
    -e "s|.*\.package\(url: \"${SPM_URL}\", \.upToNextMinor\(from: \"([^\"]+)\"\)\).*|upToNextMinorVersion \1|p" \
    -e "s|.*\.package\(url: \"${SPM_URL}\", exact: \"([^\"]+)\"\).*|exactVersion \1|p" \
    "$1" | head -1
}
SPM_REQ_PACKAGE=$(swift_requirement Package.swift)
SPM_REQ_PACKAGE_ATTEST=$(swift_requirement attest/Package.swift)

echo "native SDK line"
echo "  package.json          ${PKG_VERSION} (line ${PKG_MINOR}${NATIVE_RC:+, release candidate ${NATIVE_RC}})"
echo "  podspec swift.sdk     ${SPM_REQ:-<none>}"
echo "  attest podspec        ${SPM_REQ_ATTEST:-<none>}"
echo "  Podfile helper        ${SPM_REQ_HELPER:-<none>}"
echo "  Package.swift         ${SPM_REQ_PACKAGE:-<none>}"
echo "  attest Package.swift  ${SPM_REQ_PACKAGE_ATTEST:-<none>}"
echo "  gradle strictly       $(grep -oE 'strictly\("[^"]+"\)' android/build.gradle | head -1)"

ATTEST_VERSION=$(node -p "require('./attest/package.json').version")
ATTEST_PEER=$(node -p "require('./attest/package.json').peerDependencies['@trustpin/react-native']")
echo "  attest package.json   ${ATTEST_VERSION} (peer @trustpin/react-native ${ATTEST_PEER})"

# The package version must live in exactly one file per package.
grep -q 's\.version *= *package\["version"\]' TrustPinReactNative.podspec ||
  fail "podspec no longer derives s.version from package.json"
grep -q 's\.version *= *package\["version"\]' attest/TrustPinReactNativeAttest.podspec ||
  fail "attest podspec no longer derives s.version from attest/package.json"

# TrustPin is not on CocoaPods trunk from 8.0.0 on: no podspec may declare it
# as a pod, and both must name the swift.sdk package and its products.
for spec in TrustPinReactNative.podspec attest/TrustPinReactNativeAttest.podspec; do
  ! grep -qE 's\.dependency +"TrustPin' "$spec" ||
    fail "${spec} declares a TrustPin pod; the native SDK comes from swift.sdk (spm_dependency)"
  grep -qF "url: \"${SPM_URL}\"" "$spec" ||
    fail "${spec}: no spm_dependency on ${SPM_URL}"
done
grep -qE 'products: *\["TrustPinKit"\]' TrustPinReactNative.podspec ||
  fail "podspec should use the swift.sdk product TrustPinKit"
grep -qE 'products: *\["TrustPinAttestKit", *"TrustPinKit"\]' attest/TrustPinReactNativeAttest.podspec ||
  fail "attest podspec should use the swift.sdk products TrustPinAttestKit and TrustPinKit"
[ "$SPM_REQ_ATTEST" = "$SPM_REQ" ] ||
  fail "attest podspec requires swift.sdk '${SPM_REQ_ATTEST}', podspec '${SPM_REQ}': both must match"
grep -qF "SWIFT_SDK_URL = \"${SPM_URL}\"" scripts/trustpin_pods.rb ||
  fail "scripts/trustpin_pods.rb: SWIFT_SDK_URL is not ${SPM_URL}"
[ "$SPM_REQ_HELPER" = "$SPM_REQ" ] ||
  fail "scripts/trustpin_pods.rb requires swift.sdk '${SPM_REQ_HELPER}', podspec '${SPM_REQ}': both must match"
[ "$SPM_REQ_PACKAGE" = "$SPM_REQ" ] ||
  fail "Package.swift requires swift.sdk '${SPM_REQ_PACKAGE}', podspec '${SPM_REQ}': both must match"
[ "$SPM_REQ_PACKAGE_ATTEST" = "$SPM_REQ" ] ||
  fail "attest/Package.swift requires swift.sdk '${SPM_REQ_PACKAGE_ATTEST}', podspec '${SPM_REQ}': both must match"

# Every native dependency of both packages sits on the same line: the
# attestation module registers itself on the pinning SDK's default instance,
# so the two packages must resolve one native SDK.
[ "$ATTEST_VERSION" = "$PKG_VERSION" ] ||
  fail "attest/package.json is ${ATTEST_VERSION}, package.json is ${PKG_VERSION}: both packages release together"

if [ -n "$NATIVE_RC" ]; then
  # ------------------------------------------------ release candidate: exact
  [ "$SPM_REQ" = "exactVersion ${PKG_VERSION}" ] ||
    fail "podspec should require swift.sdk { kind: \"exactVersion\", version: \"${PKG_VERSION}\" }, not '${SPM_REQ}'"
  expected_range="strictly(\"${NATIVE_RC}\")"
  [ "$ATTEST_PEER" = "$PKG_VERSION" ] ||
    fail "attest peer dependency on @trustpin/react-native is ${ATTEST_PEER}, expected exactly ${PKG_VERSION}"
else
  # ------------------------------------------------ release: the minor line
  SPM_MIN=$(printf '%s' "$SPM_REQ" | sed -n -E 's/^upToNextMinorVersion ([0-9]+\.[0-9]+\.[0-9]+)$/\1/p')
  GRADLE_LOWER=$(extract android/build.gradle 's/.*strictly\("\[([0-9]+\.[0-9]+\.[0-9]+), *([0-9]+\.[0-9]+\.[0-9]+)\)"\).*/\1/p')
  GRADLE_UPPER=$(extract android/build.gradle 's/.*strictly\("\[([0-9]+\.[0-9]+\.[0-9]+), *([0-9]+\.[0-9]+\.[0-9]+)\)"\).*/\2/p')

  [ -n "$SPM_MIN" ] ||
    fail "podspec: no swift.sdk requirement { kind: \"upToNextMinorVersion\", minimumVersion: \"X.Y.Z\" } found"
  [ -n "$GRADLE_LOWER" ] || fail "android/build.gradle: no strictly(\"[X.Y.Z, X.Y.Z)\") range found"

  if [ -n "$SPM_MIN" ]; then
    [ "${SPM_MIN%.*}" = "$PKG_MINOR" ] ||
      fail "podspec requires swift.sdk ${SPM_MIN}, but package.json is on the ${PKG_MINOR} line"
    # A patch other than .0 would silently narrow the range below the whole minor.
    [ "${SPM_MIN##*.}" = "0" ] ||
      fail "podspec should require swift.sdk from ${SPM_MIN%.*}.0, not ${SPM_MIN}"
  fi

  if [ -n "$GRADLE_LOWER" ]; then
    [ "${GRADLE_LOWER%.*}" = "$PKG_MINOR" ] ||
      fail "gradle range starts at ${GRADLE_LOWER}, but package.json is on the ${PKG_MINOR} line"
    expected_upper="${PKG_MINOR%.*}.$(( ${PKG_MINOR#*.} + 1 )).0"
    [ "$GRADLE_UPPER" = "$expected_upper" ] ||
      fail "gradle range ends at ${GRADLE_UPPER}, expected ${expected_upper} (the next minor)"
  fi

  [ "$ATTEST_PEER" = "~${PKG_MINOR}.0" ] ||
    fail "attest peer dependency on @trustpin/react-native is ${ATTEST_PEER}, expected ~${PKG_MINOR}.0"
  # The Android floor may sit on a patch above .0 (a native fix this package
  # requires); every range in both packages must still be that same one.
  expected_range="strictly(\"[${GRADLE_LOWER:-${PKG_MINOR}.0}, ${PKG_MINOR%.*}.$(( ${PKG_MINOR#*.} + 1 )).0)\")"
fi

for gradle in android/build.gradle attest/android/build.gradle; do
  ranges=$(grep -oE 'strictly\("[^"]+"\)' "$gradle" || true)
  [ -n "$ranges" ] || fail "${gradle}: no strictly(...) native dependency found"
  while IFS= read -r range; do
    [ -z "$range" ] || [ "$range" = "$expected_range" ] || fail "${gradle}: ${range}, expected ${expected_range}"
  done <<< "$ranges"
done

[ "$failures" -eq 0 ] && pass "native SDK line agrees everywhere"

# -------------------------------------------------------------- Kotlin floor

before=$failures
KOTLIN_LIB=$(extract android/build.gradle 's/.*def requiredKotlinVersion = "([0-9.]+)".*/\1/p')
KOTLIN_PLUGIN=$(extract plugin/src/types.ts "s/.*REQUIRED_KOTLIN_VERSION = '([0-9.]+)'.*/\1/p")
KOTLIN_EXAMPLE=$(extract example/android/build.gradle 's/.*kotlin-gradle-plugin:([0-9.]+)".*/\1/p')

echo
echo "Kotlin toolchain floor"
echo "  android/build.gradle       ${KOTLIN_LIB:-<none>}"
echo "  plugin/src/types.ts        ${KOTLIN_PLUGIN:-<none>}"
echo "  example/android/build.gradle ${KOTLIN_EXAMPLE:-<none>}"

[ -n "$KOTLIN_LIB" ] || fail "android/build.gradle: no requiredKotlinVersion found"
[ "$KOTLIN_PLUGIN" = "$KOTLIN_LIB" ] ||
  fail "config plugin pins Kotlin ${KOTLIN_PLUGIN}, library requires ${KOTLIN_LIB}"
[ "$KOTLIN_EXAMPLE" = "$KOTLIN_LIB" ] ||
  fail "bare example pins Kotlin ${KOTLIN_EXAMPLE}, library requires ${KOTLIN_LIB}"

# The version quoted in the error message must match, or users are told to set
# a version that still fails.
if [ -n "$KOTLIN_LIB" ]; then
  grep -q "kotlin-gradle-plugin:\${requiredKotlinVersion}" android/build.gradle ||
    fail "the Kotlin guard's error message hardcodes a version instead of interpolating requiredKotlinVersion"
fi

[ "$failures" -eq "$before" ] && pass "Kotlin floor agrees everywhere"

# -------------------------------------------------------------- minSdk floor

before=$failures
MINSDK_LIB=$(extract android/build.gradle 's/.*minSdk = ([0-9]+).*/\1/p')
MINSDK_PLUGIN=$(extract plugin/src/types.ts 's/.*MIN_SDK_VERSION = ([0-9]+).*/\1/p')
MINSDK_EXAMPLE=$(extract example/android/build.gradle 's/.*minSdkVersion = ([0-9]+).*/\1/p')

echo
echo "Android minSdk floor"
echo "  android/build.gradle         ${MINSDK_LIB:-<none>}"
echo "  plugin/src/types.ts          ${MINSDK_PLUGIN:-<none>}"
echo "  example/android/build.gradle ${MINSDK_EXAMPLE:-<none>}"

[ -n "$MINSDK_LIB" ] || fail "android/build.gradle: no minSdk found"
[ "$MINSDK_PLUGIN" = "$MINSDK_LIB" ] ||
  fail "config plugin raises minSdk to ${MINSDK_PLUGIN}, library requires ${MINSDK_LIB}"
[ "$MINSDK_EXAMPLE" = "$MINSDK_LIB" ] ||
  fail "bare example sets minSdk ${MINSDK_EXAMPLE}, library requires ${MINSDK_LIB}"

[ "$failures" -eq "$before" ] && pass "minSdk floor agrees everywhere"

echo
if [ "$failures" -gt 0 ]; then
  echo "$failures lockstep problem(s) found" >&2
  exit 1
fi
echo "all version locksteps agree"
