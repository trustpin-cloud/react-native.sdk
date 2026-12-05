#!/usr/bin/env bash
# Installs a built example app on an iOS Simulator, launches it, and asserts
# it is still running a few seconds later.
#
# Compiling is not enough: an app whose TrustPin frameworks are linked but not
# embedded (a Podfile without trustpin_post_install) builds fine and is killed
# by dyld at launch. A Release build carries its JavaScript bundle, so a fatal
# JavaScript error at startup also ends the process and fails this check.
#
# Usage:
#   scripts/ios-launch-check.sh <path/to/App.app> [simulator-udid]
#
# Without a UDID, the first available iPhone simulator is used (and booted if
# needed). The simulator is left as found: booted here means shut down after.
set -euo pipefail

APP="${1:?usage: $0 <path/to/App.app> [simulator-udid]}"
UDID="${2:-}"
SETTLE_SECONDS="${SETTLE_SECONDS:-15}"

[ -d "$APP" ] || { echo "✗ no app bundle at $APP" >&2; exit 1; }
BUNDLE_ID=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Info.plist")
EXECUTABLE=$(/usr/libexec/PlistBuddy -c 'Print CFBundleExecutable' "$APP/Info.plist")

if [ ! -f "$APP/main.jsbundle" ]; then
  echo "✗ $APP has no main.jsbundle: build the Release configuration" >&2
  exit 1
fi

if [ -z "$UDID" ]; then
  UDID=$(xcrun simctl list devices available \
    | grep -oE 'iPhone[^(]*\([0-9A-F-]{36}\)' \
    | grep -oE '[0-9A-F-]{36}' | head -1)
  [ -n "$UDID" ] || { echo "✗ no available iPhone simulator" >&2; exit 1; }
fi

booted_here=0
if ! xcrun simctl list devices | grep -q "$UDID) (Booted)"; then
  xcrun simctl boot "$UDID"
  booted_here=1
fi
cleanup() {
  xcrun simctl terminate "$UDID" "$BUNDLE_ID" >/dev/null 2>&1 || true
  if [ "$booted_here" = 1 ]; then xcrun simctl shutdown "$UDID" >/dev/null 2>&1 || true; fi
}
trap cleanup EXIT
xcrun simctl bootstatus "$UDID" >/dev/null

echo "→ installing $BUNDLE_ID on $UDID"
xcrun simctl install "$UDID" "$APP"
started=$(date '+%Y-%m-%d %H:%M:%S')
# A process killed by dyld right away can make `simctl launch` itself fail;
# the check below reports it like any other early exit.
xcrun simctl launch "$UDID" "$BUNDLE_ID" || true
sleep "$SETTLE_SECONDS"

# launchctl lists the app's job with its PID while it runs, "-" once it died.
pid=$(xcrun simctl spawn "$UDID" launchctl list \
  | awk -v id="UIKitApplication:${BUNDLE_ID}[" 'index($3, id) == 1 { print $1 }' | head -1)

if [ -n "$pid" ] && [ "$pid" != "-" ]; then
  echo "✓ $BUNDLE_ID still running after ${SETTLE_SECONDS}s (pid $pid)"
  exit 0
fi

echo "✗ $BUNDLE_ID is not running ${SETTLE_SECONDS}s after launch" >&2
# The exit reason (for a missing framework: OS_REASON_DYLD, Library not loaded).
xcrun simctl spawn "$UDID" log show --style compact --start "$started" \
  --predicate "(process == \"launchd_sim\" AND eventMessage CONTAINS \"exit reason\") OR (process == \"${EXECUTABLE}\" AND messageType == fault)" \
  2>/dev/null | grep -F -e "UIKitApplication:${BUNDLE_ID}[" -e "${EXECUTABLE}[" | tail -5 >&2 || true
exit 1
