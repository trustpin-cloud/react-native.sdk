#!/usr/bin/env bash
# Asserts the npm tarball carries everything a consumer needs and nothing it
# shouldn't.
#
#   scripts/check-pack-contents.sh [pack.json]
#   PACKAGE_DIR=attest scripts/check-pack-contents.sh [pack.json]
#
# PACKAGE_DIR selects the package: the repository root (@trustpin/react-native,
# the default) or attest (@trustpin/react-native-attest). With no argument it
# runs `npm pack --dry-run --json` itself. The `files`
# allowlist in package.json already aims for this; the point here is that the
# guarantee is asserted rather than assumed.
set -euo pipefail

cd "$(dirname "$0")/.."
PACKAGE_DIR="${PACKAGE_DIR:-.}"
cd "$PACKAGE_DIR"

PACK_JSON="${1:-}"
if [ -z "$PACK_JSON" ]; then
  PACK_JSON=$(mktemp)
  npm pack --dry-run --json > "$PACK_JSON" 2>/dev/null
fi

# `npm pack --json` reports an array of packed packages up to npm 11, and an
# object keyed by package name from npm 12 on. Accept both so the guard keeps
# working across the npm versions CI and developers actually run.
FILES=$(node -e "
  const d = JSON.parse(require('fs').readFileSync(process.argv[1], 'utf8'));
  const packed = Array.isArray(d) ? d : Object.values(d);
  if (!packed[0] || !packed[0].files) {
    console.error('unexpected \`npm pack --json\` output; cannot read the file list');
    process.exit(1);
  }
  console.log(packed[0].files.map(f => f.path).join('\n'));
" "$PACK_JSON")

failures=0

require() {
  if grep -qxF -- "$1" <<< "$FILES"; then
    echo "✓ ships $1"
  else
    echo "✗ missing from the tarball: $1" >&2
    failures=$((failures + 1))
  fi
}

forbid() {
  local pattern="$1" why="$2"
  local hits
  hits=$(grep -E -- "$pattern" <<< "$FILES" || true)
  if [ -n "$hits" ]; then
    echo "✗ tarball contains $why:" >&2
    sed 's/^/    /' <<< "$hits" >&2
    failures=$((failures + 1))
  else
    echo "✓ no $why"
  fi
}

echo "$(wc -l <<< "$FILES" | tr -d ' ') files in the tarball"
echo

# Required — a consumer cannot build without these.
require "package.json"
require "app.plugin.js"
require "LICENSE"
require "README.md"
require "lib/index.js"
require "lib/index.d.ts"
require "src/index.ts"
require "android/build.gradle"
require "android/src/main/AndroidManifest.xml"
require "plugin/build/index.js"
if [ "$PACKAGE_DIR" = "attest" ]; then
  require "TrustPinReactNativeAttest.podspec"
  # React Native's SwiftPM mode (0.88+) builds the package from this manifest.
  require "Package.swift"
  # Codegen reads the spec source from the installed package at build time.
  require "src/NativeTrustPinReactNativeAttest.ts"
  require "android/src/main/kotlin/cloud/trustpin/reactnative/attest/TrustPinReactNativeAttestModule.kt"
  require "android/src/main/kotlin/cloud/trustpin/reactnative/attest/TrustPinReactNativeAttest.kt"
  require "ios/TrustPinReactNativeAttest.swift"
  require "ios/TrustPinReactNativeAttestModule.mm"
  require "ios/TrustPinAttestBridge.swift"
else
  require "TrustPinReactNative.podspec"
  # React Native's SwiftPM mode (0.88+) builds the package from this manifest.
  require "Package.swift"
  # The podspec loads it; apps call trustpin_post_install from their Podfile.
  require "scripts/trustpin_pods.rb"
  # Codegen reads the spec source from the installed package at build time.
  require "src/NativeTrustPinReactNative.ts"
  require "android/src/main/kotlin/cloud/trustpin/reactnative/TrustPinReactNativeModule.kt"
  require "android/src/main/kotlin/cloud/trustpin/reactnative/TrustPinReactNative.kt"
  require "ios/TrustPinReactNative.swift"
  require "ios/TrustPinReactNativeModule.mm"
  require "ios/TrustPinURLRequestHandler.mm"
  require "ios/TrustPinSessionCoordinator.swift"
fi

echo

# Forbidden — build output, test scaffolding, and anything project-specific.
forbid '^example' "example apps"
# The attestation package is published on its own, from attest/.
forbid '^attest/' "the attestation package"
forbid '__tests__' "JavaScript tests"
forbid '^android/src/test' "Kotlin tests"
# plugin/build is the compiled config plugin and belongs in the tarball; the
# native build directories are Gradle and Xcode output and do not.
forbid '^(android|ios)/build/' "native build output"
forbid '\.gradle/' "Gradle caches"
forbid 'local\.properties' "local Android SDK paths"
forbid '\.(keystore|jks|p12|mobileprovision)$' "signing material"
forbid '(^|/)TrustPin-Info\.plist$' "iOS credentials"
forbid '(^|/)trustpin\.json$' "Android credentials"
forbid 'node_modules' "vendored dependencies"
# Only the Podfile helper ships from scripts/; the rest are repository checks.
forbid '^scripts/.*\.(sh|js)$|^scripts/fixtures/' "repository scripts"
forbid '(^|/)(Package\.resolved|\.build/|\.swiftpm/)' "SwiftPM build state"
forbid '\.gitkeep$' "placeholder files"

echo
if [ "$failures" -gt 0 ]; then
  echo "$failures packaging problem(s) found" >&2
  exit 1
fi
echo "tarball contents look correct"
