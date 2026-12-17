```text
                       _       *      .
  __________________ _/=\_        *     *
 |                  |  __ \     .    *
 |  credo_snowplow  | |__\ \___   \    * .
 |__________________|__________|===\ *  * *
___(O)__________(O)______(O)________\_*_*_*_
```

Custom [Credo](https://hexdocs.pm/credo) checks that reject known causes of flaky tests in Elixir
projects: sleeps, wall clock reads that tests cannot freeze, partial clock stubs, shared rows in
async tests and similar. It clears the flakes off your test suite before they pile up.

Use the [integration guide](guides/integrations.md) to find checks for the dependencies your
project uses. Each entry links to examples in the [flaky tests guide](guides/flaky-tests.md).

## Add it to a project that already uses Credo

1. Add the dependency next to Credo in `mix.exs` and fetch it:

   ```elixir
   {:credo_snowplow, "~> 0.3.0", only: [:dev, :test], runtime: false}
   ```

   ```bash
   mix deps.get
   ```

2. Print only the baseline checks. This skips the [opt-in checks](#opt-in-checks) for specific
   technologies, team policies and project settings.

   ```bash
   sed -n '/^ *{CredoSnowplow\./s/},*$/},/p' deps/credo_snowplow/example.credo.exs
   ```

3. In `.credo.exs`, add the plugin alongside `checks:` (or append it to the existing `plugins:`
   list). Paste the entries immediately after `enabled: [`, above the existing checks.

   ```elixir
   plugins: [{CredoSnowplow.Plugin, []}],
   checks: %{
     enabled: [
       {CredoSnowplow.DdlInAsyncTest, [files: %{included: ["test/**/*.exs"]}]},
       {CredoSnowplow.DirectWallClockRead, [files: %{included: ["lib/", "test/support/"]}]},
       # ... the remaining baseline entries ...
       {Credo.Check.Consistency.ExceptionNames, []},
   ```

   Do not put them under an `extra:` key in that file. Credo ignores `extra:` when `enabled:` is
   set, so the checks would not run and nothing would warn.

4. Choose any [opt-in checks](#opt-in-checks) that apply, then
   [configure the checks](#configure-the-checks) with the project's modules and helpers.

5. Confirm how many checks are enabled.

   ```bash
   mix credo info --verbose | grep -c CredoSnowplow
   ```

   A count of `0` means no Snowplow checks are enabled.

6. Run Credo:

   ```bash
   mix credo
   ```

A suite that never ran these checks usually has findings on the first run. To adopt the checks one
at a time, switch off the ones the project is not ready for by replacing the options of an entry
with `false`, and turn them back on as the findings are fixed:

```elixir
{CredoSnowplow.NoSleepInTests, false},
```

Why a check fired and how to fix it:

```bash
mix credo explain CredoSnowplow.NoSleepInTests
```

### Other setups

- The project has no `.credo.exs` (Credo runs on its defaults): copy the example as it is, then
  continue at step 4.

  ```bash
  cp deps/credo_snowplow/example.credo.exs .credo.exs
  ```

- `checks:` in `.credo.exs` is a plain list, or a map without `enabled:`: paste the entries from
  step 2 into that list, or into an `extra:` list in that map. Add the plugin as in step 3.
- The test files are not under `test/` or the code is not under `lib/` (an umbrella, for example):
  each entry sets the files its check runs on, so change those globs to fit the project.

### Opt-in checks

The baseline skips the policies below and the checks with [required options](#required-options).
In `example.credo.exs`, each opt-in has a commented tuple with a suggested file scope. If you
copied the file, uncomment the tuple. Otherwise, copy the tuple without the leading `#` into
the same list as the baseline. Adjust paths and example settings before running Credo.

| Policy | Enable when |
| --- | --- |
| `ArrayAggWithoutOrder` | Consumers depend on the order of elements in PostgreSQL arrays. |
| `ConstantAdvisoryLock` | PostgreSQL advisory locks should use distinct keys for unrelated work. |
| `NoNewMockImport` | The team is phasing out Mock and `:meck`. Exclude existing uses with `files.excluded`. |
| `NoRandomFactoryValues` | Test factories must produce deterministic values. |
| `ObanUniqueConflictWithoutPinnedTime` | Tests assert unique job conflicts with Oban Pro's Smart engine. Scope to finite periods. |
| `OrderByWithoutTieBreaker` | Ecto queries ordered by date or timestamp must also resolve ties. |
| `RefuteShortLiteralMatch` | The team discourages short negative substring assertions that can match unrelated output. |
| `SetupAllSharedAgent` | Tests should start with independent Agent state. |

### Required options

`CredoSnowplow.Plugin` reports all missing or invalid required options together and stops Credo
with a nonzero exit status before analysis, even when no files match. Only enabled checks need
configuration. Existing setups without the plugin get a configuration finding when an invalid
check runs. Add the plugin to validate the whole configuration up front.

For each check below, keep the file scope and replace the example settings with the project's
own fields, modules and functions. The plugin validates names without loading the modules, so mocks
defined only in test support are allowed.

| Check | Required setting |
| --- | --- |
| `EctoRepoAllOrderAssertion` | List the Ecto repos to inspect in `repo_modules`. |
| `ExMachinaAndEctoConsecutiveSequenceValues` | Set `sequence_fields` and optionally `repo_modules` for struct inserts. |
| `ExMachinaAndEctoFixedSequenceValue` | Set `sequence_fields` for columns generated by non-negative integer sequences. |
| `ExMachinaAndEctoUniqueValueCollision` | Supply `unique_fields`, `param_map_fields` or both. |
| `GenServerCastWithoutBarrier` | Supply `reply_tags` or `ets_write_tags` for known cast protocols. |
| `GenServerCastWithoutBarrier` | `reply_tags: []`, `ets_write_tags: []` |
| `GetOrInsertSharedReferenceRow` | `catalog_schemas` must be a non-empty list of schema modules. |
| `MixedFrozenAndWallClock` | Supply `clock_mock`, `freeze_helper` or both. |
| `PartialClockStub` | Supply `clock_mock` and a non-empty `clock_callbacks` list of names and arities. |
| `PassthroughClockStub` | Supply `clock_mock`. |
| `PhoenixPubSubUnpinnedEvent` | Map shared topics to event tags in `shared_events`, for example `%{"exports" => [:exported]}`. |
| `PostgreSQLClockAfterFreeze` | Supply `freeze_helper`. Set `freeze_helper_module` for qualified calls and `repo_modules` for raw SQL. |
| `PostgreSQLSequenceReset`, `PostgreSQLSessionAdvisoryLock` | Set `repo_modules` to a non-empty list of PostgreSQL repos, such as `[Acme.Repo]`. |
| `ProcessMonitorAfterStop` | Set `stop_messages` to the atom messages that request shutdown. |

```elixir
{CredoSnowplow.GetOrInsertSharedReferenceRow, [files: %{included: ["test/**/*.exs"]}, catalog_schemas: [Acme.Role]]},
{CredoSnowplow.MixedFrozenAndWallClock, [files: %{included: ["test/**/*.exs"]}, freeze_helper: :freeze_clock!]},
{CredoSnowplow.PassthroughClockStub, [files: %{included: ["test/**/*.exs"]}, clock_mock: Acme.Clock.Mock]},
```

Some optional settings extend detection. For `SeedsInAsyncTest`, supply both `seeds_module`
and `seed_function` or omit both. For `NoRawUnboxedRun`, `OnExitDb` and `SandboxModeInAsyncTest`, supply
`commit_helper_module` and a non-empty `commit_helpers` list together or omit both. Generic
detection still runs without these pairs. Settings that only customize advice, such as
`clock_module` in `DirectWallClockRead`, are optional.

## Configure the checks

Set the options alongside `files:` in each check's tuple in `.credo.exs`. Checks do not share
settings. For example, set `clock_mock:` separately on each check that needs the project's
clock mock. The following clock exposes three callbacks, including two arities of the same function.

```elixir
{CredoSnowplow.PartialClockStub,
 [
   files: %{included: ["test/**/*.exs"]},
   clock_mock: Acme.Clock.Mock,
   clock_callbacks: [utc_now: 0, utc_now: 1, utc_today: 0]
 ]},
```

### Clock checks

| Check | What it catches |
| --- | --- |
| `DirectWallClockRead` | Direct UTC, local, zoned and Erlang system time reads in production code and factories. |
| `MixedFrozenAndWallClock` | Files that freeze time and also read the wall clock. Set `freeze_helper_module` for qualified helper calls. |
| `PartialClockStub` | Tests, setup blocks or functions that stub only some of the configured clock callbacks. |
| `PassthroughClockStub` | Clock stubs that return wall time. Set `clock_real` to include the real implementation in the suggested reset. |

Set `clock_callbacks` to the project's actual interface. A UTC-only clock might have
`[utc_now: 0]`, while a custom clock might use `[instant: 0, day: 1]`. On
`MixedFrozenAndWallClock` and `PassthroughClockStub`, omit this filter to consider
every callback on the configured mock.

Exclude the real clock implementation and carry over any other exclusions. If production and
factory code use different clocks, replace the single example entry with disjoint scopes.

```elixir
{CredoSnowplow.DirectWallClockRead,
 [files: %{included: ["lib/"], excluded: ["lib/acme/clock/real.ex"]}, clock_module: Acme.Clock]},
{CredoSnowplow.DirectWallClockRead,
 [files: %{included: ["test/support/"]}, clock_module: Acme.TestClock]},
```

#### HEEx templates

`DirectWallClockRead` automatically checks inline `~H` sigils in Elixir files. It checks
attribute expressions, body interpolations and EEx tags without requiring Phoenix.

For standalone templates, enable the plugin and add a separate glob ending in `.heex`
to the top-level `files.included` list in `.credo.exs`. Keep your existing Elixir paths
and exclusions. For example, a config entry can contain these keys together with `checks:`.

```elixir
plugins: [{CredoSnowplow.Plugin, []}],
files: %{included: ["lib/", "test/", "lib/**/*.heex"]},
```

Run `mix credo` (the default `suggest` command). The plugin handles the template glob
separately because Credo parses its regular inputs as Elixir. The check's own `files:`
filters still apply. A scope of `"lib/"` includes templates there. If you use explicit
globs such as `"lib/**/*.ex"` in the check, add `"lib/**/*.heex"` there too.

### Project helpers

- Set `check_checkout: true` on `SandboxModeInAsyncTest` if your case template owns sandbox
  checkout. In async tests the check always flags shared mode, unboxed execution and
  `sandbox: false` on `Sandbox.checkout` or `Sandbox.start_owner!`.
- In `OnExitDb`, a configured commit wrapper exempts only its callback. Other database calls
  in the same `on_exit` still count.
- For `NoBareTaskInLiveView`, use `task_helpers: [{Acme.Jobs, :start_background}]` to match
  one module or `task_helpers: [:start_background]` to match any module. Both this check and
  `UncheckedRenderAsync` accept `render_async_helper: :render_async!` or a qualified helper
  such as `render_async_helper: {Acme.Live, :wait!}`.

### Unique fields

Both checks are opt-in. They recognize ExMachina-style factory calls and Ecto-style
struct and bulk inserts by function name and arguments. Either API works on its own.
The checks do not resolve imports or verify the receiver, so unrelated helpers with
the same signatures can match.

Use a non-empty map from owner strings to non-empty lists of field atoms. The factory
`:user` and the schema `MyApp.User` both use `"user"`. An explicit table in
`Repo.insert_all` takes precedence, so `"users"` and `{"users", User}` both use `"users"`.
Map multiple names to one table with `owner_tables`.

- `ExMachinaAndEctoUniqueValueCollision` compares repeated integer and string literals
  across concurrent executions. Include `:id` only when it is unique. UUIDs follow the
  same rule as other strings. To compare keys in arbitrary literal maps across owners,
  set `param_map_fields: ["external_id"]` independently.
- `ExMachinaAndEctoFixedSequenceValue` reports even a single fixed non-negative integer
  on a configured sequence field. Another test could receive that value from the database.

For a project with sequence-generated user IDs and unique user email addresses, use

```elixir
{CredoSnowplow.ExMachinaAndEctoFixedSequenceValue,
 [files: %{included: ["test/**/*.exs"]}, sequence_fields: %{"user" => [:id]}]},
{CredoSnowplow.ExMachinaAndEctoUniqueValueCollision,
 [
   files: %{included: ["test/**/*.exs"]},
   owner_tables: %{"user" => "users", "admin_user" => "users"},
   unique_fields: %{"users" => [:id, :email]}
 ]},
```

### Options and defaults

| Check (under `CredoSnowplow`) | Options and defaults |
| --- | --- |
| `ConstantAdvisoryLock`, `DdlInAsyncTest` | `repo_modules: [Repo]` |
| `DirectWallClockRead` | `clock_module: nil` |
| `EnvWriteWithoutRestore` | `restoring_helpers: []` |
| `EctoRepoAllOrderAssertion` | `repo_modules: []` |
| `ExMachinaAndEctoConsecutiveSequenceValues` | `sequence_fields: %{}`, `repo_modules: []` |
| `ExMachinaAndEctoFixedSequenceValue` | `owner_tables: %{}`, `sequence_fields: %{}` |
| `ExMachinaAndEctoUniqueValueCollision` | `owner_tables: %{}`, `unique_fields: %{}`, `param_map_fields: []`, `scoped_unique_fields: %{}` |
| `FunWithFlagsWriteWithAsync` | `flag_module: FunWithFlags` |
| `GetOrInsertSharedReferenceRow` | `catalog_schemas: []` |
| `GlobalStateWithAsync` | `sync_only: []` |
| `MixShellOutsideHelper` | `mix_shell_helper_module: nil` |
| `MixedFrozenAndWallClock` | `clock_module: nil`, `clock_mock: nil`, `clock_callbacks: []`, `freeze_helper: nil`, `freeze_helper_module: nil` |
| `NoBareTaskInLiveView` | `render_async_helper: nil`, `task_helpers: []` |
| `NoBareTaskStart` | `task_helper_module: nil`, `task_helper: nil` |
| `NoRawUnboxedRun` | `commit_helper_module: nil`, `commit_helpers: []` |
| `ObanUniqueConflictWithoutPinnedTime` | `clock_mock: nil` |
| `OnExitDb` | `repo_modules: [Repo]`, `flag_module: FunWithFlags`, `db_aliases: [:SQL]`, `db_imports: [:insert, :insert!, :insert_list, :insert_pair]`, `commit_helper_module: nil`, `commit_helpers: []` |
| `PartialClockStub` | `clock_mock: nil`, `clock_callbacks: []` |
| `PassthroughClockStub` | `clock_mock: nil`, `clock_callbacks: []`, `clock_real: nil`, `freeze_helper: nil` |
| `PhoenixPubSubUnpinnedEvent` | `shared_events: %{}` |
| `PostgreSQLClockAfterFreeze` | `freeze_helper: nil`, `freeze_helper_module: nil`, `repo_modules: []` |
| `PostgreSQLSequenceReset`, `PostgreSQLSessionAdvisoryLock` | `repo_modules: []` |
| `ProcessMonitorAfterStop` | `stop_messages: []` |
| `RefuteShortLiteralMatch`, `ShortBarrierTimeout`, `UncheckedRenderAsync` | `render_async_helper: nil` |
| `SandboxModeInAsyncTest` | `check_checkout: false`, `commit_helper_module: nil`, `commit_helpers: []` |
| `SeedsInAsyncTest` | `seeds_module: nil`, `seed_function: nil` |
| `TaskSupervisorFileRead` | `file_writers: []` |

`DdlInAsyncTest`, `ConstantAdvisoryLock` and `OnExitDb`
match any module whose last segment is `Repo` by default, such as `MyApp.Repo`, but not `MyApp.ReadRepo`.
Setting `repo_modules:` replaces that default, so a project with a second repo lists both, for example
`repo_modules: [Repo, MyApp.ReadRepo]`, on each of them.

`PostgreSQLSequenceReset` and `PostgreSQLSessionAdvisoryLock` match the exact configured
repo names after resolving visible aliases. If a case template supplies a bare `Repo` alias,
include `Repo` explicitly. Both checks inspect literal SQL in `query` and `query!` calls
on those repos or via `Ecto.Adapters.SQL`. They look for unqualified and `pg_catalog`
calls in queries and data changes, including `EXPLAIN ANALYZE`. They skip dynamic SQL,
function definitions and plain `EXPLAIN`. Scope them to shared-database tests.
They cover synchronous tests too because the effects can survive rollback.

### Thresholds and field names

Set these options alongside `files:` in the corresponding check. All limits are positive
integers. `ShortBarrierTimeout` reports explicit waits below the minimum, in milliseconds,
including `Task.await/2` and `Task.await_many/2`.
`RefuteShortLiteralMatch` reports matches up to and including each character limit.

| Check | Option | Default |
| --- | --- | --- |
| `ShortBarrierTimeout` | `min_timeout` | `1_000` ms |
| `RefuteShortLiteralMatch` | `max_digits` | `5` digits, excluding regex boundaries |
| `RefuteShortLiteralMatch` | `max_word_length` | `4` base64url characters |
| `RefuteShortLiteralMatch` | `max_hex_length` | `6` lowercase hex characters |
| `RefuteShortLiteralMatch` | `max_id_length` | `8` lowercase hex characters or dashes |
| `OrderByWithoutTieBreaker` | `date_field_pattern` | `~r/(_at\|_on\|date\|month)$/` |
| `StructTermSort` | `date_field_pattern` | `~r/(^date$\|^date_\|_at$\|_on$\|_date$\|_time$)/` |

A literal can match several patterns. For example, lowering `max_digits` alone can still
leave `"1234"` flagged on a rendered page because it also matches the word and hex patterns.

Each `date_field_pattern` is an Elixir regex that replaces the corresponding default. For
example, to add `deadline` while retaining the existing ordering rules, use the entry below.
`StructTermSort` still recognizes explicit date transformations such as `DateTime.to_date/1`.

```elixir
{CredoSnowplow.OrderByWithoutTieBreaker,
 [files: %{included: ["lib/"]}, date_field_pattern: ~r/(_at|_on|date|month|^deadline)$/]},
```

The project lists each check's params and defaults with:

```bash
mix credo explain CredoSnowplow.PartialClockStub
```

## Rules for coding agents

The package ships portable test guidance in `deps/credo_snowplow/usage-rules.md`.
Keep [optional team policies](guides/flaky-tests.md#optional-team-policies) in your own
project instructions. To sync the portable guidance with the
[usage_rules](https://hex.pm/packages/usage_rules) package, add this option to `mix.exs`.

```elixir
usage_rules: [file: "AGENTS.md", usage_rules: [:credo_snowplow]]
```

Then sync it into the agent rules file:

```bash
mix usage_rules.sync --yes
```

Without `--yes` the task asks for confirmation, and raises when there is no terminal to answer it.

Or point an agent at it directly once the dependency is fetched:

```text
deps/credo_snowplow/usage-rules.md
```

## Development

```bash
mix deps.get
mix format --check-formatted
mix compile --warnings-as-errors
mix credo --strict
mix test
```

`test/example_credo_test.exs` verifies that the README command extracts only the baseline and
that enabling all opt-ins covers every check exactly once. Keep entries on one line, sort each
group alphabetically and include a file scope and valid options for each check. The tests also
require a test file per check and keep internal helpers under `CredoSnowplow.Helpers` and hidden
from docs.

## License

MIT. See [LICENSE](https://github.com/piacsek/credo_snowplow/blob/main/LICENSE).
