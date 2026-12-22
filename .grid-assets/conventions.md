The genesis repository is a Dart workspace of the packages under `packages/` and the app under `apps/`; `packages/lint` and `tool` resolve on their own, outside it.

- Format with `dart format`: the format check is `dart format --output=none --set-exit-if-changed .`.
- Test with `dart test`, run in a package. A test file ends in `_test.dart` and lies under a package's `test/` directory; the test of `<pkg>/lib/src/<rest>.dart` is `<pkg>/test/<rest>_test.dart` or `<pkg>/test/src/<rest>_test.dart`.
- Analyze with `dart analyze`; the lint configuration is the nearest `analysis_options.yaml`.
- The repository's gate is `tool/gate.sh`, run from the worktree's root. It runs what CI runs, less the tests tagged `integration`, which drive a real tmux. A build does not run it whole; the station's validation plan runs it.
