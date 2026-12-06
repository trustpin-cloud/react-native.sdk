#!/usr/bin/env bash
# Stage one package of this repository for publication, safely repeatable.
#
# Usage: scripts/stage-publish.sh <package-dir> <package-name> <version>
#
# A release run can stop half-way (one package staged, the other failed), and
# npm refuses to stage a version again. So that a re-run finishes the release
# instead of failing on the part that already worked:
#   - the version is already published on npm   -> notice, nothing to do;
#   - npm answers that the version is already staged (409)
#                                                 -> notice: approve the staged copy;
#   - staged now                                  -> done;
#   - any other failure                           -> exit 1 (fails closed).
# NPM_BIN overrides the npm command (the self-test uses a stub).
set -euo pipefail

dir="$1"; name="$2"; version="$3"
npm="${NPM_BIN:-npm}"

if "$npm" view "${name}@${version}" version >/dev/null 2>&1; then
    echo "::notice::${name}@${version} is already published on npm; nothing to stage."
    exit 0
fi

log="$(mktemp)"
trap 'rm -f "$log"' EXIT
set +e
(cd "$dir" && "$npm" stage publish --provenance --access public) 2>&1 | tee "$log"
status=${PIPESTATUS[0]}
set -e

if (( status == 0 )); then
    echo "::notice::${name}@${version} is staged."
    exit 0
fi
if grep -qE 'Cannot stage previously published version|E409|409 Conflict' "$log"; then
    echo "::notice::${name}@${version} is already staged (an earlier run staged it). Review and approve it: npm stage list ${name} → npm stage view <id> → npm stage approve <id>."
    exit 0
fi
echo "::error::staging ${name}@${version} failed (exit ${status})."
exit "$status"
