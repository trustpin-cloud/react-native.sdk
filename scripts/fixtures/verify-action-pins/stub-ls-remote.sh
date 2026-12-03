#!/usr/bin/env bash
#
# Stand-in for `git ls-remote`, used by scripts/test-verify-action-pins.sh through
# VERIFY_ACTION_PINS_LS_REMOTE. Prints canned output for the fixture repositories;
# makes no network connection. Called as: stub <url> refs/tags/<tag> 'refs/tags/<tag>^{}'.
set -euo pipefail

if [[ -n "${STUB_FORBID_NETWORK:-}" ]]; then
  echo "stub-ls-remote: called in offline mode" >&2
  exit 3
fi

url="$1" ref="$2" peeled="$3"
# The script must ask for the tag and its peeled commit.
if [[ "$peeled" != "$ref^{}" ]]; then
  echo "stub-ls-remote: expected '$ref^{}' as the third argument, got '$peeled'" >&2
  exit 2
fi

COMMIT_A=1111111111111111111111111111111111111111
COMMIT_B=2222222222222222222222222222222222222222
COMMIT_C=cccccccccccccccccccccccccccccccccccccccc
TAG_OBJECT=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
tab=$'\t'

case "$url $ref" in
  "https://github.com/example/lightweight refs/tags/v1.0.0"|\
  "https://github.com/example/disagree refs/tags/v1.0.0"|\
  "https://github.com/example/apifail refs/tags/v1.0.0"|\
  "https://github.com/example/apigarbage refs/tags/v1.0.0"|\
  "https://github.com/example/apislow refs/tags/v1.0.0")
    echo "$COMMIT_A${tab}refs/tags/v1.0.0" ;;
  # An action in a subfolder: the lookup goes to the repository (first two components).
  "https://github.com/example/subpath refs/tags/v1.1.0")
    echo "$COMMIT_A${tab}refs/tags/v1.1.0" ;;
  # Annotated tag: the tag object, then the peeled commit.
  "https://github.com/example/annotated refs/tags/v2.0.0")
    echo "$TAG_OBJECT${tab}refs/tags/v2.0.0"
    echo "$COMMIT_C${tab}refs/tags/v2.0.0^{}" ;;
  "https://github.com/example/mismatch refs/tags/v3.0.0")
    echo "$COMMIT_B${tab}refs/tags/v3.0.0" ;;
  # No such tag: ls-remote prints nothing and exits 0.
  "https://github.com/example/missing refs/tags/v9.9.9")
    : ;;
  "https://github.com/example/failing refs/tags/v1.0.0")
    echo "fatal: unable to access '$url/': Could not resolve host: github.com" >&2
    exit 128 ;;
  "https://github.com/example/slow refs/tags/v1.0.0")
    sleep 30
    echo "$COMMIT_A${tab}refs/tags/v1.0.0" ;;
  *)
    echo "stub-ls-remote: no canned answer for $url $ref" >&2
    exit 2 ;;
esac
