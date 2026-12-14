# Changelog

All notable changes to this project are documented in this file. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## Unreleased

### Changed

- Consolidated seven clock checks into four, retiring `TodayHelperUsesClock`. Use the
  [clock migration table](README.md#clock-checks) to update names, callback arities and file scopes.
- Project modules, helper names and database uniqueness mappings now require explicit configuration.
  See [Migrating from 0.1.0](README.md#migrating-from-010) for the affected checks and examples.
- **Breaking change.** Renamed `CredoSnowplow.GetOrInsertCatalogRow` to
  `CredoSnowplow.GetOrInsertSharedReferenceRow`. Keep `catalog_schemas` and supply a non-empty
  list of shared schemas. See the [migration example](README.md#migrating-the-shared-reference-row-check).

### Removed

- **Breaking change.** Remove `ConfirmFormWithoutBarrier`, `NoMigrationTests` and
  `SkipTagRequiresTicket` from your Credo configuration. See
  [Retired application policies](README.md#retired-application-policies) to keep any of
  these checks in your project.

## [0.1.0] - 2026-12-13

### Added

- 46 Credo checks that reject known causes of flaky tests: wall clock reads, partial clock stubs,
  sleeps, short timeouts, shared rows in async tests, unordered queries, global state writes and
  untracked skips.
- `example.credo.exs` with every check scoped to the files it should run on.
- The flaky tests guide, with one rule per cause and the check that enforces it.
- `usage-rules.md`, the same rules in one line each for coding agents.

[0.1.0]: https://github.com/piacsek/credo_snowplow/releases/tag/v0.1.0
