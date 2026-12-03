#!/usr/bin/env bash
#
# GitHub Actions pin check (plan AM-227, the scheme of the two TrustPin native SDKs).
#
#   scripts/verify-action-pins.sh [--offline] [WORKFLOW_DIR]    (default: .github/workflows)
#
# Form (always, before any network call). Every `uses:` that does not start with `./` must read
#   owner/repo[/path]@<40 lowercase hex> # vX.Y.Z
# A `uses` key written in any other YAML form (flow mapping, quoted or escaped key, space before
# the colon, behind a tag or an anchor, explicit `? uses` key, alias key) is refused whole: fail
# closed. Comment lines and the content of `|` / `>` block scalars (`run:` scripts) are not keys.
# A line that is not a comment and sets or mentions VERIFY_ACTION_PINS_*, RUBYOPT, RUBYLIB,
# GEM_PATH or GEM_HOME fails too: a workflow cannot weaken its own pin check.
# Then, still before any network call and in both modes, a YAML cross-check (Ruby's stdlib Psych;
# see where it is defined below) parses every file and requires the `uses` values YAML reads to
# be local or exactly the pins the line check accepted in that file. Missing ruby fails the run.
#
# --offline: the form check only, no network. Pull-request CI runs this (ci.yml) and
# scripts/test-verify-action-pins.sh; it never runs the online lookup.
#
# Online (default): each distinct (repo, SHA, tag) must be the commit that tag resolves to on
# https://github.com/<owner>/<repo> (the first two components of the action path), read twice:
#   1. git ls-remote <url> refs/tags/<tag> 'refs/tags/<tag>^{}'  (the peeled line when present);
#   2. the GitHub REST API through curl + jq: /git/ref/tags/<tag>, an annotated tag peeled
#      through /git/tags/<sha>.
# Both must name the same commit, and it must be the pinned SHA. Comparing with the tag's commit
# also rejects a commit that exists only in a fork (GitHub serves fork commits under the
# parent's name). Any error, timeout, empty answer, disagreement, or a scan that finds no external
# reference exits 1. No retry, no cache, no skip. Runs first in release.yml and deploy-docs.yml
# (publishing depends on it) and weekly in verify-action-pins.yml.
#
# Obtaining a pin:
#   1. On the action's official repository (never a fork, never a SHA copied from elsewhere),
#      take the release tag vX.Y.Z whose commit is the commit the major tag (vX) points to today.
#   2. git ls-remote https://github.com/<owner>/<repo> refs/tags/vX.Y.Z 'refs/tags/vX.Y.Z^{}'
#      The commit is the `^{}` line when present (annotated tag), else the single line.
#   3. Write `uses: <owner>/<repo>@<commit> # vX.Y.Z` and run this script.
#
# Environment:
#   GH_TOKEN                      optional; sent only to api.github.com, to raise the rate limit.
#   VERIFY_ACTION_PINS_TIMEOUT    seconds per lookup (default 60), enforced here (no `timeout`
#                                 on macOS).
#   VERIFY_ACTION_PINS_LS_REMOTE  lookup command (default `git ls-remote`); the self-test stubs it.
#   VERIFY_ACTION_PINS_CURL       HTTP command (default `curl`); the self-test stubs it.
#   VERIFY_ACTION_PINS_RUBY       YAML cross-check interpreter (default `ruby`); the self-test
#                                 points it at a missing path.
#
# Written for bash 3.2 (the macOS system bash): no associative arrays, no mapfile.
set -euo pipefail

