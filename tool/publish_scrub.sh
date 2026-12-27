#!/usr/bin/env bash
# publish_scrub.sh [<package directory>...]
#
# Refuses a package whose shipped text carries an internal reference: its
# README.md, its CHANGELOG.md and every file under its lib/ and example/
# directories, which the archive ships and pub.dev renders.
#
# Also refuses a package that would ship its tests or its tools: one that has a
# test/ or a tool/ directory which its .pubignore does not keep out of the
# archive. The files under those directories are not scanned. The check asks for
# the exact line "/test/" or "/tool/" with no negation (a line that starts with
# "!") after it, because a later negation can put the directory back. It does not
# judge what a negation names: put the two lines last. It does not read the
# archive's file list from "dart pub publish --dry-run", because that needs the
# network.
#
# The pattern and its one exemption are read from tool/publish_scrub.txt
# (override with PUBLISH_SCRUB_PATTERNS): line 1 is an extended regular
# expression, matched case-insensitively; line 2 is a word removed from a line
# before the line is judged. The exemption takes the word out of the line and
# never clears the whole line.
#
# With no arguments, scans every packages/*/ (relative to the working
# directory) whose pubspec's top-level `publish_to` is not `none`, as
# tool/publish_pubspec.sh reads it.
#
# Each hit is one stdout line, in one of two shapes (the second also for /tool/):
#   <dir>/<path>:<line number>: <line>
#   <dir>/.pubignore: does not keep /test/ out of the archive
# Exit 0: no hit. Exit 1: at least one hit. Exit 2: a usage error.
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$script_dir/publish_pubspec.sh"
patterns="${PUBLISH_SCRUB_PATTERNS:-$script_dir/publish_scrub.txt}"

usage() {
  echo "publish_scrub: usage: $1" >&2
  echo 'publish_scrub: usage: publish_scrub.sh [<package directory>...]' >&2
  exit 2
}

shape_error="$patterns must hold exactly two non-empty lines: the pattern, then its exemption"
[ -f "$patterns" ] || usage "$shape_error"
if ! awk 'length($0) == 0 { empty = 1 } END { exit (NR == 2 && !empty) ? 0 : 1 }' "$patterns"; then
  usage "$shape_error"
fi
pattern="$(sed -n 1p "$patterns")"
exemption="$(sed -n 2p "$patterns")"

# Prints the line with every case-insensitive occurrence of the exemption
# removed.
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

directories=()
if [ "$#" -eq 0 ]; then
  for candidate in packages/*/; do
    candidate="${candidate%/}"
    [ -f "$candidate/pubspec.yaml" ] || continue
    if [ "$(top_level_value "$candidate/pubspec.yaml" publish_to)" = none ]; then
      continue
    fi
    directories+=("$candidate")
  done
else
  for candidate in "$@"; do
    candidate="${candidate%/}"
    [ -d "$candidate" ] || usage "no package directory at $candidate"
    directories+=("$candidate")
  done
fi

# keeps_out <package directory> <name>: exits 0 when the package's .pubignore
# holds the exact line "/<name>/" and no negation after it. A missing or
# unreadable .pubignore keeps nothing out.
keeps_out() {
  awk -v want="/$2/" '
    $0 == want { kept = 1 }
    /^!/ { kept = 0 }
    END { exit kept ? 0 : 1 }
  ' "$1/.pubignore" 2>/dev/null
}

hits=0
for directory in ${directories[@]+"${directories[@]}"}; do
  for unshipped in test tool; do
    [ -d "$directory/$unshipped" ] || continue
    if ! keeps_out "$directory" "$unshipped"; then
      echo "$directory/.pubignore: does not keep /$unshipped/ out of the archive"
      hits=$((hits + 1))
    fi
  done
  files="$(
    cd "$directory"
    for top in README.md CHANGELOG.md; do
      [ ! -f "$top" ] || echo "$top"
    done
    for tree in lib example; do
      [ ! -d "$tree" ] || find "$tree" -type f
    done | LC_ALL=C sort
  )"
  [ -n "$files" ] || continue
  while IFS= read -r file; do
    set +e
    candidates="$(grep -nIiE -- "$pattern" "$directory/$file")"
    grep_status=$?
    set -e
    [ "$grep_status" -le 1 ] || usage "grep failed (exit $grep_status) on $directory/$file"
    [ -n "$candidates" ] || continue
    while IFS= read -r candidate; do
      number="${candidate%%:*}"
      text="${candidate#*:}"
      if grep -iqE -- "$pattern" <<<"$(strip_exemption "$text")"; then
        echo "$directory/$file:$number: $text"
        hits=$((hits + 1))
      fi
    done <<<"$candidates"
  done <<<"$files"
done

if [ "$hits" -ne 0 ]; then
  echo "publish_scrub: refused: $hits hit(s): an internal reference in shipped text, or a test/ or tool/ directory the archive would ship" >&2
  exit 1
fi

echo "publish_scrub: passed ${#directories[@]} package(s)"
