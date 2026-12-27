# Changelog

## 0.2.0-dev.3

- Require `genesis_tree ^0.7.0-dev.2`.

## 0.2.0-dev.2

- Docs: the README no longer names a class of the retired `genesis_perception` package; no API changes.
- Require `genesis_tree ^0.7.0-dev.1`.

## 0.2.0-dev.1
- **Breaking:** generated registries and runtime factories now use `Component`; migrate `SeedFactoryFn` to `ComponentFactoryFn` and `buildSeedTree(...)` to `buildComponentTree(...)`. Deprecated aliases/forwarders remain, and catalog/wire fields are unchanged.

## 0.1.1

- Docs: package documentation (README, dartdoc) made self-contained for pub.dev; no API changes.

## 0.1.0

- Initial release: schema-first codegen — one catalog projects to a Dart factory registry and an LLM tool schema, with the extension seam and structured errors.

  Pre-1.0 and experimental; APIs may change before 1.0.
