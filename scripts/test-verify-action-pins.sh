#!/usr/bin/env bash
#
# Offline self-test of scripts/verify-action-pins.sh against the fixture workflows in
# scripts/fixtures/verify-action-pins/. Both lookups are stubs (stub-ls-remote.sh and
# stub-curl.sh), so the test makes no network connection. Runs on every pull request
# (ci.yml) and before the online check of the weekly workflow.
#
#   lightweight           lightweight tag = pin; subpath action, duplicate pin, local uses,
#                         `uses:` text in run strings, block scalars and comments, .yaml → 0
#   annotated             annotated tag, peeled commit = pin (both sources)          → 0
#   annotated-tag-object  pin is the tag object, not its commit                      → 1
#   mismatch              both sources resolve the tag to another commit             → 1
#   disagree              git ls-remote and the REST API name different commits      → 1
#   missing-tag           no such tag                                                → 1
#   lookup-failure        git ls-remote fails                                        → 1
#   api-failure           the REST API call fails                                    → 1
#   api-garbage           the REST API answers without a commit                      → 1
#   timeout, api-timeout  a lookup hangs past VERIFY_ACTION_PINS_TIMEOUT             → 1
#   unreadable            uses values that are not pins (each line named)            → 1
#   unread-key            `uses` keys in other YAML forms (each line named)          → 1
#   scalar-escape         a `uses` key right after a block scalar (each line named)  → 1
#   no-external           nothing to verify                                          → 1
#   empty                 no workflow file                                           → 1
#   yaml: <form>          generated fixtures with a good pin and a `uses` the line check misses
#                         (escaped, quoted, block-scalar or alias key, a fake block-scalar
#                         header in a quoted scalar, CR / NEL / LS / PS, a second document,
#                         `Uses` / `uſes`, a reusable workflow) or a pin YAML does not read
#                         as one                                → 1, named by the YAML cross-check
#                         a duplicate, merged or alias-merged `uses` key, an escaped RUBYOPT key,
#                         an alias bomb                                             → 1
#   steering env line     an env key VERIFY_ACTION_PINS_RUBY (line named)            → 1
#   steering comment      a comment naming RUBYOPT                                   → 0
#   C locale              LC_ALL=C LANG=C                                            → 0
#   missing ruby          no interpreter for the YAML cross-check                    → 1
#   silent / wrong-count  a ruby stand-in exits 0 without the exact report line      → 1
#   hostile ruby env      RUBYOPT/RUBYLIB/GEM_PATH/GEM_HOME set; a ruby that runs only
#                         with --disable-gems and none of them                       → 0
#   --offline             form check and YAML cross-check only; the stubs refuse any call → 0 / 1
#   repository            this repository's own workflows pass the offline guard     → 0
#
# Written for bash 3.2 (the macOS system bash).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$ROOT/scripts/verify-action-pins.sh"
FIXTURES="$ROOT/scripts/fixtures/verify-action-pins"
export VERIFY_ACTION_PINS_LS_REMOTE="$FIXTURES/stub-ls-remote.sh"
export VERIFY_ACTION_PINS_CURL="$FIXTURES/stub-curl.sh"
unset GH_TOKEN
EMPTY="$(mktemp -d)"
EV="$(mktemp -d)"
trap 'rm -rf "$EMPTY" "$EV"' EXIT

failures=0
expect() {  # expect <name> <expected exit> <must-contain or ""> -- <script args...>
  local name="$1" want="$2" needle="$3"; shift 4
  local out code=0
  out="$("$SCRIPT" "$@" 2>&1)" || code=$?
  if [[ "$code" != "$want" ]]; then
    echo "FAIL  $name: exit $code, expected $want"; printf '%s\n' "$out"; failures=$((failures + 1)); return
  fi
  if [[ -n "$needle" && "$out" != *"$needle"* ]]; then
    echo "FAIL  $name: output does not mention: $needle"; printf '%s\n' "$out"; failures=$((failures + 1)); return
  fi
  echo "pass  $name"
}
# only_lines <name> <fixture> <line...>: the line check names exactly these lines of ci.yml (the
# YAML cross-check names the file, without a line).
only_lines() {
  local name="$1" fixture="$2" out named want; shift 2
  out="$("$SCRIPT" "$FIXTURES/$fixture" 2>&1 || true)"
  named="$(printf '%s\n' "$out" | grep -o "$fixture/ci.yml:[0-9]*:" | sed 's/.*ci.yml:\([0-9]*\):/\1/' | sort -n | tr '\n' ' ')"
  want="$(printf '%s\n' "$@" | sort -n | tr '\n' ' ')"
  if [[ "$named" == "$want" ]]; then
    echo "pass  $name"
  else
    echo "FAIL  $name: lines named: $named, expected: $want"; failures=$((failures + 1))
  fi
}
P1=1111111111111111111111111111111111111111
A="$P1"

