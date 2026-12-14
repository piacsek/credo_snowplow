# Flaky tests

Find the symptom in this guide, or [choose checks by integration](integrations.md).
The examples use sample application modules. Substitute your own dependencies, wrappers
and test setup. A named check covers the indicated pattern where it appears in source.

The [agent rules](https://github.com/piacsek/credo_snowplow/blob/main/usage-rules.md)
collect portable guidance. [Optional team policies](#optional-team-policies) cover
additional safeguards you can adopt separately.

## Contents

1. [Time and clocks](#time-and-clocks)
   - [Read time through one clock module](#read-time-through-one-clock-module)
   - [Make every today helper read the clock](#make-every-today-helper-read-the-clock)
   - [Freeze the whole clock through one helper](#freeze-the-whole-clock-through-one-helper)
   - [Bind frozen time in PostgreSQL queries](#bind-frozen-time-in-postgresql-queries)
   - [Never mix a frozen clock with the wall clock](#never-mix-a-frozen-clock-with-the-wall-clock)
   - [Pin the time behind unique job conflicts](#pin-the-time-behind-unique-job-conflicts)
2. [Shared rows and database locks](#shared-rows-and-database-locks)
   - [Keep full seeds out of async tests](#keep-full-seeds-out-of-async-tests)
   - [Keep schema changes and table locks out of async tests](#keep-schema-changes-and-table-locks-out-of-async-tests)
   - [Isolate tests that run migrations](#isolate-tests-that-run-migrations)
   - [Derive advisory lock keys from the record](#derive-advisory-lock-keys-from-the-record)
   - [Keep sequence resets out of shared databases](#keep-sequence-resets-out-of-shared-databases)
   - [Keep session advisory locks out of pooled connections](#keep-session-advisory-locks-out-of-pooled-connections)
   - [Commit outside the sandbox only through a cleanup helper](#commit-outside-the-sandbox-only-through-a-cleanup-helper)
   - [Never reuse a literal unique value across async files](#never-reuse-a-literal-unique-value-across-async-files)
   - [Allow gaps in generated ids](#allow-gaps-in-generated-ids)
   - [Never insert a fixed id in an async test](#never-insert-a-fixed-id-in-an-async-test)
   - [Never fold a unique integer into a small range](#never-fold-a-unique-integer-into-a-small-range)
   - [Seed shared reference rows once](#seed-shared-reference-rows-once)
   - [Leave sandbox checkout and mode to the case template](#leave-sandbox-checkout-and-mode-to-the-case-template)
   - [Wait for the supervised writer before reading](#wait-for-the-supervised-writer-before-reading)
   - [Run background work under a supervisor](#run-background-work-under-a-supervisor)
3. [Assertions that match by accident](#assertions-that-match-by-accident)
   - [Pin the expected event before receiving](#pin-the-expected-event-before-receiving)
   - [Never refute a short literal against a whole page](#never-refute-a-short-literal-against-a-whole-page)
4. [LiveView and background work](#liveview-and-background-work)
   - [Wait for async work through one checked helper](#wait-for-async-work-through-one-checked-helper)
   - [Wait for a cast to finish before asserting](#wait-for-a-cast-to-finish-before-asserting)
   - [Never wait less than one second](#never-wait-less-than-one-second)
   - [Wait for a confirmed action before reading its effects](#wait-for-a-confirmed-action-before-reading-its-effects)
   - [Never start a bare task in a LiveView](#never-start-a-bare-task-in-a-liveview)
   - [Never end a LiveView test with an expectation pending](#never-end-a-liveview-test-with-an-expectation-pending)
   - [Monitor the worker before requesting shutdown](#monitor-the-worker-before-requesting-shutdown)
   - [Wait on the event, never sleep](#wait-on-the-event-never-sleep)
5. [Ordering and randomness](#ordering-and-randomness)
   - [Sort directory listings before comparison](#sort-directory-listings-before-comparison)
   - [Compare unordered task results by value](#compare-unordered-task-results-by-value)
   - [Break ties when ordering by a timestamp](#break-ties-when-ordering-by-a-timestamp)
   - [Sort dates with their module](#sort-dates-with-their-module)
   - [Order inside SQL aggregates](#order-inside-sql-aggregates)
   - [Order rows before comparing positions](#order-rows-before-comparing-positions)
   - [Never pick a row by position from an unordered query](#never-pick-a-row-by-position-from-an-unordered-query)
   - [Keep factories deterministic](#keep-factories-deterministic)
   - [Pin the seed of any random pick in a test](#pin-the-seed-of-any-random-pick-in-a-test)
6. [Global state](#global-state)
   - [Never assert an empty or exact log capture in async tests](#never-assert-an-empty-or-exact-log-capture-in-async-tests)
   - [Never change the global log level](#never-change-the-global-log-level)
   - [Replace module-swapping mocks with Mox](#replace-module-swapping-mocks-with-mox)
   - [Give each test its own Agent](#give-each-test-its-own-agent)
   - [Never write global state in async files](#never-write-global-state-in-async-files)
   - [Restore every environment write after the test](#restore-every-environment-write-after-the-test)
   - [Set the Mix shell only through a restoring helper](#set-the-mix-shell-only-through-a-restoring-helper)
   - [Choose Mox and Req.Test modes from the test context](#choose-mox-and-req-test-modes-from-the-test-context)
   - [Keep the database and feature flags out of exit callbacks](#keep-the-database-and-feature-flags-out-of-exit-callbacks)
7. [Optional team policies](#optional-team-policies)
   - [Run every custom check](#run-every-custom-check)
   - [Let exclusion lists only shrink](#let-exclusion-lists-only-shrink)
   - [Justify every escape hatch with a ticket](#justify-every-escape-hatch-with-a-ticket)
   - [Stress changed test files and fail closed](#stress-changed-test-files-and-fail-closed)
   - [Record flake history and script retries](#record-flake-history-and-script-retries)
   - [Quarantine with a ticket instead of skipping](#quarantine-with-a-ticket-instead-of-skipping)
   - [Run quarantined tests every night](#run-quarantined-tests-every-night)

## Time and clocks

Pass the instant into the code under test or read time through a clock that tests can control.
These examples use a clock backed by a Mox mock. The freeze helper sets both callbacks from
one instant.

```elixir
def freeze_clock!(%DateTime{} = instant) do
  Mox.stub(MyApp.ClockMock, :utc_now, fn -> instant end)
  Mox.stub(MyApp.ClockMock, :today, fn -> DateTime.to_date(instant) end)
  instant
end
```

### Read time through one clock module

**Symptom.** A test passes for months, then fails on every run from a given date on. A test gives
`~D[2027-01-01]` as "a date in the future", and the code compares it with the real today.

**Cause.** Production code reads the wall clock directly, so tests cannot control "now" and fall
back on literal dates that expire.

**Rule.** Production code, factories and test support read now and today through the clock module,
never `DateTime.utc_now/0`, `Date.utc_today/0`, `NaiveDateTime.utc_now/0`, `Timex.now/0` or
`Timex.today/0`. Erlang's `:erlang.system_time` and `:os.system_time` also bypass the clock.
`CredoSnowplow.DirectWallClockRead` checks these calls and captures. Use monotonic time for
elapsed durations. Build test dates relative to the clock.

Bad:

```elixir
def active?(%Subscription{ends_on: ends_on}), do: Date.compare(ends_on, Date.utc_today()) != :lt

test "a subscription ending in the future is active" do
  subscription = insert(:subscription, ends_on: ~D[2027-01-01])
  assert Subscriptions.active?(subscription)
end
```

Good:

```elixir
def active?(%Subscription{ends_on: ends_on}), do: Date.compare(ends_on, MyApp.Clock.today()) != :lt

test "a subscription ending in the future is active" do
  now = freeze_clock!(~U[2026-03-10 12:00:00Z])
  subscription = insert(:subscription, ends_on: now |> DateTime.to_date() |> Date.add(30))
  assert Subscriptions.active?(subscription)
end
```

### Make every today helper read the clock

**Symptom.** Frozen-clock tests fail only when CI runs near midnight in some time zone.

**Cause.** A helper that computes "today" in a local time zone reads the real clock, so it
disagrees with the frozen clock the rest of the test uses.

**Rule.** Derive local dates from the same clock as the rest of the app.
`CredoSnowplow.DirectWallClockRead` checks the time source regardless of the helper's name.

Bad:

```elixir
def local_date(time_zone), do: time_zone |> DateTime.now!() |> DateTime.to_date()
```

Good:

```elixir
def local_date(time_zone), do: MyApp.Clock.utc_now() |> DateTime.shift_zone!(time_zone) |> DateTime.to_date()
```

### Freeze the whole clock through one helper

**Symptom.** A frozen-clock test fails on some days: the code saw the frozen time in one place and
the real date in another.

**Cause.** The test stubbed one clock function (`utc_now`) and left the others (`today`) real, or
wrote a stub that returns the wall clock and so freezes nothing.

**Rule.** Derive every clock callback from the same instant. A shared freeze helper is one
way to do this. Configure `CredoSnowplow.PartialClockStub` with the actual callback names and
arities, for example `clock_callbacks: [utc_now: 0, today: 0]`. It checks each test, setup or
function independently. `CredoSnowplow.PassthroughClockStub` catches callbacks that simply
return wall time.

Bad:

```elixir
setup do
  Mox.stub(MyApp.ClockMock, :utc_now, fn -> ~U[2026-03-10 23:30:00Z] end)
  Mox.stub(MyApp.ClockMock, :today, &Date.utc_today/0)
  :ok
end
```

Good:

```elixir
setup do
  freeze_clock!(~U[2026-03-10 23:30:00Z])
  :ok
end
```

### Bind frozen time in PostgreSQL queries

`CredoSnowplow.PostgreSQLClockAfterFreeze` checks literal `fragment` expressions after the configured one-argument `freeze_helper` in the same block. Set `freeze_helper_module` for a qualified or explicitly imported helper. List `repo_modules` to inspect literal SQL through those repos and `Ecto.Adapters.SQL`.

A token expiring five minutes after a frozen instant can already be expired according to PostgreSQL. Replace `fragment("now()")`, `CURRENT_TIMESTAMP` or `CURRENT_DATE` with the corresponding bound application time or date.

```elixir
freeze_clock!(frozen)
now = MyApp.Clock.utc_now()
active = from t in Token, where: t.expires_at > ^now
```

Scope this check to PostgreSQL tests using Ecto fragments. It skips dynamic SQL, separate setup callbacks and queries hidden in helper functions. It cannot determine whether a constructed query is executed.

### Never mix a frozen clock with the wall clock

**Symptom.** Under a frozen clock, fixtures sometimes fall on the wrong side of a boundary.

**Cause.** The test froze the clock but built fixtures from the real date.

**Rule.** A test file that freezes the clock does not read the wall clock anywhere. Derive every
time from the frozen instant. `CredoSnowplow.MixedFrozenAndWallClock` recognizes the configured helper, mock or both.

Bad:

```elixir
test "upcoming events exclude past ones" do
  freeze_clock!(~U[2026-03-10 12:00:00Z])
  insert(:event, starts_at: DateTime.add(DateTime.utc_now(), 3600))
  assert [_event] = Events.upcoming()
end
```

Good:

```elixir
test "upcoming events exclude past ones" do
  now = freeze_clock!(~U[2026-03-10 12:00:00Z])
  insert(:event, starts_at: DateTime.add(now, 3600))
  assert [_event] = Events.upcoming()
end
```

### Pin the time behind unique job conflicts

**Symptom.** A test that inserts the same Oban job twice and expects the second to conflict fails
now and then.

**Cause.** Oban Pro's Smart engine builds the unique key for a finite period from an epoch-aligned
time bucket of the job's `inserted_at`, which defaults to the current time. Two inserts that land on
either side of a bucket boundary get different keys and the expected conflict never happens. Jobs
with `period: :infinity` have no bucket and are not affected.

**Rule.** A test that expects a unique-job conflict pins the timestamp the uniqueness check reads,
giving both inserts the same instant. Scope `CredoSnowplow.ObanUniqueConflictWithoutPinnedTime`
to tests for workers that use these buckets. The check recognizes conflict assertions in
the test source and cannot infer the configured engine or uniqueness period.

Bad:

```elixir
test "a second sync for the same account conflicts" do
  {:ok, _first} = Oban.insert(MyApp.SyncWorker.new(%{account_id: 1}))
  {:ok, second} = Oban.insert(MyApp.SyncWorker.new(%{account_id: 1}))
  assert second.conflict?
end
```

Good:

```elixir
test "a second sync for the same account conflicts" do
  at = MyApp.Clock.utc_now()
  {:ok, _first} = Oban.insert(pinned_job(%{account_id: 1}, at))
  {:ok, second} = Oban.insert(pinned_job(%{account_id: 1}, at))
  assert second.conflict?
end

defp pinned_job(args, at) do
  args
  |> MyApp.SyncWorker.new()
  |> Ecto.Changeset.put_change(:inserted_at, at)
end
```

## Shared rows and database locks

With the Ecto SQL sandbox, every test runs inside a transaction that is rolled back when the test
ends. Postgres holds row locks, unique-index locks and table locks until that rollback. When two
async tests touch the same key or table, one waits for the other to finish. The wait shows up as a
timeout (`57014`, query canceled) or a deadlock (`40P01`), on a test that did nothing wrong.

### Keep full seeds out of async tests

**Symptom.** Unrelated async tests time out (`57014`) whenever the seed smoke test runs.

**Cause.** Full seeds write fixed unique keys inside the async test's open transaction, so every
concurrent writer of those keys waits until that test ends.

**Rule.** Run full seeds synchronously. `CredoSnowplow.SeedsInAsyncTest` recognizes seed
scripts under `priv/repo*/`. To check the calls below, set `seeds_module: MyApp.Seeds`
and `seed_function: :run` together.

Bad:

```elixir
defmodule MyApp.SeedsTest do
  use MyApp.DataCase, async: true

  test "seeds run" do
    assert :ok = MyApp.Seeds.run()
  end
end
```

Good:

```elixir
defmodule MyApp.SeedsTest do
  use MyApp.DataCase, async: false

  test "seeds run" do
    assert :ok = MyApp.Seeds.run()
  end
end
```

### Keep schema changes and table locks out of async tests

**Symptom.** Tests on one table time out (`57014`) or deadlock (`40P01`) while a specific file runs.

**Cause.** `ALTER TABLE`, `TRUNCATE`, `LOCK TABLE`, `DROP` and similar take table-wide locks that
the sandbox holds until the test rolls back.

**Rule.** Schema and table-lock SQL is not allowed in `async: true` files. Delete only the rows the
test owns, or move the test to a sync file. Check: `CredoSnowplow.DdlInAsyncTest`.

Bad:

```elixir
setup do
  Repo.query!("TRUNCATE events")
  :ok
end
```

Good:

```elixir
setup %{account: account} do
  Repo.delete_all(from e in Event, where: e.account_id == ^account.id)
  :ok
end
```

### Isolate tests that run migrations

**Symptom.** Tests across the suite fail with lock timeouts or with missing or extra columns while
one test file is running.

**Cause.** Running a migration against a shared test database can lock tables or change the
schema while other tests are using it.

**Rule.** Test application behavior against the migrated schema. If the migration itself
needs a test, run it against a separate disposable database.

Bad:

```elixir
test "adds the status column" do
  Ecto.Migrator.up(Repo, 20_260_101_000_000, MyApp.Repo.Migrations.AddStatusToOrders)
  assert %{rows: [[1]]} = Repo.query!("SELECT 1 FROM information_schema.columns WHERE column_name = 'status'")
end
```

Good:

```elixir
test "orders default to pending" do
  order = insert(:order)
  assert Repo.reload!(order).status == :pending
end
```

### Derive advisory lock keys from the record

**Symptom.** Tests of unrelated records time out (`57014`) on the same `SELECT pg_advisory_xact_lock`.

**Cause.** A transaction-level advisory lock is held until the transaction ends, which in a sandbox
test is the end of the test. With a constant key, every concurrent test serializes on it.

**Rule.** When locking a single record, derive the key from that record. A constant key
can be appropriate for deliberately global coordination. Check: `CredoSnowplow.ConstantAdvisoryLock`.

Bad:

```elixir
Repo.query!("SELECT pg_advisory_xact_lock(42)")
```

Good:

```elixir
Repo.query!("SELECT pg_advisory_xact_lock($1)", [:erlang.phash2({:invoice, invoice.id})])
```

### Keep sequence resets out of shared databases

**Symptom.** An insert fails with a duplicate primary key after another test resets a sequence.

**Cause.** PostgreSQL makes changes from `setval` visible to other sessions immediately.
Rolling back the sandbox transaction leaves the sequence at its new position.

```elixir
Repo.query!("SELECT setval('invoices_id_seq', 1, false)")
```

**Rule.** Use the ID returned by each insert. Run deliberate sequence resets in an isolated
database. Configure `CredoSnowplow.PostgreSQLSequenceReset` with `repo_modules: [Acme.Repo]`
to report literal SQL calling `setval` on shared repos, including in synchronous tests.

### Keep session advisory locks out of pooled connections

**Symptom.** An advisory lock request times out after the test that acquired the lock has ended.

**Cause.** A session lock stays with the database connection when the sandbox rolls back.
Other connections can keep waiting while that connection sits idle in the pool.

**Rule.** Use a transaction lock when the lock should end at rollback.

```elixir
Repo.query!("SELECT pg_advisory_xact_lock($1)", [invoice.id])
```

For intentional session locks, guarantee release on the same connection. Configure
`CredoSnowplow.PostgreSQLSessionAdvisoryLock` with `repo_modules: [Acme.Repo]` to flag
`pg_advisory_lock`, `pg_try_advisory_lock` and their shared variants in literal SQL.
It reports acquisitions even when cleanup is present. Exclude files that deliberately
exercise session locking on isolated connections.

### Commit outside the sandbox only through a cleanup helper

**Symptom.** A test that counts a whole table sees extra rows, depending on which tests ran first.

**Cause.** Race tests commit rows outside the sandbox (with `Ecto.Adapters.SQL.Sandbox.unboxed_run/2`)
so two processes can see them. Those rows outlive the test.

**Rule.** Use a wrapper for committed writes and arrange cleanup for those rows, including
any changes made by triggers. `CredoSnowplow.NoRawUnboxedRun` flags direct calls. Set
`commit_helper_module: MyApp.RaceHelpers` and `commit_helpers: [:commit!]` to also flag
the example wrapper in async tests. The check cannot verify cleanup.

Bad:

```elixir
account = Ecto.Adapters.SQL.Sandbox.unboxed_run(Repo, fn -> Repo.insert!(%Account{name: "race"}) end)
```

Good:

```elixir
account = MyApp.RaceHelpers.commit!(fn -> Repo.insert!(%Account{name: "race"}) end)
on_exit(fn -> MyApp.RaceHelpers.commit!(fn -> Repo.delete!(account) end) end)
```

### Never reuse a literal unique value across async files

**Symptom.** A test that inserts a user sometimes takes seconds or times out (`57014`).

**Cause.** Concurrent tests insert the same email, subdomain or slug into a uniquely indexed column.
The second insert waits on the unique index until the first test's transaction ends.

**Rule.** Generate a distinct value per test execution. Two async modules can run together
even if they share a file. On Elixir 1.18 and later, a single test can run concurrently
with itself under different parameter sets.

`CredoSnowplow.ExMachinaAndEctoUniqueValueCollision` compares integer and string literals
only for configured fields. List primary keys explicitly, just like other unique fields.
It recognizes explicit `async: true` and multiple parameter sets in a literal list such as
`parameterize: [%{lang: :en}, %{lang: :fr}]`. An explicit shared literal `group:` serializes
modules and parameter sets. Ordinary tests in the same module also run serially.

For the factory below, set `unique_fields: %{"user" => [:email]}` if email is unique.
This also covers `Repo.insert_all(User, [%{email: "bob@example.com"}])`. For inserts
into an explicit table such as `"users"`, map the factory to that table with
`owner_tables` and configure `unique_fields` under the table name.

Bad:

```elixir
user = insert(:user, email: "bob@example.com")
```

Good:

```elixir
user = insert(:user, email: "user#{System.unique_integer([:positive])}@example.com")
```

### Allow gaps in generated ids

`CredoSnowplow.ExMachinaAndEctoConsecutiveSequenceValues` tracks two local bindings from the same ExMachina-style factory or the same schema and configured Ecto repo. For `sequence_fields: %{"invoice" => [:id]}`, it flags `assert b.id == a.id + 1` after two `insert(:invoice)` calls. For `Repo.insert!(%Invoice{})`, also list the repo in `repo_modules`.

Concurrent inserts and rolled-back transactions can consume sequence values. Use each returned ID directly. The check skips explicit values, unknown attributes and fields outside the configuration. It treats local `insert` and `insert!` calls with a factory atom as factory inserts. Scope it to tests using that convention.

### Never insert a fixed id in an async test

**Symptom.** Same as above, on the primary key.

**Cause.** One test inserts a fixed id that a database sequence gives to another test.
Whether they collide depends on the sequence position and test timing.

**Rule.** An async test lets the database assign ids. `CredoSnowplow.ExMachinaAndEctoFixedSequenceValue`
checks fixed non-negative integers in ExMachina-style inserts, Ecto struct inserts and
literal rows in `Repo.insert_all`. For the example below, set `sequence_fields: %{"plan" => [:id]}`
if the database generates plan IDs with a non-negative integer sequence.

Bad:

```elixir
plan = Repo.insert!(%Plan{id: 1, name: "basic"})
```

Good:

```elixir
plan = Repo.insert!(%Plan{name: "basic"})
```

### Never fold a unique integer into a small range

**Symptom.** Unique constraint errors or lock waits on values that were meant to be unique.

**Cause.** `rem(System.unique_integer(), n)` turns a unique counter into a small range, and values
in a small range collide across concurrent tests.

**Rule.** Use the unique integer as it is. If a column needs a bounded value, do not make it unique
in tests. Check: `CredoSnowplow.RemOfUniqueInteger`.

Bad:

```elixir
code = "SCH-#{rem(System.unique_integer([:positive]), 1000)}"
```

Good:

```elixir
code = "SCH-#{System.unique_integer([:positive])}"
```

### Seed shared reference rows once

**Symptom.** Lock waits or unique errors on reference data such as countries, plans or roles.

**Cause.** Two async files both miss a shared reference row and both insert the same key inside their
transactions.

**Rule.** Seed shared reference rows once before the suite, outside the sandbox (in
`test/test_helper.exs`, before the sandbox goes into manual mode). Read them with `Repo.get_by!`
so a missing seed fails immediately. Set `catalog_schemas` on
`CredoSnowplow.GetOrInsertSharedReferenceRow` to include the schemas shared by your tests.

Bad:

```elixir
country = Repo.get_by(Country, code: "US") || Repo.insert!(%Country{code: "US"})
```

Good:

```elixir
country = Repo.get_by!(Country, code: "US")
```

### Leave sandbox checkout and mode to the case template

**Symptom.** Ownership errors (`cannot find ownership process`) or lock waits in tests that use the
database from more than one process.

**Cause.** Shared mode is global, so concurrent tests end up on one connection. A direct
checkout can also interfere with a case template that manages the connection owner.
Passing `sandbox: false` to `Sandbox.checkout` or `Sandbox.start_owner!` disables
transaction wrapping, so writes can survive the test even if the owner stops.

**Rule.** Keep the sandbox private in async tests. Other processes get access through
`Sandbox.allow/3` or the `$callers` chain. `CredoSnowplow.SandboxModeInAsyncTest` checks
shared mode, unboxed execution and disabled transactions. Set `check_checkout: true` to reserve
checkout for the case template.

Bad:

```elixir
setup do
  :ok = Ecto.Adapters.SQL.Sandbox.checkout(Repo)
  Ecto.Adapters.SQL.Sandbox.mode(Repo, {:shared, self()})
  :ok
end
```

Good:

```elixir
use MyApp.DataCase, async: true
```

### Wait for the supervised writer before reading

`CredoSnowplow.TaskSupervisorFileRead` checks an immediate assertion on `File.read` or `File.read!` after a supervised child writes the same path variable or literal. It recognizes a single direct `File.write` or `File.write!` call in an anonymous function. Set `file_writers: [{Export, :write!, 1}]` to include a project writer that takes the path first.

Starting the child only confirms startup. Await the task or send confirmation after a successful write.

```elixir
task = Task.Supervisor.async(ExportSupervisor, fn -> Export.write!(path) end)
Task.await(task)
assert File.read!(path) == content
```

### Run background work under a supervisor

**Symptom.** `DBConnection.Error: owner #PID<...> exited` after a test has finished, sometimes
failing the next test.

**Cause.** `Task.start/1` or `spawn/1` starts work no one waits for. It keeps using the database
after the test, which owned the connection, has exited.

**Rule.** No `Task.start` or `spawn`. Background work runs under a task supervisor, and tests wait
for its children through one drain helper before they end. Check: `CredoSnowplow.NoBareTaskStart`.

Bad:

```elixir
Task.start(fn -> Mailer.deliver(email) end)
```

Good:

```elixir
Task.Supervisor.start_child(MyApp.TaskSupervisor, fn -> Mailer.deliver(email) end)
```

## Assertions that match by accident

A short string turns up inside a random token, an id or a timestamp.

### Pin the expected event before receiving

`CredoSnowplow.PhoenixPubSubUnpinnedEvent` checks async modules with a literal subscription in the same block. Set `shared_events: %{"exports" => [:exported]}` only for shared topic and event pairs where the test should select a specific event. Leave intentional first-event assertions out of scope.

Checking `assert id == user.id` after binding `id` in `assert_receive {:exported, id}` may consume another test’s event. Bind the expected value first so the mailbox can skip unrelated events.

```elixir
Phoenix.PubSub.subscribe(App.PubSub, "exports")
expected_id = user.id
Export.start(user)
assert_receive {:exported, ^expected_id}, 1_000
```

### Never refute a short literal against a whole page

**Symptom.** `refute html =~ "Bob"` fails once in a few hundred runs. So does
`refute inspect(result) =~ "42"`.

**Cause.** Three letters appear by chance in a CSRF or session token, and a short number in an id
or a timestamp. Rendered pages, inspected structs, email bodies and logs are full of both.

**Rule.** Never refute a short word or short number against a whole rendered page, inspected term,
email body or log. Refute a specific element, or a value long and distinctive enough not to occur
by chance. Check: `CredoSnowplow.RefuteShortLiteralMatch`.

Bad:

```elixir
refute render(view) =~ "Bob"
```

Good:

```elixir
refute has_element?(view, "#member-#{bob.id}")
```

## LiveView and background work

### Wait for async work through one checked helper

**Symptom.** A test fails on a loaded CI runner because the async section had not loaded yet, or
passes although the async work crashed.

**Cause.** `render_async/2` waits for `ExUnit`'s `assert_receive_timeout` by default (100 ms unless
configured). It returns whatever is rendered, including the failed branch of an
`assign_async/3` result.

**Rule.** Wait for async assigns through one project helper (for example `render_async!/2`; it is
not part of `Phoenix.LiveViewTest`) that waits at least a second and fails when the async work
failed. Check: `CredoSnowplow.UncheckedRenderAsync`.

Bad:

```elixir
{:ok, view, _html} = live(conn, ~p"/reports")
assert render_async(view) =~ "Total"
```

Good:

```elixir
{:ok, view, _html} = live(conn, ~p"/reports")
assert render_async!(view) =~ "Total"
```

### Wait for a cast to finish before asserting

`CredoSnowplow.GenServerCastWithoutBarrier` looks at the statement immediately after `GenServer.cast/2`. Configure only the protocols used by the files in scope.

- With `reply_tags: [export: :exported]`, a cast carrying `{:export, self()}` followed by `assert_received {:exported, _}` checks the mailbox too soon. Use `assert_receive` and pin the operation ID if the reply includes one.
- With `ets_write_tags: [:populate_cache]`, a cast carrying `{:populate_cache, table}` followed by an assertion on `:ets.lookup(table, key)` can read stale data. Wait for a message sent after the write.

A cast only confirms dispatch. An intervening statement ends the check, so verify that your synchronization actually covers the write.

### Never wait less than one second

**Symptom.** A message assertion or a task wait times out on a loaded runner and passes on a rerun.

**Cause.** Work in another process can take longer than a short timeout under load.

**Rule.** `CredoSnowplow.ShortBarrierTimeout` checks explicit waits on `assert_receive`,
`assert_redirect`, `assert_patch`, `assert_push_event`, `render_async`, `Task.await` and
`Task.await_many`. The minimum defaults to 1,000 ms. Adjust `min_timeout` to suit your runners.
For ExUnit message assertions, raise the default in `test/test_helper.exs` with
`ExUnit.start(assert_receive_timeout: 1_000)`. Task waits have their own default.
Use `catch_exit` when explicitly testing a task timeout.

Bad:

```elixir
assert_receive {:export_ready, _path}, 200
```

Good:

```elixir
assert_receive {:export_ready, _path}, 1_000
```

### Wait for a confirmed action before reading its effects

**Symptom.** After submitting a confirm dialog, the test sometimes finds no row, no audit log entry
or no queued job.

**Cause.** When a confirmation handler queues an action, the form submission can return
before the action finishes.

**Rule.** Wait for a signal that the action has completed before reading the database or
the job queue. In this example, the LiveView redirects after it archives the project.

Bad:

```elixir
view |> form("#confirm-archive") |> render_submit()
assert Repo.get!(Project, project.id).archived
```

Good:

```elixir
view |> form("#confirm-archive") |> render_submit()
assert_redirect(view, ~p"/projects")
assert Repo.get!(Project, project.id).archived
```

### Never start a bare task in a LiveView

**Symptom.** A test passes, and a later test fails, or a real external service gets a call from CI.

**Cause.** A LiveView started a bare `Task` that outlived the test, lost its mocks with it and
reached the real service.

**Rule.** LiveViews run background work with `start_async/3` or `assign_async/3`, never a bare
`Task`. Tests can then wait for it with `render_async`. Check: `CredoSnowplow.NoBareTaskInLiveView`.

Bad:

```elixir
def handle_event("invite", %{"emails" => emails}, socket) do
  Task.start(fn -> Invites.send_all(emails) end)
  {:noreply, socket}
end
```

Good:

```elixir
def handle_event("invite", %{"emails" => emails}, socket) do
  {:noreply, start_async(socket, :invite, fn -> Invites.send_all(emails) end)}
end

def handle_async(:invite, {:ok, sent}, socket) do
  {:noreply, assign(socket, :sent, sent)}
end
```

### Never end a LiveView test with an expectation pending

**Symptom.** A Mox expectation is reported unmet in some runs, or the mock is called after the
test ended.

**Cause.** The test ended right after `live(conn, path)` mounted the page, while the work that
satisfies the expectation was still running.

**Rule.** A test that sets a Mox `expect` and mounts a LiveView waits for the expected call (a
message from the expectation, or `render_async`) before it ends. Check: `CredoSnowplow.LiveViewEndsWithPendingExpect`.

Bad:

```elixir
test "mounting sends the welcome email", %{conn: conn} do
  expect(MyApp.MailerMock, :deliver, fn _email -> {:ok, %{}} end)
  {:ok, _view, _html} = live(conn, ~p"/welcome")
end
```

Good:

```elixir
test "mounting sends the welcome email", %{conn: conn} do
  test_pid = self()
  expect(MyApp.MailerMock, :deliver, fn email ->
    send(test_pid, {:delivered, email})
    {:ok, %{}}
  end)
  {:ok, _view, _html} = live(conn, ~p"/welcome")
  assert_receive {:delivered, _email}, 1_000
end
```

### Monitor the worker before requesting shutdown

`CredoSnowplow.ProcessMonitorAfterStop` checks three consecutive statements when `stop_messages: [:stop]` identifies a project shutdown request. If the worker exits between `send(pid, :stop)` and `Process.monitor(pid)`, the monitor can report `:noproc`. A longer receive timeout cannot recover the original exit reason.

```elixir
ref = Process.monitor(pid)
send(pid, :stop)
assert_receive {:DOWN, ^ref, :process, ^pid, :normal}, 1_000
```

The check requires a pinned reference and PID and a literal exit reason other than `:noproc`.

### Wait on the event, never sleep

**Symptom.** A test with `Process.sleep(500)` fails on a loaded runner.

**Cause.** A sleep assumes the work finishes in N milliseconds. Sometimes it does not.

**Rule.** No sleeps in tests. Wait on the thing that finishes: a message, a broadcast, a monitor, a
redirect or `render_async`. Check: `CredoSnowplow.NoSleepInTests`.

Bad:

```elixir
Exports.start(account)
Process.sleep(500)
assert Repo.get_by!(Export, account_id: account.id).status == :done
```

Good:

```elixir
Phoenix.PubSub.subscribe(MyApp.PubSub, "exports:#{account.id}")
Exports.start(account)
assert_receive {:export_done, _export}, 1_000
assert Repo.get_by!(Export, account_id: account.id).status == :done
```

## Ordering and randomness

The same data comes back in a different order, or the test data changes on every run.

### Sort directory listings before comparison

**Symptom.** An export test passes locally but reports the same files in a different order on CI.

**Cause.** `File.ls` and `File.ls!` return filenames in filesystem order, which can change
with the filesystem or file creation history.

**Rule.** Sort names before comparing them to a fixed list. `CredoSnowplow.FileLsOrderAssertion`
checks multi-entry list assertions, including `{:ok, names}` results from `File.ls`.

```elixir
# Fragile
assert File.ls!(out_dir) == ["a.csv", "b.csv"]

# Stable
assert Enum.sort(File.ls!(out_dir)) == ["a.csv", "b.csv"]
```

### Compare unordered task results by value

**Symptom.** Two successful results sometimes trade places in a test.

**Cause.** With `ordered: false`, `Task.async_stream` can emit the second result first.

**Rule.** Keep the default ordered delivery when input order matters. Otherwise sort both
lists before comparison. `CredoSnowplow.TaskAsyncStreamOrderAssertion` checks fixed-order
assertions on `Enum.to_list` results with explicit `ordered: false`. It skips literal
`max_concurrency: 1`. Both ordering checks follow simple bindings within the same block.

```elixir
results = Task.async_stream([a, b], &fetch/1, ordered: false) |> Enum.to_list()

# Fragile
assert results == [{:ok, a}, {:ok, b}]

# Stable
assert Enum.sort(results) == Enum.sort([{:ok, a}, {:ok, b}])
```

### Break ties when ordering by a timestamp

**Symptom.** "The latest row" is sometimes the wrong one.

**Cause.** Rows written in the same second (or microsecond) have no defined order between them.

**Rule.** An `order_by` on a timestamp alone gets a tie-breaker such as the id. Check: `CredoSnowplow.OrderByWithoutTieBreaker`.

Bad:

```elixir
from e in Event, order_by: [desc: e.inserted_at], limit: 1
```

Good:

```elixir
from e in Event, order_by: [desc: e.inserted_at, desc: e.id], limit: 1
```

### Sort dates with their module

**Symptom.** A sorted list of dates puts January 31 after February 1.

**Cause.** `Enum.sort/1` compares `Date` and `DateTime` structs as plain maps, field by field in
key order, so the day is compared before the month.

**Rule.** Sort dates and datetimes with their module (`Enum.sort(dates, Date)`,
`Enum.sort_by(list, & &1.at, DateTime)`). A hand-written sorter calls `compare/2`, `before?/2` or
`after?/2`. Check: `CredoSnowplow.StructTermSort`.

Bad:

```elixir
Enum.sort_by(invoices, & &1.due_on)
```

Good:

```elixir
Enum.sort_by(invoices, & &1.due_on, Date)
```

### Order inside SQL aggregates

**Symptom.** An aggregated list comes back in a different order between runs.

**Cause.** `array_agg`, `string_agg` and `json_agg` return elements in whatever order the query
plan produced them.

**Rule.** When order matters, put `ORDER BY` inside the aggregate call. This also applies
to `jsonb_agg`.
Check: `CredoSnowplow.ArrayAggWithoutOrder`.

Bad:

```elixir
select: {t.id, fragment("array_agg(?)", m.name)}
```

Good:

```elixir
select: {t.id, fragment("array_agg(? ORDER BY ?, ?)", m.name, m.name, m.id)}
```

### Order rows before comparing positions

`CredoSnowplow.EctoRepoAllOrderAssertion` checks direct equality and match assertions on `Repo.all(from i in Invoice, ...)` for repos listed in `repo_modules`. It requires a visible schema or literal table, no `order_by` clause and at least two distinguishable list positions. For example, `assert [^a, ^b] = Repo.all(from i in Invoice)` relies on database order.

Use a deterministic `order_by` including a unique tie-breaker or compare results without depending on order. Review query variables, helpers and repo callbacks separately because the final SQL can differ from the visible query.

### Never pick a row by position from an unordered query

**Symptom.** "The second row" is sometimes a different row.

**Cause.** A query without `ORDER BY` returns rows in no defined order.

**Rule.** A test that picks a row by position orders the query first, by time and then by id.
Review indirect queries and uses of a row after a list match. The [positional assertion check](#order-rows-before-comparing-positions) covers direct assertions.

Bad:

```elixir
[_first, second | _rest] = Repo.all(from a in AuditLog, where: a.account_id == ^account.id)
assert second.action == "archived"
```

Good:

```elixir
query = from a in AuditLog, where: a.account_id == ^account.id, order_by: [asc: a.inserted_at, asc: a.id]
[_first, second | _rest] = Repo.all(query)
assert second.action == "archived"
```

### Keep factories deterministic

**Symptom.** A test fails on one seed and passes on the next, and the failure is about data the
test never set.

**Cause.** A factory picks a value at random, so the code takes a different branch on each run.

**Rule.** Factories and test support modules set fixed defaults. A test that needs another value
passes it explicitly. Check: `CredoSnowplow.NoRandomFactoryValues`.

Bad:

```elixir
def subscription_factory do
  %Subscription{status: Enum.random([:active, :paused, :cancelled])}
end
```

Good:

```elixir
def subscription_factory do
  %Subscription{status: :active}
end
```

### Pin the seed of any random pick in a test

**Symptom.** A failure cannot be reproduced, even with the same `--seed`.

**Cause.** ExUnit seeds `:rand` in each test from the run seed, so `Enum.random/1` in the test
process replays with `--seed`. Values from `:crypto`, from other processes or from `setup_all` do
not, and seeded picks still change with every new seed.

**Rule.** A test does not pick data at random unless it pins the seed in the test itself. Prefer
one explicit test per case. Check: `CredoSnowplow.UnseededRandomInTest`.

Bad:

```elixir
test "charges any payment method" do
  method = Enum.random([:card, :bank_transfer])
  assert {:ok, _charge} = Billing.charge(insert(:invoice), method)
end
```

Good:

```elixir
test "charges a card" do
  assert {:ok, _charge} = Billing.charge(insert(:invoice), :card)
end

test "charges a bank transfer" do
  assert {:ok, _charge} = Billing.charge(insert(:invoice), :bank_transfer)
end
```

## Global state

One test changes something global, and another test, running beside it or after it, sees the
change.

### Never assert an empty or exact log capture in async tests

**Symptom.** `assert capture_log(fun) == ""` fails when another test logs at the same time.

**Cause.** In `async: true` modules, `ExUnit.CaptureLog` may also capture messages from other
tests.

**Rule.** In async tests, avoid comparing the entire capture to a string or asserting an exact
line count. Match a message distinctive to this test with `=~`. Check: `CredoSnowplow.EmptyCaptureWithAsync`.

Bad:

```elixir
assert capture_log([format: "$message"], fn -> Billing.charge(invoice) end) == "paid invoice 42"
```

Good:

```elixir
assert capture_log(fn -> Billing.charge(invoice) end) =~ "paid invoice #{invoice.id}"
```

### Never change the global log level

**Symptom.** Log captures in other tests come back empty, or unrelated tests flood the output.

**Cause.** `Logger.configure(level: ...)` changes the level for the whole VM.
`Logger.put_module_level/2` and `:logger.set_module_level/2` affect every process logging
through the selected modules. Restoring the level on exit still leaves a window for overlap.

**Rule.** Use `Logger.put_process_level(self(), level)` to quiet the test process.
If a test needs a module override, run it synchronously and restore the previous setting
on exit. Check: `CredoSnowplow.GlobalLoggerLevel`.

Bad:

```elixir
use ExUnit.Case, async: true

setup do
  Logger.put_module_level(MyApp.Billing, :error)
  on_exit(fn -> Logger.delete_module_level(MyApp.Billing) end)
  :ok
end
```

Good:

```elixir
setup do
  Logger.put_process_level(self(), :error)
  :ok
end
```

### Replace module-swapping mocks with Mox

**Symptom.** A crash in the mock library while restoring a module, often only under `--cover`.

**Cause.** `Mock` and `:meck` replace a module for every process in the VM. A late caller from
another test hits the replacement or crashes the restore.

**Rule.** Keep module replacement out of async tests. `CredoSnowplow.MockWithAsync`
checks for imports of Mock. Teams moving away from module replacement can use
`CredoSnowplow.NoNewMockImport` to flag new uses in synchronous tests too. One alternative
is to put a behaviour in front of the dependency and mock it with Mox.

Bad:

```elixir
with_mock HTTPClient, get: fn _url -> {:ok, %{status: 200}} end do
  assert {:ok, _rates} = Rates.fetch()
end
```

Good:

```elixir
expect(MyApp.HTTPClientMock, :get, fn _url -> {:ok, %{status: 200}} end)
assert {:ok, _rates} = Rates.fetch()
```

### Give each test its own Agent

`CredoSnowplow.SetupAllSharedAgent` compares direct Agent accesses in different tests that destructure the same context key. It recognizes a supervised Agent or a successful `Agent.start_link` or `Agent.start` binding immediately before the context is returned.

An update can change what a later test reads even when the module runs synchronously. Use per-test setup to give each test an independent cache.

```elixir
setup do
  %{cache: start_supervised!({Agent, fn -> %{} end})}
end
```

Enable this policy for tests that expect fresh state. It skips indirect fixtures and accesses hidden in helpers.

### Never write global state in async files

**Symptom.** A test fails only when another test runs at the same time.

**Cause.** An async test writes application env, system env, `:persistent_term` or a registered
name, and every concurrent test sees it.

**Rule.** No writes to global state in `async: true` files. Pass the value in as an argument or an
option, or move the test to a sync file that restores it. Checks: `CredoSnowplow.GlobalStateWithAsync`,
`CredoSnowplow.PutEnvWithAsync`, `CredoSnowplow.FunWithFlagsWriteWithAsync`.

`File.cd/1` and `File.cd!/1,2` change the working directory for the whole VM. Other tests can
resolve relative paths against the wrong directory even during a callback. Use absolute paths
or pass `cd:` to `System.cmd/3`.

Two concurrent calls to `:ets.new(:prices, [:named_table, :private])` can collide because
`:private` controls table access while the name remains shared. Omit `:named_table` and pass
the table ID. For Agents and GenServers, pass the PID or use a unique registry key.

`GlobalStateWithAsync` compares literal named ETS tables and local process names across
concurrent test modules and parameter sets. A single registration can collide with itself
when multiple parameter sets run concurrently. Run Credo on the full test suite to find
collisions across files.

Closing a socket or detaching a handler in `on_exit` still allows two tests to use
the same resource at the same time. The check also compares these resources across
concurrent tests.

- **Temporary files.** Two calls to `File.write/2,3` or `File.write!/2,3` can overwrite
  each other’s data. The check recognizes `Path.join(System.tmp_dir!(), "report.csv")`
  directly or through a simple variable in the same block. Use `@tag :tmp_dir` and
  `Path.join(context.tmp_dir, "report.csv")` to give each test its own file.
- **TCP listeners.** Repeated nonzero ports in `:gen_tcp.listen/2` can fail with
  `:eaddrinuse`. The check compares literal binds in the same address family, including
  wildcard addresses. It skips dynamic binds and explicit port sharing. Bind port `0`
  and read the assigned port with `:inet.sockname/1`.
- **Telemetry handlers.** `:telemetry.attach/4` and `:telemetry.attach_many/4` share
  handler IDs even when they subscribe to different events. Repeating a literal ID
  can return `{:error, :already_exists}`. Use `id = make_ref()` for each registration
  and `on_exit(fn -> :telemetry.detach(id) end)` for cleanup.

For flags stored in shared rows, scope updates to a distinct actor with `for_actor:`
or keep global and group writes in synchronous tests. Set `flag_module` for a wrapper
that exposes `enable`, `disable` and `clear`.

Bad:

```elixir
Application.put_env(:my_app, :strict_mode, true)
assert {:error, :invalid} = Orders.place(cart)
```

Good:

```elixir
assert {:error, :invalid} = Orders.place(cart, strict_mode: true)
```

### Restore every environment write after the test

**Symptom.** A test fails only when it runs after a specific test in seed order.

**Cause.** A test changes application or system env and leaves the new value behind.

**Rule.** Restore the previous value in the same test or its per-test `setup`, deleting the key
when it was unset. Use unnamed `on_exit/1` callbacks or distinct IDs for separate cleanups.
A second `on_exit/2` registration with the same ID replaces the first one. Cleanup in another
test or in `setup_all` cannot isolate individual tests. Async writes also violate the rule above.
Check: `CredoSnowplow.EnvWriteWithoutRestore`.

Bad:

```elixir
setup do
  Application.put_env(:my_app, :strict_mode, true)
  :ok
end
```

Good:

```elixir
setup do
  previous = Application.fetch_env(:my_app, :strict_mode)
  Application.put_env(:my_app, :strict_mode, true)
  on_exit(fn -> restore_env(:my_app, :strict_mode, previous) end)
  :ok
end

defp restore_env(app, key, {:ok, value}), do: Application.put_env(app, key, value)
defp restore_env(app, key, :error), do: Application.delete_env(app, key)
```

### Set the Mix shell only through a restoring helper

**Symptom.** Mix task tests in later files print to the terminal, or wait for messages that never
come.

**Cause.** `Mix.shell/1` is global. A file set it to `Mix.Shell.Process` and never put it back.

**Rule.** Use a helper that restores the previous shell in `on_exit`.
`CredoSnowplow.MixShellOutsideHelper` flags direct writes even when paired with a restore.
Keep the helper implementation outside the checked test files.

Bad:

```elixir
setup do
  Mix.shell(Mix.Shell.Process)
  :ok
end
```

Good:

```elixir
# test/support/shell_helpers.ex
defmodule MyApp.ShellHelpers do
  def use_process(_context) do
    previous = Mix.shell()
    Mix.shell(Mix.Shell.Process)
    ExUnit.Callbacks.on_exit(fn -> Mix.shell(previous) end)
    :ok
  end
end

# In the test module
setup {MyApp.ShellHelpers, :use_process}
```

### Choose Mox and Req.Test modes from the test context

Shared mocks can let concurrent tests see each other's stubs. Use the setup callback
for the dependency you use and grant access to other processes explicitly with
`Mox.allow/3` or `Req.Test.allow/3`. Avoid shared mode in async tests.

```elixir
# For Mox
setup :set_mox_from_context

# For Req.Test
setup {Req.Test, :set_req_test_from_context}
```

### Keep the database and feature flags out of exit callbacks

**Symptom.** Ownership errors from inside `on_exit`, or resets that silently do nothing.

**Cause.** `on_exit` callbacks run in a separate process after the test process has exited. In an
async file that process has no sandbox allowance, so a database call raises
`DBConnection.OwnershipError`. In a sync file with a shared sandbox owner the call can go through.
The resets were dead code anyway: the sandbox rolls back every database write, including feature
flags stored in the database.

**Rule.** Let the sandbox roll back its own writes. For committed rows, keep cleanup inside
the callback to `Sandbox.unboxed_run` or a configured commit helper. `CredoSnowplow.OnExitDb`
still checks database calls elsewhere in the same `on_exit`, including arguments evaluated
before the wrapper runs.

Bad:

```elixir
setup do
  FeatureFlags.enable(:new_checkout)
  on_exit(fn -> FeatureFlags.disable(:new_checkout) end)
  :ok
end
```

Good:

```elixir
setup do
  FeatureFlags.enable(:new_checkout)
  :ok
end
```

## Optional team policies

These are examples for teams adopting additional safeguards. Snowplow does not install
these jobs, enforce a ticket format or decide when to rerun a test. Keep any policies
you adopt in your own project instructions and workflows.

### Run every custom check

**Symptom.** A custom check is in the repository, its tests pass, and the violations it targets
keep landing.

**Cause.** The check was never added to the lint configuration (`.credo.exs`), so it never ran.

**Option.** Compare the checks your team expects to run against the checks enabled in
`.credo.exs`. Allow deliberate opt-outs, especially for integrations your project does not use.

### Let exclusion lists only shrink

**Symptom.** A rule is "enforced", yet new code breaks it because the file it lives in was on the
list of files the check ignores.

**Cause.** A new check starts with a baseline of files that already break it. Nothing stops that
baseline from growing.

**Option.** CI compares each check's list of excluded files with the main branch and fails when a
file is added. Fixing a file removes it from the list.

### Justify every escape hatch with a ticket

**Symptom.** A flaky test "goes away" after a change, and nobody can say why it was flaky.

**Cause.** `async: false`, a skip or timeout tag, a sleep or a lint-disable comment silences the
flake for free.

**Option.** Explain exceptions so that another developer can revisit them. For projects that
track exceptions with tickets, CI can require a comment like `# TICKET-123: reason` above
a new skip or timeout tag, a sleep, a lint exception or a test marked `async: false`.

### Stress changed test files and fail closed

**Symptom.** A new flaky test passes review and CI, then fails once a week on the main branch.

**Cause.** One green run proves little. A stress job that repeats the changed files helps, but if it
skips silently on errors (no files found, a compile error, a missing database), it reports success
without having run anything.

**Option.** For every pull request, run each changed test file many times, for example with
`mix test --repeat-until-failure 50 <files>` (Elixir 1.17 or later). The job fails when it cannot
determine or run the files. Only "there are no changed test files" counts as a pass without running.

### Record flake history and script retries

**Symptom.** The same test is reported flaky again and again, each time as if new.

**Cause.** Flaky test reports carry no history, and CI retries are ad hoc, so failures that a retry
hid are lost.

**Option.** Record the frequency and run IDs of failures in each report. Script retries
and keep the results of every attempt.

### Quarantine with a ticket instead of skipping

**Symptom.** Tests skipped as "flaky" stay skipped for good, although each had a plain cause.

**Cause.** A bare skip tag records neither the reason for the skip nor who will revisit it.

**Option.** Record the cause and a plan to re-enable the test. One option is to track the
work in a ticket and tag the test with its key. For the example below, exclude the tag
in `test/test_helper.exs` with `ExUnit.start(exclude: [:quarantine])`.

Bad:

```elixir
@tag :skip
test "syncs the calendar" do
  assert {:ok, _events} = Calendar.sync(account)
end
```

Good:

```elixir
@tag quarantine: "TICKET-123"
test "syncs the calendar" do
  assert {:ok, _events} = Calendar.sync(account)
end
```

### Run quarantined tests every night

**Symptom.** Nobody knows whether a quarantined test still fails.

**Cause.** Excluded tests never run.

**Option.** Rerun excluded tests regularly. For example, a nightly CI job can run
`mix test --only quarantine` and record each result on the corresponding ticket.
