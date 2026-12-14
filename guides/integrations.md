# Choose checks by integration

Start with the parts of your codebase you want to check. Snowplow reads source code.
You can use the ExUnit checks without installing Ecto, Phoenix or any other integration.
Each link opens the matching example in the flaky tests guide.

Use the `CredoSnowplow` prefix in `.credo.exs`, for example `CredoSnowplow.NoSleepInTests`.
See the [setup instructions](../README.md) for file scopes and configuration.
A **Configure** label means the check needs project settings before it can run.
A **Policy** label marks a choice that depends on your team's conventions or infrastructure.

## Elixir and ExUnit

| Check | When to use it |
| --- | --- |
| [`ProcessMonitorAfterStop`](flaky-tests.md#monitor-the-worker-before-requesting-shutdown) | **Configure** Set `stop_messages` to detect a late monitor followed by a specific exit reason assertion. |
| [`NoSleepInTests`](flaky-tests.md#wait-on-the-event-never-sleep) | Replace fixed sleeps with a completion signal. |
| [`GenServerCastWithoutBarrier`](flaky-tests.md#wait-for-a-cast-to-finish-before-asserting) | **Configure** Set `reply_tags` or `ets_write_tags` to catch immediate mailbox or ETS assertions after a cast. |
| [`ShortBarrierTimeout`](flaky-tests.md#never-wait-less-than-one-second) | Check explicit ExUnit, LiveView and Task timeouts in tests. Set `min_timeout` in milliseconds for your runners. |
| [`EmptyCaptureWithAsync`](flaky-tests.md#never-assert-an-empty-or-exact-log-capture-in-async-tests) | Avoid empty or exact captures when concurrent tests can write to the log or stderr. |
| [`RefuteShortLiteralMatch`](flaky-tests.md#never-refute-a-short-literal-against-a-whole-page) | **Policy** Focus negative assertions on a field or element. Tune literal limits for your output. |
| [`UnseededRandomInTest`](flaky-tests.md#pin-the-seed-of-any-random-pick-in-a-test) | Make random test inputs reproducible with a local seed or explicit cases. |
| [`NoRandomFactoryValues`](flaky-tests.md#keep-factories-deterministic) | **Policy** Scope to factories and support files where fixture defaults must be deterministic. |
| [`RemOfUniqueInteger`](flaky-tests.md#never-fold-a-unique-integer-into-a-small-range) | Keep generated identities distinct across concurrent tests. |
| [`FileLsOrderAssertion`](flaky-tests.md#sort-directory-listings-before-comparison) | Find fixed-order assertions on `File.ls` and `File.ls!` results. |
| [`TaskAsyncStreamOrderAssertion`](flaky-tests.md#compare-unordered-task-results-by-value) | Find assertions that rely on the order of `Task.async_stream` results with `ordered: false`. |
| [`StructTermSort`](flaky-tests.md#sort-dates-with-their-module) | Check date and time comparisons. Set `date_field_pattern` if your field names differ. |
| [`TaskSupervisorFileRead`](flaky-tests.md#wait-for-the-supervised-writer-before-reading) | Check immediate file assertions after `Task.Supervisor.start_child`. Configure custom writers with `file_writers`. |
| [`NoBareTaskStart`](flaky-tests.md#run-background-work-under-a-supervisor) | Supervise background work. A project supervisor helper is optional. |

## Shared VM state and Mix

| Check | When to use it |
| --- | --- |
| [`EnvWriteWithoutRestore`](flaky-tests.md#restore-every-environment-write-after-the-test) | Restore application or system settings even when a test fails. |
| [`PutEnvWithAsync`](flaky-tests.md#never-write-global-state-in-async-files) | Keep `Application.put_env` out of concurrent tests. |
| [`SetupAllSharedAgent`](flaky-tests.md#give-each-test-its-own-agent) | **Policy** Find an Agent returned by `setup_all` that one test updates and another reads. |
| [`GlobalStateWithAsync`](flaky-tests.md#never-write-global-state-in-async-files) | Check global writes, working directory changes and collisions on ETS and process names, temporary files, TCP listener ports and Telemetry handler IDs. Add project functions to `sync_only` as `{Module, :function, arity}`. |
| [`GlobalLoggerLevel`](flaky-tests.md#never-change-the-global-log-level) | Avoid VM-wide log level changes and module-level overrides in async tests. |
| [`MixShellOutsideHelper`](flaky-tests.md#set-the-mix-shell-only-through-a-restoring-helper) | Use a restoring helper for Mix task tests. Scope the check outside its implementation. |

## Clocks and time control

| Check | When to use it |
| --- | --- |
| [`DirectWallClockRead`](flaky-tests.md#read-time-through-one-clock-module) | Find direct wall-clock reads in application code or factories. Exclude the real clock implementation. |
| [`MixedFrozenAndWallClock`](flaky-tests.md#never-mix-a-frozen-clock-with-the-wall-clock) | **Configure** Supply a `freeze_helper`, a Mox `clock_mock` or both. A helper alone works without Mox. |
| [`PartialClockStub`](flaky-tests.md#freeze-the-whole-clock-through-one-helper) | **Configure** Supply the Mox `clock_mock` and every callback signature in `clock_callbacks`, including distinct arities. |
| [`PassthroughClockStub`](flaky-tests.md#freeze-the-whole-clock-through-one-helper) | **Configure** Supply the Mox `clock_mock` to find callbacks that still return wall time. |

## Mox, Mock and meck

| Check | When to use it |
| --- | --- |
| [`MockWithAsync`](flaky-tests.md#replace-module-swapping-mocks-with-mox) | Keep Mock imports out of async tests. |
| [`NoNewMockImport`](flaky-tests.md#replace-module-swapping-mocks-with-mox) | **Policy** Choose this when migrating away from Mock and meck, including in synchronous tests. |

## Ecto SQL sandbox and fixtures

| Check | When to use it |
| --- | --- |
| [`SandboxModeInAsyncTest`](flaky-tests.md#leave-sandbox-checkout-and-mode-to-the-case-template) | Check shared mode, unboxed execution and disabled transactions. Enable `check_checkout` when the case template owns checkout. |
| [`NoRawUnboxedRun`](flaky-tests.md#commit-outside-the-sandbox-only-through-a-cleanup-helper) | Check direct unboxed writes. Configure commit wrappers to catch their use in async modules too. |
| [`OnExitDb`](flaky-tests.md#keep-the-database-and-feature-flags-out-of-exit-callbacks) | Check database and flag access after test exit. Only the callback of a recognized commit wrapper is exempt. |
| [`SeedsInAsyncTest`](flaky-tests.md#keep-full-seeds-out-of-async-tests) | Check seed scripts. Supply `seeds_module` and `seed_function` together to recognize project entry points. |
| [`ExMachinaAndEctoConsecutiveSequenceValues`](flaky-tests.md#allow-gaps-in-generated-ids) | **Configure** Set `sequence_fields` to catch consecutive values expected from two inserts on the same factory or schema. |
| [`ExMachinaAndEctoFixedSequenceValue`](flaky-tests.md#never-insert-a-fixed-id-in-an-async-test) | **Configure** Set `sequence_fields` to detect fixed integers that can collide with generated values. |
| [`ExMachinaAndEctoUniqueValueCollision`](flaky-tests.md#never-reuse-a-literal-unique-value-across-async-files) | **Configure** Set `unique_fields` or `param_map_fields` to find repeated values across concurrent modules and parameter sets. |
| [`GetOrInsertSharedReferenceRow`](flaky-tests.md#seed-shared-reference-rows-once) | **Configure** Set `catalog_schemas` to the shared reference schemas seeded before the suite. |
| [`EctoRepoAllOrderAssertion`](flaky-tests.md#order-rows-before-comparing-positions) | **Configure** Set `repo_modules` to flag fixed list positions on visible unordered Ecto queries. |
| [`OrderByWithoutTieBreaker`](flaky-tests.md#break-ties-when-ordering-by-a-timestamp) | **Policy** Check timestamp ordering where equal values need a stable tie-breaker. |

## PostgreSQL

| Check | When to use it |
| --- | --- |
| [`DdlInAsyncTest`](flaky-tests.md#keep-schema-changes-and-table-locks-out-of-async-tests) | Find schema changes and table locks in async tests that share a database. |
| [`PostgreSQLClockAfterFreeze`](flaky-tests.md#bind-frozen-time-in-postgresql-queries) | **Configure** Set `freeze_helper` to catch PostgreSQL time reads in Ecto fragments. List `repo_modules` to include literal SQL queries. |
| [`PostgreSQLSequenceReset`](flaky-tests.md#keep-sequence-resets-out-of-shared-databases) | **Configure** List shared PostgreSQL repos in `repo_modules` to catch `setval` calls. |
| [`PostgreSQLSessionAdvisoryLock`](flaky-tests.md#keep-session-advisory-locks-out-of-pooled-connections) | **Configure** List pooled PostgreSQL repos in `repo_modules` to catch session lock acquisitions. |
| [`ConstantAdvisoryLock`](flaky-tests.md#derive-advisory-lock-keys-from-the-record) | **Policy** Check transaction advisory locks intended to protect individual records. |
| [`ArrayAggWithoutOrder`](flaky-tests.md#order-inside-sql-aggregates) | **Policy** Check SQL aggregates when consumers rely on the order of the result. |

## Phoenix LiveView and PubSub

| Check | When to use it |
| --- | --- |
| [`PhoenixPubSubUnpinnedEvent`](flaky-tests.md#pin-the-expected-event-before-receiving) | **Configure** Map shared Phoenix PubSub topics to event tags whose IDs should be pinned in `assert_receive`. |
| [`LiveViewEndsWithPendingExpect`](flaky-tests.md#never-end-a-liveview-test-with-an-expectation-pending) | Use with Mox when an expectation may run after a LiveView mounts. |
| [`NoBareTaskInLiveView`](flaky-tests.md#never-start-a-bare-task-in-a-liveview) | Prefer LiveView-managed tasks. Add project wrappers to `task_helpers` as `{Module, :function}` pairs. |
| [`UncheckedRenderAsync`](flaky-tests.md#wait-for-async-work-through-one-checked-helper) | Check local `render_async` calls for unchecked failures. Optionally name a checked wrapper with `render_async_helper`. |

## FunWithFlags

| Check | When to use it |
| --- | --- |
| [`FunWithFlagsWriteWithAsync`](flaky-tests.md#never-write-global-state-in-async-files) | Use when concurrent tests write shared flag rows. Set `flag_module` for an API-compatible wrapper. |

## Oban Pro

| Check | When to use it |
| --- | --- |
| [`ObanUniqueConflictWithoutPinnedTime`](flaky-tests.md#pin-the-time-behind-unique-job-conflicts) | **Policy** Scope to conflict tests for the Smart engine with finite uniqueness periods. Pin the same `inserted_at` on both inserts. |

The Oban check recognizes conflict assertions in the test source. It cannot determine the
engine or the worker's uniqueness options. Exclude workers using `period: :infinity` and tests
for unrelated `conflict?` fields. Set `clock_mock` only if the worker derives `inserted_at`
from that clock.