expect "lightweight"          0 "2 distinct pin(s) verified"                          -- "$FIXTURES/lightweight"
expect "annotated"            0 "1 distinct pin(s) verified"                          -- "$FIXTURES/annotated"
expect "annotated-tag-object" 1 "example/annotated@aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa # v2.0.0: pin differs" -- "$FIXTURES/annotated-tag-object"
expect "mismatch"             1 "example/mismatch@$P1 # v3.0.0: pin differs"          -- "$FIXTURES/mismatch"
expect "disagree"             1 "example/disagree@$P1 # v1.0.0: sources disagree"     -- "$FIXTURES/disagree"
expect "missing-tag"          1 "example/missing@$P1 # v9.9.9: tag v9.9.9 not found"  -- "$FIXTURES/missing-tag"
expect "lookup-failure"       1 "example/failing@$P1 # v1.0.0: git ls-remote"         -- "$FIXTURES/lookup-failure"
expect "api-failure"          1 "example/apifail@$P1 # v1.0.0: GitHub API failed"     -- "$FIXTURES/api-failure"
expect "api-garbage"          1 "example/apigarbage@$P1 # v1.0.0: GitHub API failed"  -- "$FIXTURES/api-garbage"
export VERIFY_ACTION_PINS_TIMEOUT=2
expect "timeout"              1 "example/slow@$P1 # v1.0.0: git ls-remote"            -- "$FIXTURES/timeout"
expect "timeout names it"     1 "timed out after 2s"                                  -- "$FIXTURES/timeout"
expect "api-timeout"          1 "example/apislow@$P1 # v1.0.0: GitHub API failed"     -- "$FIXTURES/api-timeout"
unset VERIFY_ACTION_PINS_TIMEOUT
for line in 9 10 11 12 13 14 15 16 17; do
  expect "unreadable line $line"     1 "unreadable/ci.yml:$line:"   -- "$FIXTURES/unreadable"
done
for line in 10 11 12 13 15 16 17 18 20 22 24; do
  expect "unread-key line $line"     1 "unread-key/ci.yml:$line:"   -- "$FIXTURES/unread-key"
done
only_lines "unread-key: comment not flagged" unread-key 10 11 12 13 15 16 17 18 20 22 24
for line in 12 14 16; do
  expect "scalar-escape line $line"  1 "scalar-escape/ci.yml:$line:" -- "$FIXTURES/scalar-escape"
done
only_lines "scalar-escape: nothing else" scalar-escape 12 14 16
for line in 10 11 14 17 18 19 20; do
  expect "evasion line $line"        1 "evasion/ci.yml:$line:"       -- "$FIXTURES/evasion"
