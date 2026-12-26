---
status: accepted
date: 2026-12-26
decision-makers:
  - "Nico Spencer"
  - "agent"
consulted: []
informed: []
register:
  spec: 1
  slug: "a-package-archive-ships-neither-its-tests-nor-its-tools"
  surfaces:
    - "packages/consent/.pubignore"
    - "packages/dialogue/.pubignore"
    - "packages/foundation/.pubignore"
    - "packages/lint/.pubignore"
    - "packages/perception/.pubignore"
    - "packages/taxonomy/.pubignore"
    - "packages/tmux/.pubignore"
    - "packages/tree/.pubignore"
    - "packages/typesetting/.pubignore"
    - "tool/publish_scrub.sh"
    - "tool/test_publishing_scrub.sh"
    - "docs/publishing.md"
  obsoletes: []
  updates:
    - "a-release-tag-publishes-only-when-its-shipped-text-passes-the-scrub"
  obsoleted-by: null
  updated-by: []
  bead: "genesis-1i3"
  legacy-id: null
---

# A package archive ships neither its tests nor its tools

Without this entry: a later change would drop an ignore file as clutter and publish tests and tools that nothing scrubs, or would strip the register references that tests carry on purpose

## Context and Problem Statement

A package's archive shipped its tests and its tools, and nothing scrubbed the
text in them, while the publishing guide promised that nothing the archive
ships carries an internal reference. Many tests cite the decision register in
comments, so the promise did not hold.

Nico Spencer ruled on 2026-12-26 that tests and tools stay out of what is
published, and that the files themselves are not cleaned.

This entry amends
genesis#a-release-tag-publishes-only-when-its-shipped-text-passes-the-scrub:
the scrub also refuses a package for what its archive would ship, and not only
for the text it carries.

## Decision Outcome

**D1.** A package's archive ships neither its tests nor its tools. A package
that has no tools yet is held to the same, so that adding one later ships
nothing.

**D2.** The publish scrub refuses a package that would ship either, so a pull
request and a release tag both stop on it.

**D3.** Tests and tools may cite the register, because they are written for
people who work in the repository.

Decided by the agent: the scrub judges the package's ignore file and does not
ask pub for the archive's list, because that needs the network.

### Consequences

* Good, because the promise about shipped text holds for the whole archive.
* Good, because a test can keep naming the decision it pins.
* Bad, because a pub.dev reader who wants to run the tests or the demo needs a
  checkout of the repository.

### Confirmation

This entry is falsified by a published archive that holds a test or a tool, or
by a scrub that passes a package which would ship one.

### Considered options

* Keep tests and tools out of the archive: chosen.
* Scan and clean the tests: rejected, because they cite register ids across the
  packages on purpose, for people who work in the repository.
