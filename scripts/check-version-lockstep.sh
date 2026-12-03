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
# candidate exactly, in the Maven and CocoaPods spelling X.Y.Z.rc.N: each
# package manager orders pre-releases differently, so a range would not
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

POD_DEP_LINE=$(extract TrustPinReactNative.podspec 's/.*s\.dependency "TrustPinKit", "([^"]+)".*/\1/p')
# The resolved version (PODS section), not a requirement such as "(= 8.0.0)".
PODFILE_LOCK=$(extract example/ios/Podfile.lock 's/.*- TrustPinKit \(([0-9][^)]*)\).*/\1/p')

echo "native SDK line"
echo "  package.json          ${PKG_VERSION} (line ${PKG_MINOR}${NATIVE_RC:+, release candidate ${NATIVE_RC}})"
echo "  podspec dependency    ${POD_DEP_LINE:-<none>}"
echo "  gradle strictly       $(grep -oE 'strictly\("[^"]+"\)' android/build.gradle | head -1)"
echo "  example Podfile.lock  ${PODFILE_LOCK:-<none>}"

ATTEST_VERSION=$(node -p "require('./attest/package.json').version")
ATTEST_PEER=$(node -p "require('./attest/package.json').peerDependencies['@trustpin/react-native']")
echo "  attest package.json   ${ATTEST_VERSION} (peer @trustpin/react-native ${ATTEST_PEER})"

# The package version must live in exactly one file per package.
grep -q 's\.version *= *package\["version"\]' TrustPinReactNative.podspec ||
  fail "podspec no longer derives s.version from package.json"
grep -q 's\.version *= *package\["version"\]' attest/TrustPinReactNativeAttest.podspec ||
  fail "attest podspec no longer derives s.version from attest/package.json"

# Every native dependency of both packages sits on the same line: the
# attestation module registers itself on the pinning SDK's default instance,
# so the two packages must resolve one native SDK.
[ "$ATTEST_VERSION" = "$PKG_VERSION" ] ||
  fail "attest/package.json is ${ATTEST_VERSION}, package.json is ${PKG_VERSION}: both packages release together"

if [ -n "$NATIVE_RC" ]; then
  # ------------------------------------------------ release candidate: exact
  [ "$POD_DEP_LINE" = "= ${NATIVE_RC}" ] ||
    fail "podspec should depend on TrustPinKit '= ${NATIVE_RC}', not '${POD_DEP_LINE}'"
  for pod in TrustPinAttestKit TrustPinKit; do
    grep -q "s\.dependency \"${pod}\", \"= ${NATIVE_RC}\"" attest/TrustPinReactNativeAttest.podspec ||
      fail "attest podspec should depend on ${pod} '= ${NATIVE_RC}'"
  done
  expected_range="strictly(\"${NATIVE_RC}\")"
  [ "$ATTEST_PEER" = "$PKG_VERSION" ] ||
    fail "attest peer dependency on @trustpin/react-native is ${ATTEST_PEER}, expected exactly ${PKG_VERSION}"
  if [ -n "$PODFILE_LOCK" ]; then
    [ "$PODFILE_LOCK" = "$NATIVE_RC" ] ||
      fail "example/ios/Podfile.lock pins TrustPinKit ${PODFILE_LOCK}, expected ${NATIVE_RC}; run pod update"
  fi
else
  # ------------------------------------------------ release: the minor line
  POD_DEP=$(printf '%s' "$POD_DEP_LINE" | sed -n -E 's/^~> ([0-9]+\.[0-9]+\.[0-9]+)$/\1/p')
  GRADLE_LOWER=$(extract android/build.gradle 's/.*strictly\("\[([0-9]+\.[0-9]+\.[0-9]+), *([0-9]+\.[0-9]+\.[0-9]+)\)"\).*/\1/p')
  GRADLE_UPPER=$(extract android/build.gradle 's/.*strictly\("\[([0-9]+\.[0-9]+\.[0-9]+), *([0-9]+\.[0-9]+\.[0-9]+)\)"\).*/\2/p')

  [ -n "$POD_DEP" ] || fail "podspec: no 'TrustPinKit, \"~> X.Y.Z\"' dependency found"
  [ -n "$GRADLE_LOWER" ] || fail "android/build.gradle: no strictly(\"[X.Y.Z, X.Y.Z)\") range found"

  if [ -n "$POD_DEP" ]; then
    [ "${POD_DEP%.*}" = "$PKG_MINOR" ] ||
      fail "podspec depends on TrustPinKit ${POD_DEP}, but package.json is on the ${PKG_MINOR} line"
    # A patch other than .0 would silently narrow the range below the whole minor.
    [ "${POD_DEP##*.}" = "0" ] ||
      fail "podspec should depend on '~> ${POD_DEP%.*}.0', not '~> ${POD_DEP}'"
  fi

  if [ -n "$GRADLE_LOWER" ]; then
    [ "${GRADLE_LOWER%.*}" = "$PKG_MINOR" ] ||
      fail "gradle range starts at ${GRADLE_LOWER}, but package.json is on the ${PKG_MINOR} line"
    expected_upper="${PKG_MINOR%.*}.$(( ${PKG_MINOR#*.} + 1 )).0"
    [ "$GRADLE_UPPER" = "$expected_upper" ] ||
      fail "gradle range ends at ${GRADLE_UPPER}, expected ${expected_upper} (the next minor)"
  fi

  if [ -n "$PODFILE_LOCK" ]; then
    [ "${PODFILE_LOCK%.*}" = "$PKG_MINOR" ] ||
      fail "example/ios/Podfile.lock pins TrustPinKit ${PODFILE_LOCK}; run pod update after bumping the line"
  fi

  [ "$ATTEST_PEER" = "~${PKG_MINOR}.0" ] ||
    fail "attest peer dependency on @trustpin/react-native is ${ATTEST_PEER}, expected ~${PKG_MINOR}.0"
  for pod in TrustPinAttestKit TrustPinKit; do
    grep -q "s\.dependency \"${pod}\", \"~> ${PKG_MINOR}\.0\"" attest/TrustPinReactNativeAttest.podspec ||
      fail "attest podspec should depend on ${pod} '~> ${PKG_MINOR}.0'"
  done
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