done
only_lines "evasion: nothing else" evasion 10 11 14 17 18 19 20
# YAML cross-check: `uses` keys, values and line breaks a line reader misses. Each fixture also
# holds a good pin, so each must fail and name the cross-check's finding.
C=cccccccccccccccccccccccccccccccccccccccc
evasion() {  # evasion <name> <printf format of the lines after the header>; prints the directory
  local dir="$EV/$1"
  mkdir -p "$dir"
  { printf 'name: %s\non: push\njobs:\n  build:\n    runs-on: ubuntu-latest\n    steps:\n      - uses: example/lightweight@%s # v1.0.0\n' "$1" "$A"
    # shellcheck disable=SC2059
    printf -- "$2"; } > "$dir/ci.yml"
  printf '%s' "$dir"
}
yaml_case() {  # yaml_case <name> <finding> <printf format>
  expect "yaml: $1" 1 "$2" -- "$(evasion "$1" "$3")"
}
yaml_case escaped-key       "YAML reads a uses value"   '      - [ "\\x75ses": example/evil@main ]\n'
yaml_case quoted-key        "YAML reads a uses value"   "      - [ 'uses': example/evil@main ]\n"
yaml_case block-scalar-key  "YAML reads a uses value"   '      - ? |-\n          uses\n        : example/evil@main\n'
yaml_case alias-key         "YAML reads a uses value"   '      - name: &k uses\n      - [ *k : example/evil@main ]\n'
yaml_case fake-block-header "YAML reads a uses value"   '      - name: "a quoted scalar\n    x: |\n        "\n        uses: example/evil@main\n'
yaml_case cr                "holds a CR, NEL"           '      - run: echo\r        uses: example/evil@main\n'
yaml_case nel               "holds a CR, NEL"           '      - run: echo\xc2\x85        uses: example/evil@main\n'
yaml_case ls                "holds a CR, NEL"           '      - run: echo\xe2\x80\xa8        uses: example/evil@main\n'
yaml_case ps                "holds a CR, NEL"           '      - run: echo\xe2\x80\xa9        uses: example/evil@main\n'
yaml_case crlf              "holds a CR, NEL"           '      - run: echo\r\n'
yaml_case multi-document    "2 YAML documents"          '---\njobs:\n  other:\n    steps:\n      - [ "\\x75ses": example/evil@main ]\n'
yaml_case case-upper        "YAML reads a uses value"   '      - Uses: example/evil@main\n'
yaml_case case-fold         "YAML reads a uses value"   '      - u\xc5\xbfes: example/evil@main\n'
yaml_case reusable-workflow "YAML reads a uses value"   '  call: { U\xc5\xbfES: example/evil/.github/workflows/x.yml@main }\n'
yaml_case line-only-pin     "YAML does not read as one" '      - name: "a quoted scalar\n          uses: example/annotated@'"$C"' # v2.0.0\n          "\n'
# An alias bomb (about 10^7 nodes once expanded): refused from the parse tree, before it is
# loaded, hashed or printed, so it cannot hold the run until the job timeout or run out of memory.
bomb='      - name: &a [x,x,x,x,x,x,x,x,x,x]\n' prev=a
for l in b c d e f g; do
  bomb+="      - name: &$l [*$prev,*$prev,*$prev,*$prev,*$prev,*$prev,*$prev,*$prev,*$prev,*$prev]\n" prev=$l
