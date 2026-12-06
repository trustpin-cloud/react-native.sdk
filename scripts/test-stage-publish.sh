#!/usr/bin/env bash
# Self-test of scripts/stage-publish.sh with a stub npm (no network, no npm
# account): published, already staged, staged now, and other failures.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$ROOT/scripts/stage-publish.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# The stub's behaviour comes from STUB_VIEW (0 = version exists) and
# STUB_STAGE (ok | conflict | auth); it records each call in $TMP/calls.
cat > "$TMP/npm" <<'STUB'
#!/usr/bin/env bash
echo "$*" >> "$STUB_CALLS"
case "$1" in
    view) exit "${STUB_VIEW:-1}" ;;
    stage)
        case "${STUB_STAGE:-ok}" in
            ok) echo "npm notice Staging to https://registry.npmjs.org/"; exit 0 ;;
            conflict) echo 'npm error code E409'; echo 'npm error 409 Conflict - Cannot stage previously published version "8.0.0".'; exit 1 ;;
            auth) echo 'npm error code E401'; echo 'npm error Unable to authenticate'; exit 1 ;;
        esac ;;
esac
exit 2
STUB
chmod +x "$TMP/npm"

failures=0
run() {  # run <name> <expected exit> <must-contain> <view> <stage>
    local name="$1" want="$2" needle="$3" out code=0
    : > "$TMP/calls"
    out="$(NPM_BIN="$TMP/npm" STUB_CALLS="$TMP/calls" STUB_VIEW="$4" STUB_STAGE="$5" \
        "$SCRIPT" "$TMP" "@trustpin/example" "8.0.0" 2>&1)" || code=$?
    if [[ "$code" != "$want" || "$out" != *"$needle"* ]]; then
        echo "FAIL  $name: exit $code (want $want)"; printf '%s\n' "$out"; failures=$((failures + 1)); return
    fi
    echo "pass  $name"
}

run "already published: skipped"   0 "already published on npm"   0 ok
grep -q '^stage' "$TMP/calls" && { echo "FAIL  already published: npm stage was called"; failures=$((failures + 1)); }
run "already staged (409): notice" 0 "already staged"             1 conflict
run "staged now"                   0 "is staged."                  1 ok
run "other failure fails closed"   1 "staging @trustpin/example@8.0.0 failed" 1 auth

if (( failures > 0 )); then
    echo "❌ $failures stage-publish self-test case(s) failed"
    exit 1
fi
echo "✅ stage-publish.sh self-test passed"