offline=0
if [[ "${1:-}" == --offline ]]; then offline=1; shift; fi
if [[ $# -gt 1 ]]; then
  echo "usage: $0 [--offline] [WORKFLOW_DIR]" >&2
  exit 1
fi
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIR="${1:-$ROOT/.github/workflows}"
TIMEOUT="${VERIFY_ACTION_PINS_TIMEOUT:-60}"
read -r -a LS_REMOTE <<< "${VERIFY_ACTION_PINS_LS_REMOTE:-git ls-remote}"
read -r -a CURL <<< "${VERIFY_ACTION_PINS_CURL:-curl}"
# A lookup must never wait for credentials (a missing repository asks for them).
export GIT_TERMINAL_PROMPT=0 GIT_ASKPASS=/bin/false SSH_ASKPASS=/bin/false

if [[ ! -d "$DIR" ]]; then
  echo "verify-action-pins: ERROR: workflow directory not found: $DIR" >&2
  exit 1
fi
if ! [[ "$TIMEOUT" =~ ^[1-9][0-9]*$ ]]; then
  echo "verify-action-pins: ERROR: VERIFY_ACTION_PINS_TIMEOUT must be a positive number of seconds" >&2
  exit 1
fi

errors=0
err() { echo "verify-action-pins: ERROR: $*" >&2; errors=$((errors + 1)); }

files=()
while IFS= read -r -d '' f; do files+=("$f"); done \
  < <(find "$DIR" -maxdepth 1 -type f \( -name '*.yml' -o -name '*.yaml' \) -print0 | sort -z)
if [[ ${#files[@]} -eq 0 ]]; then
  echo "verify-action-pins: ERROR: no workflow file (*.yml, *.yaml) in $DIR" >&2
  exit 1
fi
# Composite actions of this repository, when the default directory is scanned.
if [[ $# -eq 0 && -d "$ROOT/.github" ]]; then
  while IFS= read -r -d '' f; do files+=("$f"); done \
    < <(find "$ROOT/.github" -type f \( -name action.yml -o -name action.yaml \) -print0 | sort -z)
fi

uses_re='^[[:space:]]*(-[[:space:]]+)?uses:(.*)$'
pin_re='^([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)(/[A-Za-z0-9_./-]+)?@([0-9a-f]{40})[[:space:]]+#[[:space:]]+(v[0-9]+\.[0-9]+\.[0-9]+)$'
comment_re='^[[:space:]]*#'
# A workflow line (not a comment) that sets or mentions what steers this check or its
# interpreter fails, inside a `run:` script too: a workflow cannot weaken its own pin check.
steer_re='VERIFY_ACTION_PINS_|RUBYOPT|RUBYLIB|GEM_PATH|GEM_HOME'
# A `uses` key in another YAML form. Prefixes: sequence dashes, tags (!x), anchors (&x), `?`.
q="[\"']?"
u="[Uu][Ss][Ee][Ss]"    # in any letter case
pre="(([&!][^[:space:]]*|\\?|-)[[:space:]]+)*"
other_re=(
  # block key: quoted, spaced before the colon, tagged, anchored or explicit
  "^[[:space:]]*${pre}${q}${u}${q}[[:space:]]*:"
  # flow mapping entry
  "[{,][[:space:]]*${pre}${q}${u}${q}[[:space:]]*:"
  # explicit key alone on its line: `? uses`
  "^[[:space:]]*${pre}\\?[[:space:]]+${q}${u}${q}[[:space:]]*(#.*)?$"
  # any explicit key, whatever it is: `? |-` or a bare `?` spreads the key over the next lines
  "(^[[:space:]]*|[{,[][[:space:]]*)${pre}\\?([[:space:]]|$)"
  # double-quoted key with an escape (`"uses":`), block or flow
  "(^[[:space:]]*${pre}|[{,][[:space:]]*${pre})\"[^\"]*\\\\[^\"]*\"[[:space:]]*:"
  # alias used as a key (`*k :`), block or flow
  "(^[[:space:]]*${pre}|[{,][[:space:]]*${pre})\\*[^[:space:]]+[[:space:]]*:"
)
# A block scalar header without an explicit indentation digit (`run: |`, `- >-`). With a digit
# the lines that follow are scanned as keys: a false alarm at worst, never a missed key.
# No `#` before the indicator: `steps: # x: |` is a comment, not a header.
scalar_re='^([^#]*:|[[:space:]]*(-[[:space:]]+)*-)[[:space:]]+[|>][+-]?[[:space:]]*(#.*)?$'
seq_scalar_re='^[[:space:]]*(-[[:space:]]+)*-[[:space:]]+[|>]'
key_col_re='^([[:space:]]*(-[[:space:]]+)*)'
# YAML also breaks lines at CR (and, in YAML 1.1, NEL, LS, PS), which `read` does not split on.
CR=$'\r' NEL=$'\xc2\x85' LS=$'\xe2\x80\xa8' PS=$'\xe2\x80\xa9'

# YAML cross-check. A line reader cannot be complete: YAML also reads a `uses` key from escaped
# or quoted keys, explicit `?` keys (block-scalar keys too), alias keys, lines that a fake
# block-scalar header inside a multi-line quoted scalar hides, CR / NEL / LS / PS line breaks, a
# second document, or another letter case. So every file is also parsed with Ruby's stdlib YAML
# (Psych; ruby is on the ubuntu-latest and macOS runners), and the run fails closed when a file:
#   - is not UTF-8, holds a NUL, CR, NEL (U+0085), LS (U+2028) or PS (U+2029) character, does
#     not parse, or holds other than exactly one YAML document;
#   - has more than 100000 nodes once aliases are expanded (an alias bomb, refused from the
#     parse tree before it is loaded; the count is linear, each anchor sized once);
#   - has a scalar naming VERIFY_ACTION_PINS_*, RUBYOPT, RUBYLIB, GEM_PATH or GEM_HOME (an
#     escaped key the line check cannot read);
#   - has a mapping with more than one `uses` key in any letter case (a duplicate, or keys merged
#     with `<<`, through aliases, every redefinition of an anchor counted, memoised): the loaded
#     tree would keep only one of the values;
#   - has a mapping key, at any depth (jobs.<id>.uses, steps, anywhere), equal to `uses` in any
#     letter case once aliases are resolved (no Ruby class allowed), whose value is not a string
#     that is a local `./` path or exactly a pin the line check accepted in that file;
#   - has a pin the line check accepted that YAML does not read as a uses value.
# So the external uses values YAML reads equal, file by file, the pins the line check accepted.
# It runs as `ruby --disable-gems` with RUBYOPT, RUBYLIB, GEM_PATH and GEM_HOME unset (nothing
# outside the interpreter's own library steers it); the program is written with escapes only, so
# it runs under any locale (LC_ALL=C, env -i). It passes only on exit 0 and its exact report line
# `YAML cross-check: ok <number of files>`, so a stand-in that prints nothing or another count
# fails. The program is byte-identical in the six TrustPin repositories.
# Missing ruby fails the run. VERIFY_ACTION_PINS_RUBY names another interpreter (self-test).
RUBY_CMD="${VERIFY_ACTION_PINS_RUBY:-ruby}"
read -r -d '' YAML_CHECK <<'RUBY' || true
# The same program in the six TrustPin repositories (Swift, Kotlin, Flutter, React Native SDKs,
# CLI, API, console); keep them byte-identical. Psych 3.1 (the macOS system Ruby 2.6) and later.
# Run as `ruby --disable-gems -e`, RUBYOPT, RUBYLIB, GEM_PATH and GEM_HOME unset.
# ARGV: the files. stdin: "<index>\t<value>" per external uses value the line check accepted.
# Prints one "YAML cross-check: <file>: <finding>" line per finding and exits 1 on any; else
# prints exactly "YAML cross-check: ok <number of files>", which the caller requires.
require "yaml"
accepted = Hash.new { |h, k| h[k] = {} }
STDIN.read.split("\n").each do |l|
  i, v = l.split("\t", 2)
  accepted[Integer(i)][v] = true
end
LOCAL = %r{\A\./[A-Za-z0-9_./-]+\z}
# Escapes only: ruby reads -e in the locale encoding, which may not be UTF-8 (LC_ALL=C, env -i).
BREAKS = /[\r\u0085\u2028\u2029]/
# Names that steer this check or its interpreter: no workflow may set or mention them.
STEERING = /VERIFY_ACTION_PINS_|RUBYOPT|RUBYLIB|GEM_PATH|GEM_HOME/
# At most this many nodes once aliases are expanded: an alias bomb is refused from the parse
# tree, before it is loaded, hashed as a key or printed.
MAX_NODES = 100_000
# A key GitHub may read as `uses`, in any letter case (folded, and upper-cased).
uses_key = lambda do |k|
  next false unless k.is_a?(String)
  s = k.dup.force_encoding(Encoding::UTF_8)
  next false unless s.valid_encoding?
  s.downcase(:fold) == "uses" || s.upcase == "USES" || s.downcase == "uses"
end
bad = 0
ARGV.each_with_index do |file, i|
  report = lambda { |msg| puts "YAML cross-check: #{file}: #{msg}"; bad += 1 }
  begin
    src = File.binread(file).force_encoding(Encoding::UTF_8)
    if !src.valid_encoding?
      report.call("not valid UTF-8"); next
    elsif src.include?("\0")
      report.call("holds a NUL character"); next
    elsif src.match?(BREAKS)
      report.call("holds a CR, NEL (U+0085), LS (U+2028) or PS (U+2029) character: a line break to YAML, not to a line reader"); next
    end
    stream = Psych.parse_stream(src, filename: file)
    docs = stream.children.size
    if docs != 1
      report.call("#{docs} YAML documents; a workflow is exactly one"); next
    end
    # Linear: an alias counts as the size of the latest node with its anchor, computed once.
    sizes = {}
    size = lambda do |n|
      next sizes.fetch(n.anchor, 1) if n.is_a?(Psych::Nodes::Alias)
      s = 1 + n.children.to_a.sum { |c| size.call(c) }
      sizes[n.anchor] = s if n.respond_to?(:anchor) && n.anchor
      s
    end
    if (count = size.call(stream)) > MAX_NODES
      report.call("#{count} nodes once aliases are expanded, more than #{MAX_NODES}"); next
    end
    # The document as written. Every node once, aliases not followed.
    nodes = []
    pending = [stream]
    until pending.empty?
      n = pending.pop
      nodes << n
      pending.concat(n.children.to_a)
    end
    nodes.each do |n|
      next unless n.is_a?(Psych::Nodes::Scalar) && (name = n.value[STEERING])
      report.call("names #{name}, which steers the pin check; a workflow never sets or mentions it")
    end
    # A duplicate key, or a merged (`<<`) key that an explicit or earlier key overrides, holds a
    # `uses` value the loaded tree drops: at most one `uses` key per mapping, merged keys counted.
    # An alias stands for every node that ever had its anchor (a redefinition included). Each
    # mapping and each anchor is counted once (memoised), so the count is linear.
    anchors = Hash.new { |h, k| h[k] = [] }
    nodes.each { |n| anchors[n.anchor] << n if !n.is_a?(Psych::Nodes::Alias) && n.respond_to?(:anchor) && n.anchor }
    targets = lambda { |n| n.is_a?(Psych::Nodes::Alias) ? anchors.fetch(n.anchor, []) : [n] }
    kinds = {}
    kind = lambda do |n|  # [a uses key?, a merge key?]
      own = lambda { |c| c.is_a?(Psych::Nodes::Scalar) ? [uses_key.call(c.value), c.value == "<<"] : [false, false] }
      next own.call(n) unless n.is_a?(Psych::Nodes::Alias)
      kinds[n.anchor] ||= begin
        all = targets.call(n).map { |c| own.call(c) }
        [all.any?(&:first), all.any?(&:last)]
      end
    end
    counts = {}.compare_by_identity
    by_anchor = {}
    count_keys = nil
    mapping_keys = lambda do |n|  # a mapping, or an alias of mappings
      next count_keys.call(n) if n.is_a?(Psych::Nodes::Mapping)
      next 0 unless n.is_a?(Psych::Nodes::Alias)
      by_anchor[[:map, n.anchor]] ||= anchors.fetch(n.anchor, []).grep(Psych::Nodes::Mapping).sum { |m| count_keys.call(m) }
    end
    merged_keys = lambda do |v|  # the value of a `<<` key: a mapping, a sequence of them, an alias
      sum = lambda { |c| c.is_a?(Psych::Nodes::Sequence) ? c.children.sum { |e| mapping_keys.call(e) } : mapping_keys.call(c) }
      next sum.call(v) unless v.is_a?(Psych::Nodes::Alias)
      by_anchor[[:merge, v.anchor]] ||= anchors.fetch(v.anchor, []).sum { |c| sum.call(c) }
    end
    count_keys = lambda do |map|
      next counts[map] if counts.key?(map)
      counts[map] = 0
      total = 0
      map.children.each_slice(2) do |k, v|
        is_uses, is_merge = kind.call(k)
        if is_uses
          total += 1
        elsif is_merge
          total += merged_keys.call(v)
        end
      end
      counts[map] = total
    end
    nodes.grep(Psych::Nodes::Mapping).each do |map|
      keys = count_keys.call(map)
      report.call("#{keys} uses keys in one mapping (duplicate or merged); at most one is allowed") if keys > 1
    end
    tree = Psych.safe_load(src, permitted_classes: [], permitted_symbols: [], aliases: true, filename: file)
  rescue Exception => e
    report.call("not readable as YAML: #{e.class}: #{e.message.lines.first.to_s.strip}"); next
  end
  seen = {}.compare_by_identity
  found = {}
  walk = lambda do |node, path|
    case node
    when Hash
      next if seen.key?(node)
      seen[node] = true
      node.each do |k, v|
        here = "#{path}.#{k.is_a?(String) ? k : k.inspect}"
        if uses_key.call(k)
          if !v.is_a?(String)
            report.call("#{here}: a uses value that is not a string: #{v.inspect}")
          elsif v.match?(LOCAL)
            # a local workflow or action
          elsif accepted[i].key?(v)
            found[v] = true
          else
            report.call("#{here}: YAML reads a uses value the line check did not accept: #{v.inspect}")
          end
        end
        walk.call(k, "#{here}<key>") if k.is_a?(Hash) || k.is_a?(Array)
        walk.call(v, here)
      end
    when Array
      next if seen.key?(node)
      seen[node] = true
      node.each_with_index { |e, j| walk.call(e, "#{path}[#{j}]") }
    end
  end
  begin
    walk.call(tree, "")
  rescue Exception => e
    report.call("could not be walked: #{e.class}"); next
  end
  (accepted[i].keys - found.keys).each do |v|
    report.call("the line check read a uses value YAML does not read as one: #{v.inspect}")
  end
end
exit 1 if bad > 0
puts "YAML cross-check: ok #{ARGV.size}"
RUBY
# yaml_crosscheck <accepted list>: runs the check over "${files[@]}"; each finding is an error.
yaml_crosscheck() {
  local out code=0 line
  [[ ${#files[@]} -gt 0 ]] || return 0
  if ! command -v "$RUBY_CMD" >/dev/null 2>&1; then
    err "$RUBY_CMD not found: the YAML cross-check needs Ruby (stdlib YAML); install it, never skip the check"
    return 0
  fi
  out="$(printf '%s' "$1" | env -u RUBYOPT -u RUBYLIB -u GEM_PATH -u GEM_HOME "$RUBY_CMD" --disable-gems -e "$YAML_CHECK" -- "${files[@]}" 2>&1)" || code=$?
  # Passes only on exit 0 and its own count of files read, so a stand-in that prints nothing fails.
  [[ $code -eq 0 && "$out" == "YAML cross-check: ok ${#files[@]}" ]] && return 0
  while IFS= read -r line; do
    [[ -n "$line" ]] && err "$line"
  done <<< "$out"
  err "YAML cross-check failed (exit $code)"
}

# Form of every reference in every file, before any network call.
pins=()
accepted=""   # "<file index>\t<owner/repo[/path]@sha>" per accepted pin, for the YAML cross-check
idx=-1
for f in "${files[@]}"; do
  idx=$((idx + 1))
  name="${f#"$ROOT/"}"
  n=0
  scalar_parent=-1    # >= 0: inside a block scalar opened by a key at this column
  scalar_indent=0     # its content indentation, once its first non-empty line is read
  while IFS= read -r line || [[ -n "$line" ]]; do
    n=$((n + 1))
    if [[ "$line" =~ $steer_re ]] && ! [[ "$line" =~ $comment_re ]]; then
      err "$name:$n: sets or mentions VERIFY_ACTION_PINS_, RUBYOPT, RUBYLIB, GEM_PATH or GEM_HOME, which steer the pin check: $line"
    fi
    # First: after such a break, a block scalar or a comment line goes on as YAML.
    if [[ "${line%"$CR"}" == *"$CR"* || "$line" == *"$NEL"* || "$line" == *"$LS"* || "$line" == *"$PS"* ]]; then
      err "$name:$n: a YAML line break (CR, NEL, LS, PS) inside the line"
      continue
    fi
    if (( scalar_parent >= 0 )); then
      stripped="${line#"${line%%[![:space:]]*}"}"
      indent=$(( ${#line} - ${#stripped} ))
      if [[ -z "$stripped" ]]; then
        continue                                     # empty lines belong to the scalar
      fi
      if (( scalar_indent == 0 )); then
        if (( indent > scalar_parent )); then scalar_indent=$indent; continue; fi
      elif (( indent >= scalar_indent )); then
        continue
      fi
      scalar_parent=-1 scalar_indent=0               # the scalar ended; this line is YAML again
    fi
    [[ "$line" =~ $comment_re ]] && continue
    if [[ "$line" =~ $scalar_re ]]; then
      [[ "$line" =~ $key_col_re ]]
      scalar_parent=${#BASH_REMATCH[1]}
      # `- |`: the parent is the sequence entry, at the dash.
      [[ "$line" =~ $seq_scalar_re ]] && {
        stripped="${line#"${line%%[![:space:]]*}"}"; scalar_parent=$(( ${#line} - ${#stripped} )); }
      scalar_indent=0
    fi
    if [[ "$line" =~ $uses_re ]]; then
      value="${BASH_REMATCH[2]}"
      value="${value#"${value%%[![:space:]]*}"}"
      value="${value%"${value##*[![:space:]]}"}"
    else
      other=0
      for re in "${other_re[@]}"; do [[ "$line" =~ $re ]] && other=1; done
      if (( other )); then
        err "$name:$n: a uses key not written as \`uses:\` or \`- uses:\`: $line"
      fi
      continue
    fi
    [[ "$value" == ./* ]] && continue
    if [[ "$value" =~ $pin_re ]]; then
      pins+=("${BASH_REMATCH[1]} ${BASH_REMATCH[3]} ${BASH_REMATCH[4]} ${value%%[[:space:]]*}")
      accepted+="$idx"$'\t'"${value%%[[:space:]]*}"$'\n'
    else
      err "$name:$n: not pinned as owner/repo[/path]@<40-hex sha> # vX.Y.Z: $value"
    fi
  done < "$f"
done
yaml_crosscheck "$accepted"

if [[ $errors -gt 0 ]]; then
  echo "verify-action-pins: FAILED: $errors error(s); no network check made" >&2
  exit 1
fi
if [[ ${#pins[@]} -eq 0 ]]; then
  echo "verify-action-pins: ERROR: no external uses: read under $DIR" >&2
  exit 1
fi
if (( offline )); then
  echo "verify-action-pins: offline form check passed (${#pins[@]} external uses:, all pinned); no network check made"
  exit 0
fi

for tool in "${LS_REMOTE[0]}" "${CURL[0]}" jq; do
  command -v "$tool" >/dev/null 2>&1 || { echo "verify-action-pins: ERROR: $tool not found" >&2; exit 1; }
done

out="$(mktemp)"
errf="$(mktemp)"
authf="$(umask 077 && mktemp)"
trap 'rm -f "$out" "$errf" "$authf"' EXIT
[[ -z "${GH_TOKEN:-}" ]] || printf 'Authorization: Bearer %s\n' "$GH_TOKEN" > "$authf"

# bounded <cmd...>: runs the command with a watchdog; stdout in $out, stderr in $errf.
# Returns the command's exit code, or non-zero when the watchdog stopped it.
bounded() {
  local pid watchdog code=0
  "$@" > "$out" 2> "$errf" < /dev/null &
  pid=$!
  (
    sleep "$TIMEOUT" & sleeper=$!
    trap 'kill "$sleeper" 2>/dev/null; exit 0' TERM
    wait "$sleeper"
    echo "timed out after ${TIMEOUT}s" >> "$errf"
    kill -TERM "$pid" 2>/dev/null
  ) > /dev/null 2>&1 &   # else its sleep holds the caller's $(...) open for the whole timeout
  watchdog=$!
  wait "$pid" || code=$?
  kill -TERM "$watchdog" 2>/dev/null || true
  wait "$watchdog" 2>/dev/null || true
  return "$code"
}

api() {  # api <path>: JSON in $out
  local auth=()
  # The token goes to curl through a private file, never its command line.
  [[ -n "${GH_TOKEN:-}" ]] && auth=(-H "@$authf")
  bounded "${CURL[@]}" -q -fsS --proto =https --max-time "$TIMEOUT" \
    -H "Accept: application/vnd.github+json" -H "X-GitHub-Api-Version: 2022-11-28" \
    ${auth[@]+"${auth[@]}"} "https://api.github.com/repos/$1"
}

# api_commit <repo> <tag>: the commit the tag resolves to through the REST API, on stdout.
# Annotated tags are peeled, at most 5 levels.
api_commit() {
  local repo="$1" type sha level
  api "$repo/git/ref/tags/$2" || { tr '\n' ' ' < "$errf"; return 1; }
  for level in 1 2 3 4 5 6; do
    type="$(jq -er '.object.type' < "$out" 2>&1)" || { echo "unreadable answer: $type"; return 1; }
    sha="$(jq -er '.object.sha' < "$out" 2>&1)" || { echo "unreadable answer: $sha"; return 1; }
    [[ "$sha" =~ ^[0-9a-f]{40}$ ]] || { echo "unreadable sha: $sha"; return 1; }
    if [[ "$type" == commit ]]; then
      echo "$sha"
      return 0
    fi
    [[ "$type" == tag && $level -lt 6 ]] || { echo "object type $type"; return 1; }
    api "$repo/git/tags/$sha" || { tr '\n' ' ' < "$errf"; return 1; }
  done
  return 1
}

checked=0
while read -r repo sha tag action; do
  [[ -n "$repo" ]] || continue
  what="$action # $tag"
  url="https://github.com/$repo"
  code=0
  bounded "${LS_REMOTE[@]}" "$url" "refs/tags/$tag" "refs/tags/$tag^{}" || code=$?
  if (( code != 0 )); then
    err "$what: git ls-remote $url failed (exit $code): $(tr '\n' ' ' < "$errf")"
    continue
  fi
  plain="" peeled=""
  while IFS=$'\t' read -r commit ref; do
    [[ "$ref" == "refs/tags/$tag" ]] && plain="$commit"
    [[ "$ref" == "refs/tags/$tag^{}" ]] && peeled="$commit"
  done < "$out"
  from_git="${peeled:-$plain}"
  if [[ -z "$from_git" ]]; then
    err "$what: tag $tag not found on $url"
    continue
  fi
  if ! from_api="$(api_commit "$repo" "$tag")"; then
    err "$what: GitHub API failed for $repo tag $tag: $from_api"
    continue
  fi
  if [[ "$from_git" != "$from_api" ]]; then
    err "$what: sources disagree (git ls-remote $from_git, GitHub API $from_api)"
  elif [[ "$from_git" != "$sha" ]]; then
    err "$what: pin differs from the commit of tag $tag on $url ($from_git)"
  else
    echo "verify-action-pins: ok    $what ($([[ -n "$peeled" ]] && echo annotated || echo lightweight) tag; git ls-remote and GitHub API agree)"
    checked=$((checked + 1))
  fi
done < <(printf '%s\n' "${pins[@]}" | sort -u -k1,3)

if [[ $errors -gt 0 || $checked -eq 0 ]]; then
  echo "verify-action-pins: FAILED ($errors error(s), $checked pin(s) verified); re-pin by the procedure in this script's header, never skip" >&2
  exit 1
fi
echo "verify-action-pins: $checked distinct pin(s) verified against their tags upstream"