done
yaml_case alias-bomb        "nodes once aliases are expanded" "$bomb      - uses: *$prev\n"
# The YAML cross-check reads its program as UTF-8 whatever the locale (CI runners, cron, env -i).
LC_ALL=C LANG=C \
expect "C locale"           0 "2 distinct pin(s) verified" -- "$FIXTURES/lightweight"
VERIFY_ACTION_PINS_RUBY=/nonexistent/ruby \
expect "missing ruby"       1 "/nonexistent/ruby not found"                             -- "$FIXTURES/lightweight"
# Exit 0 is not enough: a stand-in that prints nothing (or anything but the count) fails.
VERIFY_ACTION_PINS_RUBY=true \
expect "silent ruby stand-in" 1 "YAML cross-check failed (exit 0)" -- "$FIXTURES/lightweight"
# A value the loaded tree drops: a duplicate key, a merged key overridden, a key merged through
# an alias. At most one `uses` key per mapping.
yaml_case duplicate-key     "2 uses keys in one mapping" '      - "u\\x73es": example/evil@main\n        uses: ./x\n'
yaml_case merge-override    "2 uses keys in one mapping" '      - <<: {"u\\x73es": example/evil@main}\n        uses: ./x\n'
yaml_case merge-alias       "2 uses keys in one mapping" '      - name: &m {"u\\x73es": example/evil@main}\n      - <<: *m\n        uses: ./x\n'
# A workflow never names what steers its own pin check, in any YAML spelling.
yaml_case steering-escaped  "which steers the pin check" '        env:\n          "RUBY\\x4fPT": x\n'
# The line check refuses a workflow line that sets or mentions VERIFY_ACTION_PINS_*, RUBYOPT,
# RUBYLIB, GEM_PATH or GEM_HOME (an `env:` key anywhere); a comment may name one.
steer_line="$(evasion steering-line '        env:\n          VERIFY_ACTION_PINS_RUBY: "true"\n')"
expect "steering env line"  1 "steering-line/ci.yml:9: sets or mentions VERIFY_ACTION_PINS_, RUBYOPT, RUBYLIB, GEM_PATH or GEM_HOME, which steer the pin check" -- "$steer_line"
steer_comment="$(evasion steering-comment '        # RUBYOPT\n')"
expect "steering comment"   0 "1 distinct pin(s) verified" -- "$steer_comment"
# The exact report line with the number of files is required: another count fails.
REAL_RUBY="$(command -v ruby)"
printf '#!/bin/sh\necho "YAML cross-check: ok 99"\n' > "$EV/count-ruby"
# Runs the real ruby only with --disable-gems and none of the variables that steer it.
cat > "$EV/strict-ruby" <<EOF
#!/bin/sh
[ "\$1" = --disable-gems ] || { echo "strict-ruby: called without --disable-gems" >&2; exit 3; }
if env | grep -qE '^(RUBYOPT|RUBYLIB|GEM_PATH|GEM_HOME)='; then echo "strict-ruby: steering variable set" >&2; exit 3; fi
exec "$REAL_RUBY" "\$@"
EOF
chmod +x "$EV/count-ruby" "$EV/strict-ruby"
VERIFY_ACTION_PINS_RUBY="$EV/count-ruby" \
expect "wrong-count ruby stand-in" 1 "YAML cross-check failed (exit 0)" -- "$FIXTURES/lightweight"
VERIFY_ACTION_PINS_RUBY="$EV/strict-ruby" RUBYOPT=-r/nonexistent/x RUBYLIB=/nonexistent GEM_PATH=/nonexistent GEM_HOME=/nonexistent \
expect "hostile ruby env"   0 "2 distinct pin(s) verified" -- "$FIXTURES/lightweight"

# GH_TOKEN reaches curl through a file, never its command line (visible to every process).
GH_TOKEN=test-token-not-a-secret STUB_FORBID_TOKEN_ARG=1 \
expect "token not on the command line" 0 "2 distinct pin(s) verified"    -- "$FIXTURES/lightweight"
expect "no-external"          1 "no external uses"                                    -- "$FIXTURES/no-external"
expect "empty"                1 "no workflow file"                                    -- "$EMPTY"
export VERIFY_ACTION_PINS_TIMEOUT=abc
expect "bad timeout"          1 "VERIFY_ACTION_PINS_TIMEOUT"                          -- "$FIXTURES/lightweight"
unset VERIFY_ACTION_PINS_TIMEOUT
export STUB_FORBID_NETWORK=1
expect "offline: good pins"   0 "offline"                                             -- --offline "$FIXTURES/lightweight"
expect "offline: no lookup on a moved tag" 0 "offline"                                -- --offline "$FIXTURES/mismatch"
expect "offline: bad form"    1 "unread-key/ci.yml:10:"                               -- --offline "$FIXTURES/unread-key"
expect "offline: unreadable"  1 "unreadable/ci.yml:9:"                                -- --offline "$FIXTURES/unreadable"
# The offline guard (pull requests) runs the same YAML cross-check.
expect "offline: yaml escaped-key"    1 "YAML reads a uses value"  -- --offline "$EV/escaped-key"
expect "offline: yaml multi-document" 1 "2 YAML documents"         -- --offline "$EV/multi-document"
expect "offline: yaml case-fold"      1 "YAML reads a uses value"  -- --offline "$EV/case-fold"
VERIFY_ACTION_PINS_RUBY=/nonexistent/ruby \
expect "offline: missing ruby"        1 "/nonexistent/ruby not found" -- --offline "$FIXTURES/lightweight"
expect "repository workflows" 0 "offline"                                             -- --offline "$ROOT/.github/workflows"
unset STUB_FORBID_NETWORK

if (( failures > 0 )); then
  echo "❌ $failures self-test case(s) failed"
  exit 1
fi
echo "✅ verify-action-pins.sh self-test passed"
