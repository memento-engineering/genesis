#!/usr/bin/env bash
# The repository's gate: what CI's check job runs. The grid station runs it as a bead's validation
# plan, in a sandbox that may write only to the checkout, the temp directory and the pub cache.
set -euo pipefail
cd "$(dirname "$0")/.."

step() { echo; echo "gate: $*"; }

# The analysis server keeps its plugins' state here in place of the home directory, which the
# station's sandbox refuses it.
export ANALYZER_STATE_LOCATION_OVERRIDE="${TMPDIR:-/tmp}/dart-server"

# The station runs a plan offline first: its package cache already holds what a build resolved.
fetch() { dart pub get --offline >/dev/null 2>&1 || dart pub get; }

step workspace; fetch; dart analyze; dart format --output=none --set-exit-if-changed .
for d in packages/lint tool; do
  step "$d"
  (cd "$d" && fetch && dart analyze && dart format --output=none --set-exit-if-changed .)
done
(cd packages/lint && dart test)
(cd tool && dart run lint_register.dart)

step publishing
bash tool/publish_guard_test.sh
bash tool/publish_workflow_test.sh
bash tool/publish_scrub.sh
bash tool/test_publishing_scrub.sh

for d in packages/*/ apps/*/; do
  [[ $d == packages/lint/ || ! -d $d/test ]] && continue
  step "test $d"
  # The integration tests drive a real tmux, whose socket under /tmp the station's sandbox refuses;
  # CI runs them.
  (cd "$d" && dart test -x integration)
done
