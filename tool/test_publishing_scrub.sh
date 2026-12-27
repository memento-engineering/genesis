#!/usr/bin/env bash
# Checks the publish scrub: tool/publish_scrub.txt's shape, that its pattern
# refuses known internal references and lets clean text (and its exemption)
# through, tool/publish_scrub.sh's exit 0/1/2 cases, that the pattern refuses a
# bead id, a register entry and a design or decision path and lets a package
# name through, that the runner refuses a package whose .pubignore does not keep
# an existing test/ or tool/ directory out of the archive (no .pubignore, one
# line of the two, near misses of the line, a later negation) and passes one
# that keeps both out or has neither, that it reports every hit of a package
# that has several, that the pattern has one copy in the repository, that
# docs/publishing.md points at the file rather than carrying a literal grep,
# that the runner's no-argument scan skips exactly the packages whose pubspec
# says `publish_to: none`, and that every package here keeps both directories
# out.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
patterns="$repo_root/tool/publish_scrub.txt"
runner="$repo_root/tool/publish_scrub.sh"
publishing_doc="$repo_root/docs/publishing.md"

fail() {
  echo "test_publishing_scrub: not ok - $1" >&2
  exit 1
}

# 1. The pattern file holds two non-empty lines: the pattern, then A2UI.
[ -f "$patterns" ] || fail 'tool/publish_scrub.txt exists'
line_count="$(awk 'END { print NR }' "$patterns")"
[ "$line_count" -eq 2 ] || fail "tool/publish_scrub.txt holds 2 lines, not $line_count"
pattern="$(sed -n 1p "$patterns")"
exemption="$(sed -n 2p "$patterns")"
[ -n "$pattern" ] || fail 'tool/publish_scrub.txt line 1 (the pattern) is non-empty'
[ "$exemption" = 'A2UI' ] || fail "tool/publish_scrub.txt line 2 is A2UI, not '$exemption'"

# strip_exemption <line>: the line with every case-insensitive exemption removed.
strip_exemption() {
  awk -v e="$exemption" '
    {
      s = $0
      ex = tolower(e)
      out = ""
      while ((i = index(tolower(s), ex)) > 0) {
        out = out substr(s, 1, i - 1)
        s = substr(s, i + length(ex))
      }
      print out s
    }
  ' <<<"$1"
}

# 2. Known bad lines match.
for bad in 'see ADR-0003' 'ADR3' 'per the register' 'the decision register' \
  'a decision-register entry' 'register A21' 'spike 3 evidence'; do
  grep -iqE -- "$pattern" <<<"$bad" || fail "the pattern matches '$bad'"
done

# 3. Good lines do not match once the exemption is removed.
for good in 'A2UI' 'registerServiceExtension' 'a clean line'; do
  if grep -iqE -- "$pattern" <<<"$(strip_exemption "$good")"; then
    fail "the pattern does not match '$good' once the exemption is removed"
  fi
done

# 4. The runner's exit cases, in a scratch directory.
work="$(mktemp -d "${TMPDIR:-/tmp}/test_publishing_scrub.XXXXXX")"
trap 'rm -rf "$work"' EXIT

mkdir -p "$work/clean/lib" "$work/dirty"
printf '%s\n' '/// A2UI surface.' >"$work/clean/lib/x.dart"
printf '%s\n' '- A2UI per ADR-0003' >"$work/dirty/CHANGELOG.md"
printf '%s\n' 'only one line' >"$work/one_line.txt"

run() {
  set +e
  "$@" >"$work/stdout" 2>"$work/stderr"
  status=$?
  set -e
}

run bash "$runner" "$work/clean"
[ "$status" -eq 0 ] || fail "a package naming only A2UI passes (exit $status)"

run bash "$runner" "$work/dirty"
[ "$status" -eq 1 ] || fail "a package citing an ADR beside A2UI is refused (exit $status)"
grep -Fxq -- "$work/dirty/CHANGELOG.md:1: - A2UI per ADR-0003" "$work/stdout" ||
  fail 'the refusal names the file, line and text'

run bash "$runner" "$work/missing"
[ "$status" -eq 2 ] || fail "a missing package directory is a usage error (exit $status)"
grep -Fq -- 'publish_scrub: usage: no package directory at' "$work/stderr" ||
  fail 'a missing package directory prints a usage line'

run env PUBLISH_SCRUB_PATTERNS="$work/one_line.txt" bash "$runner" "$work/clean"
[ "$status" -eq 2 ] || fail "a one-line pattern file is a usage error (exit $status)"
grep -Fq -- 'publish_scrub: usage:' "$work/stderr" ||
  fail 'a one-line pattern file prints a usage line'

# One case per kind of reference and not per shipped file, because the scan
# applies the same pattern to every file it reads. A refusal compares the whole
# of stdout.
mkdir -p "$work/bead" "$work/entry/lib" "$work/path" "$work/sibling"
printf '%s\n' 'Fixes genesis-4xu.' >"$work/bead/README.md"
printf '%s\n' '/// See genesis#watch-nullability-follows-the-type-argument.' \
  >"$work/entry/lib/x.dart"
