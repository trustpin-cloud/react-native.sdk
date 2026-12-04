#!/usr/bin/env bash
#
# Stand-in for `curl` against the GitHub REST API, used by
# scripts/test-verify-action-pins.sh through VERIFY_ACTION_PINS_CURL. Prints canned
# JSON for the fixture repositories; makes no network connection. The URL is the
# last argument; a failure mimics `curl -f` (exit 22).
set -euo pipefail

if [[ -n "${STUB_FORBID_NETWORK:-}" ]]; then
  echo "stub-curl: called in offline mode" >&2
  exit 3
fi

url="${*: -1}"
if [[ -n "${STUB_FORBID_TOKEN_ARG:-}" ]]; then
  case " $* " in
    *"$GH_TOKEN"*) echo "stub-curl: GH_TOKEN on the command line" >&2; exit 4 ;;
  esac
  # The header file named by -H @<file> must carry it.
  hdr="$(printf '%s\n' "$@" | sed -n 's/^@//p' | head -n 1)"
  [[ -n "$hdr" ]] && grep -q "Authorization: Bearer $GH_TOKEN" "$hdr" \
    || { echo "stub-curl: no Authorization header file" >&2; exit 4; }
fi
# The script must fail on HTTP errors and bound each request.
case " $* " in
  *" -f"*" --max-time "*) ;;
  *) echo "stub-curl: expected -f... and --max-time, got: $*" >&2; exit 2 ;;
esac

COMMIT_A=1111111111111111111111111111111111111111
COMMIT_B=2222222222222222222222222222222222222222
COMMIT_C=cccccccccccccccccccccccccccccccccccccccc
TAG_OBJECT=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
API=https://api.github.com/repos

ref() { printf '{"ref":"refs/tags/%s","object":{"type":"%s","sha":"%s"}}\n' "$1" "$2" "$3"; }

case "$url" in
  "$API/example/lightweight/git/ref/tags/v1.0.0") ref v1.0.0 commit "$COMMIT_A" ;;
  "$API/example/subpath/git/ref/tags/v1.1.0")     ref v1.1.0 commit "$COMMIT_A" ;;
  "$API/example/annotated/git/ref/tags/v2.0.0")   ref v2.0.0 tag "$TAG_OBJECT" ;;
  "$API/example/annotated/git/tags/$TAG_OBJECT")
    printf '{"tag":"v2.0.0","sha":"%s","object":{"type":"commit","sha":"%s"}}\n' "$TAG_OBJECT" "$COMMIT_C" ;;
  "$API/example/mismatch/git/ref/tags/v3.0.0")    ref v3.0.0 commit "$COMMIT_B" ;;
  "$API/example/disagree/git/ref/tags/v1.0.0")    ref v1.0.0 commit "$COMMIT_B" ;;
  "$API/example/missing/git/ref/tags/v9.9.9"|\
  "$API/example/apifail/git/ref/tags/v1.0.0")
    echo "curl: (22) The requested URL returned error: 404" >&2
    exit 22 ;;
  "$API/example/apigarbage/git/ref/tags/v1.0.0")  echo '<html>rate limited</html>' ;;
  "$API/example/apislow/git/ref/tags/v1.0.0")
    sleep 30
    ref v1.0.0 commit "$COMMIT_A" ;;
  *)
    echo "stub-curl: no canned answer for $url" >&2
    exit 2 ;;
esac
