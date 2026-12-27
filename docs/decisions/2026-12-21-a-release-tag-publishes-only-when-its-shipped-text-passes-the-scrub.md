---
status: accepted
date: 2026-12-21
decision-makers:
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: "a-release-tag-publishes-only-when-its-shipped-text-passes-the-scrub"
  surfaces:
    - "tool/publish_scrub.txt"
    - "tool/publish_scrub.sh"
    - "tool/publish_guard.sh"
    - "tool/test_publishing_scrub.sh"
    - "docs/publishing.md"
    - ".github/workflows/ci.yml"
  obsoletes: []
  updates:
    - "a-release-tag-publishes-only-after-the-publish-guard-passes"
  obsoleted-by: null
  updated-by:
    - a-package-archive-ships-neither-its-tests-nor-its-tools
  bead: "genesis-63m"
  legacy-id: null
---

# A release tag publishes only when its shipped text passes the scrub

## Context and Problem Statement

Text a package's archive ships is frozen into pub.dev at publish time: its
README, its CHANGELOG, the doc comments in its library sources and its
examples. Internal references in that text (decision numbers, the register,
spike names) mean nothing to a reader outside the repository. The publishing
rules asked for a scrub of that text by hand before tagging, and the only
test checked that the documented pattern was spelled right, so nothing
stopped a tag whose shipped text carried such a reference.

This entry amends genesis#a-release-tag-publishes-only-after-the-publish-guard-passes
by adding a refusal to that guard. The pattern itself is data: it lives in
`tool/publish_scrub.txt`, and this entry does not restate it.

## Decision Outcome

**D1.** A release tag publishes only when the text its archive ships and
pub.dev renders carries no internal reference: the package's README, its
CHANGELOG, its library sources and its examples. The publish guard refuses
the tag otherwise, naming each offending line.

**D2.** The scrub's pattern and its exemption live in one file that every
runner reads. No runner, test or document holds its own copy.

**D3.** An exemption removes the exempt word from a line before the line is
judged. It never clears the whole line, so a line that names the exempt word
and also carries an internal reference is refused.

**D4.** Every pull request runs the scrub over every publishable package. No
baseline of tolerated hits is kept: a hit on the tree is rewritten in the
change that finds it.

### Consequences

* Good, because an internal reference in shipped text stops before upload
  instead of surfacing on the package page.
* Good, because one pattern file means the guard, CI and the hand run cannot
  drift apart.
* Bad, because the pattern is a plain-text heuristic, so a legitimate word it
  catches must be reworded or the exemption reconsidered through a new entry.

### Confirmation

This entry is falsified by any of: a tag published with an internal reference
in its shipped text; a second copy of the pattern anywhere in the repository;
a line passing the scrub only because it also names the exemption; a pull
request merged while the scrub finds a hit on the tree.