printf '%s\n' '- Designed in docs/design/tree-consumption.md.' \
  '- Ruled in docs/decisions/2026-10-04-watch-nullability-follows-the-type-argument.md.' \
  >"$work/path/CHANGELOG.md"
printf '%s\n' 'Builds on genesis_tree and genesis_typesetting.' \
  >"$work/sibling/README.md"

run bash "$runner" "$work/bead"
[ "$status" -eq 1 ] || fail "a package naming a bead is refused (exit $status)"
[ "$(cat "$work/stdout")" = "$work/bead/README.md:1: Fixes genesis-4xu." ] ||
  fail 'the refusal of a bead id names the file, line and text'

run bash "$runner" "$work/entry"
[ "$status" -eq 1 ] ||
  fail "a package naming a register entry is refused (exit $status)"
[ "$(cat "$work/stdout")" = \
  "$work/entry/lib/x.dart:1: /// See genesis#watch-nullability-follows-the-type-argument." ] ||
  fail 'the refusal of a register entry names the file, line and text'

run bash "$runner" "$work/path"
[ "$status" -eq 1 ] ||
  fail "a package naming a design or decision path is refused (exit $status)"
[ "$(cat "$work/stdout")" = "$work/path/CHANGELOG.md:1: - Designed in docs/design/tree-consumption.md.
$work/path/CHANGELOG.md:2: - Ruled in docs/decisions/2026-10-04-watch-nullability-follows-the-type-argument.md." ] ||
  fail 'the refusal names the design path and the decision path'

run bash "$runner" "$work/sibling"
[ "$status" -eq 0 ] ||
  fail "a package naming packages of the workspace passes (exit $status)"

# The .pubignore cases. A refusal compares the whole of stdout, so an extra line
# fails it.
mkdir -p "$work/unkept/test" "$work/half/test" "$work/half/tool" \
  "$work/kept/test" "$work/kept/tool" "$work/bare/lib" "$work/near/test"
printf '%s\n' '/test/' >"$work/half/.pubignore"
printf '%s\n' '/test/' '/tool/' >"$work/kept/.pubignore"
printf '%s\n' '// Pins ADR-0003.' >"$work/kept/test/x_test.dart"
printf '%s\n' '/// A clean line.' >"$work/bare/lib/x.dart"
printf '%s\n' 'test/' '# /test/' >"$work/near/.pubignore"

# refused_only_for <package> <directory> <message>: the last run exited 1 and
# printed that one .pubignore hit and nothing else.
refused_only_for() {
  [ "$status" -eq 1 ] || fail "$3 (exit $status)"
  [ "$(cat "$work/stdout")" = \
    "$work/$1/.pubignore: does not keep /$2/ out of the archive" ] || fail "$3"
}

run bash "$runner" "$work/unkept"
refused_only_for unkept test 'a package that would ship test/ is refused'
grep -Fxq -- 'publish_scrub: refused: 1 hit(s): an internal reference in shipped text, or a test/ or tool/ directory the archive would ship' "$work/stderr" ||
  fail 'the closing line names both kinds of hit'

run bash "$runner" "$work/half"
refused_only_for half tool \
  'a package that keeps out only test/ is refused for tool/ alone'

run bash "$runner" "$work/kept"
[ "$status" -eq 0 ] ||
  fail "a package that keeps both directories out passes whatever its tests cite (exit $status)"

run bash "$runner" "$work/bare"
[ "$status" -eq 0 ] ||
  fail "a package with neither directory needs no .pubignore (exit $status)"

run bash "$runner" "$work/near"
refused_only_for near test 'a near miss of the ignore line is refused'

# Ignore files are read in order, so only a negation after the line undoes it.
mkdir -p "$work/negated/test" "$work/restored/test"
printf '%s\n' '/test/' '!/test/' >"$work/negated/.pubignore"
printf '%s\n' '!/test/' '/test/' >"$work/restored/.pubignore"

run bash "$runner" "$work/negated"
refused_only_for negated test 'a negation after the ignore line is refused'

run bash "$runner" "$work/restored"
[ "$status" -eq 0 ] ||
  fail "a negation before the ignore line passes (exit $status)"

# Several hits in one package: each is printed and counted.
mkdir -p "$work/several/test" "$work/several/tool"
printf '%s\n' '- Lands per ADR-0003' >"$work/several/CHANGELOG.md"

run bash "$runner" "$work/several"
[ "$status" -eq 1 ] || fail "a package with several hits is refused (exit $status)"
[ "$(cat "$work/stdout")" = "$work/several/.pubignore: does not keep /test/ out of the archive
$work/several/.pubignore: does not keep /tool/ out of the archive
$work/several/CHANGELOG.md:1: - Lands per ADR-0003" ] ||
  fail 'every hit of a package with several is printed'
grep -Fq -- 'publish_scrub: refused: 3 hit(s):' "$work/stderr" ||
  fail 'the closing line counts every hit'

# 5. The pattern has exactly one copy in the repository. In a git checkout the
# files are those `git ls-files` lists, plus untracked files git does not
# ignore (so a copy not yet committed counts too); in an export with no
# repository of its own, every file outside .git and .dart_tool.
repo_physical="$(cd "$repo_root" && pwd -P)"
git_root="$(git -C "$repo_root" rev-parse --show-toplevel 2>/dev/null || true)"
if [ -n "$git_root" ] && [ "$(cd "$git_root" && pwd -P)" = "$repo_physical" ]; then
  copies="$(cd "$repo_root" &&
    git ls-files -z --cached --others --exclude-standard |
    xargs -0 grep -lsF -- "$pattern" | LC_ALL=C sort -u || true)"
else
  copies="$(cd "$repo_root" &&
    find . \( -name .git -o -name .dart_tool \) -prune -o -type f -print0 |
    xargs -0 grep -lsF -- "$pattern" | sed 's|^\./||' | LC_ALL=C sort -u || true)"
