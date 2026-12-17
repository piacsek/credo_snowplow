# Changelog

All notable changes to this project are documented in this file. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## Unreleased

## [0.3.0] - 2026-12-17

### Added

- `DirectWallClockRead` now checks inline `~H` expressions and standalone HEEx files.
  See [HEEx templates](README.md#heex-templates) for standalone file discovery.

## [0.2.0] - 2026-12-13

This release includes 48 checks. The [example configuration](example.credo.exs) enables
26 baseline checks and provides commented examples for 22 opt-in checks.

### Upgrading from 0.1.0

Update existing `.credo.exs` entries before running Credo. The following check names
are relative to `CredoSnowplow`.

- Replace `CrossFileHardcodedUniqueValue` with `ExMachinaAndEctoUniqueValueCollision`.
  Configure `unique_fields`, `param_map_fields` or both. Include `:id` explicitly for each
  owner where it is unique, including former `string_id_owners`. Remove that option.
- Replace `HardcodedIdInsertInAsyncTest` with `ExMachinaAndEctoFixedSequenceValue`.
  Set `sequence_fields` for fields backed by non-negative integer sequences.
  Both replacements are opt-in. See the [configuration examples](README.md#unique-fields).
- Delete entries for the four removed checks listed below.
- If you copied the baseline, add the three new baseline entries below to enable them.
  Review the [integration guide](guides/integrations.md) for project-specific options.

### Added

- Three baseline checks. `FileLsOrderAssertion` and `TaskAsyncStreamOrderAssertion`
  flag assertions that depend on unordered results. `TaskSupervisorFileRead` detects
  immediate reads of a file a supervised task may still be writing.
- Four opt-in checks for shared state and message timing. `SetupAllSharedAgent` finds
  shared mutable fixtures. `GenServerCastWithoutBarrier`, `ProcessMonitorAfterStop` and
  `PhoenixPubSubUnpinnedEvent` check configured message and event patterns.
- Two opt-in database checks. `EctoRepoAllOrderAssertion` flags positional assertions
  on visible unordered queries. `ExMachinaAndEctoConsecutiveSequenceValues` flags
  expectations that two generated values must be consecutive.
- Three opt-in PostgreSQL checks. `PostgreSQLSequenceReset` and
  `PostgreSQLSessionAdvisoryLock` detect operations that can outlive rollback.
  `PostgreSQLClockAfterFreeze` detects database time reads after freezing application time.

### Changed

- Check for duplicate configured unique values in bulk inserts, concurrent modules in
  the same file and concurrent parameter sets. Respect explicit shared ExUnit groups.
- Detect conflicting ETS and process names, temporary file writes, TCP listeners and
  Telemetry handler IDs across concurrent tests. Flag changes to the working directory.
- Detect disabled sandbox transactions, module-wide logger level changes, exact log
  assertions, short Task waits and additional Erlang wall-clock reads.

### Fixed

- Check environment restoration within each test and account for overwritten exit callbacks.

### Removed

- Removed `AssertPatchAfterRenderPatch`, `EmptyOrUnimplementedTest`, `MoxWithoutVerification`
  and `NoMocks` to focus on intermittent failures.

## [0.1.0] - 2026-12-13

### Added

- 40 Credo checks covering time, shared database state, concurrency and test assertions.
- `example.credo.exs` with scoped checks and a plugin to validate project settings.
- The flaky tests guide and `usage-rules.md` for coding agents.

[0.3.0]: https://github.com/piacsek/credo_snowplow/tree/v0.3.0
[0.2.0]: https://github.com/piacsek/credo_snowplow/tree/v0.2.0
[0.1.0]: https://hex.pm/packages/credo_snowplow/0.1.0
