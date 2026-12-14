# Changelog

All notable changes to this project are documented in this file. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## Unreleased

### Changed

- Consolidated seven clock checks into [four](README.md#clock-checks).
- Project modules, helper names and database uniqueness mappings now require
  [explicit configuration](README.md#configure-the-checks).
- Renamed `CredoSnowplow.GetOrInsertCatalogRow` to `CredoSnowplow.GetOrInsertSharedReferenceRow`.

### Removed

- Removed `AssertPatchAfterRenderPatch`, `EmptyOrUnimplementedTest`, `MoxWithoutVerification`
  and `NoMocks` to focus on intermittent failures. Delete their entries from `.credo.exs`.
- Removed `ConfirmFormWithoutBarrier`, `NoMigrationTests` and `SkipTagRequiresTicket`.

## [0.1.0] - 2026-12-13

### Added

- 46 Credo checks that reject known causes of flaky tests: wall clock reads, partial clock stubs,
  sleeps, short timeouts, shared rows in async tests, unordered queries, global state writes and
  untracked skips.
- `example.credo.exs` with every check scoped to the files it should run on.
- The flaky tests guide, with one rule per cause and the check that enforces it.
- `usage-rules.md`, the same rules in one line each for coding agents.

[0.1.0]: https://github.com/piacsek/credo_snowplow/releases/tag/v0.1.0