fi
[ "$copies" = 'tool/publish_scrub.txt' ] ||
  fail "the pattern occurs only in tool/publish_scrub.txt (found: ${copies:-nothing})"

# 6. The doc points at the file and its runner, and holds no literal grep.
for wanted in 'tool/publish_scrub.txt' 'bash tool/publish_scrub.sh packages/' \
  '`scrub` check' 'Publish scrub' \
  'the scrub finds no internal reference in its shipped text'; do
  grep -Fq -- "$wanted" "$publishing_doc" ||
    fail "docs/publishing.md holds '$wanted'"
done
if grep -Fq -- 'grep -rniE' "$publishing_doc"; then
  fail 'docs/publishing.md holds no literal grep -rniE'
fi

# 7. The no-argument scan, with a scratch repository as the working directory.
scan="$work/scan"
reference='- Lands per ADR-0003'

# write_package <dir> <changelog line> [<publish_to line>]
write_package() {
  mkdir -p "$scan/packages/$1"
  printf '%s\n' "name: $1" ${3+"$3"} >"$scan/packages/$1/pubspec.yaml"
  printf '%s\n' "$2" >"$scan/packages/$1/CHANGELOG.md"
}

# scrub_in_scan [<package directory>...]: the runner, from the scratch repository.
scrub_in_scan() {
  (cd "$scan" && bash "$runner" "$@")
}

write_package clean '- A clean line.'
write_package plain "$reference" 'publish_to: none'
write_package single "$reference" "publish_to: 'none'"
write_package double "$reference" 'publish_to: "none"'
write_package commented "$reference" 'publish_to: none # never published'

run scrub_in_scan
[ "$status" -eq 0 ] ||
  fail "the no-argument scan skips every publish_to: none package (exit $status)"
[ "$(cat "$work/stdout")" = 'publish_scrub: passed 1 package(s)' ] ||
  fail 'the no-argument scan counts only the publishable package'

# Named as an argument, each skipped package is scanned, and refused.
for skipped in plain single double commented; do
  run scrub_in_scan "packages/$skipped"
  [ "$status" -eq 1 ] ||
    fail "packages/$skipped named as an argument is refused (exit $status)"
  grep -Fxq -- "packages/$skipped/CHANGELOG.md:1: $reference" "$work/stdout" ||
    fail "the refusal of packages/$skipped names the file, line and text"
done

write_package leaky "$reference"
run scrub_in_scan
[ "$status" -eq 1 ] ||
  fail "the no-argument scan refuses a leaking publishable package (exit $status)"
[ "$(cat "$work/stdout")" = "packages/leaky/CHANGELOG.md:1: $reference" ] ||
  fail 'the no-argument scan names the leaking package and no skipped one'

# YAML needs whitespace before a comment, so `none#x` is not `none`.
write_package odd "$reference" 'publish_to: none#x'
run scrub_in_scan
[ "$status" -eq 1 ] ||
  fail "the no-argument scan refuses a publish_to: none#x package (exit $status)"
grep -Fxq -- "packages/odd/CHANGELOG.md:1: $reference" "$work/stdout" ||
  fail 'the no-argument scan scans a publish_to: none#x package'

# 8. Every package here keeps both directories out, whether or not it has them
# yet, and packages/tmux its handoff too.
for directory in "$repo_root"/packages/*/; do
  for line in /test/ /tool/; do
    grep -Fxqs -- "$line" "$directory.pubignore" ||
      fail "packages/$(basename "$directory")/.pubignore holds $line"
  done
done
grep -Fxqs -- 'HANDOFF.md' "$repo_root/packages/tmux/.pubignore" ||
  fail 'packages/tmux/.pubignore holds HANDOFF.md'

echo 'test_publishing_scrub: passed'
