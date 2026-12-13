# credo_snowplow

Custom [Credo](https://hexdocs.pm/credo) checks that reject known causes of flaky tests in Elixir
projects: sleeps, wall clock reads that tests cannot freeze, partial clock stubs, shared rows in
async tests and similar. It clears the flakes off your test suite before they pile up.

Almost every check enforces a rule from the [flaky tests guide](https://hexdocs.pm/credo_snowplow/flaky-tests.html),
which explains the symptom, the cause and a bad and good example for every rule.

## Add it to a project that already uses Credo

1. Add the dependency next to Credo in `mix.exs` and fetch it:

   ```elixir
   {:credo_snowplow, "~> 0.1", only: [:dev, :test], runtime: false}
   ```

   ```bash
   mix deps.get
   ```

2. Print the 46 check entries, ready to paste:

   ```bash
   grep -o "{CredoSnowplow.*}" deps/credo_snowplow/example.credo.exs | sed 's/$/,/'
   ```

3. Open the project's `.credo.exs` and paste them on the line right after `enabled: [`, above the
   entries that are already there:

   ```elixir
   checks: %{
     enabled: [
       {CredoSnowplow.ArrayAggWithoutOrder, [files: %{included: ["lib/"]}]},
       {CredoSnowplow.AssertPatchAfterRenderPatch, [files: %{included: ["test/**/*.exs"]}]},
       # ... the other 44 entries ...
       {Credo.Check.Consistency.ExceptionNames, []},
   ```

   Do not put them under an `extra:` key in that file. Credo ignores `extra:` when `enabled:` is
   set, so the checks would not run and nothing would warn.

4. [Configure the checks](#configure-the-checks) with the project's modules and helpers. The
   example sets file scopes only, so checks still use placeholder names such as `MyApp.Clock.Mox`.

5. Confirm that all 46 run:

   ```bash
   mix credo info --verbose | grep -c CredoSnowplow
   ```

   It prints `46`, and `0` when none run.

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
  step 2 into that list, or into an `extra:` list in that map.
- The test files are not under `test/` or the code is not under `lib/` (an umbrella, for example):
  each entry sets the files its check runs on, so change those globs to fit the project.

### Config files

`CredoSnowplow.NoMocks` reads config files, and Credo's default `files.included` has no `config/`.
For this check to see anything, set `files:` inside the config map of the project's `.credo.exs`,
next to `name:` and `checks:` (not inside `checks:` and not next to `configs:`). Add the key when
the file has none:

```elixir
files: %{included: ["lib/", "src/", "test/", "web/", "apps/*/lib/", "apps/*/src/", "apps/*/test/", "apps/*/web/", "config/"]}
```

## Configure the checks

Set the options alongside `files:` in each check's tuple in `.credo.exs`. Checks do not share
settings. For example, if the project's mock is `Acme.Clock.Mock`, the default
`MyApp.Clock.Mox` can cause `RequireFreezeClock` to miss direct stubs. Set `clock_mock:` on
each check that uses it.

```elixir
{CredoSnowplow.RequireFreezeClock,
 [
   files: %{included: ["test/**/*.exs"]},
   clock_module: Acme.Clock,
   clock_mock: Acme.Clock.Mock,
   clock_real: Acme.Clock.Real,
   freeze_helper: :freeze_clock!,
   freeze_helper_module: Acme.Test.ClockHelpers
 ]},
```

Replace the `MyApp` placeholders with the project's modules. Review the other defaults against
the project's helper names, database schema and test conventions.

| Check (under `CredoSnowplow`) | Options and defaults |
| --- | --- |
| `ConfirmFormWithoutBarrier` | `confirm_selector: "#confirm-dialog-form"`, `redirect_helper: :await_redirect`, `patch_helper: :await_patch`, `render_async_helper: :render_async!` |
| `ConstantAdvisoryLock`, `DdlInAsyncTest` | `repo_modules: [Repo]` |
| `CrossFileHardcodedUniqueValue` | `owner_tables: %{"user" => "users", "account" => "accounts"}`, `unique_fields: %{"users" => [:email, :username], "accounts" => [:email, :subdomain]}`, `param_map_fields: []`, `string_id_owners: []`, `scoped_unique_fields: %{}` |
| `EnvWriteWithoutRestore` | `restoring_helpers: []` |
| `FunWithFlagsWriteWithAsync` | `flag_module: FunWithFlags` |
| `GetOrInsertCatalogRow` | `catalog_schemas: [MyApp.Geo.Country, MyApp.Billing.Currency, MyApp.Accounts.Role]` |
| `GlobalStateWithAsync` | `sync_only: []` |
| `MixShellOutsideHelper` | `mix_shell_helper_module: MyApp.MixShellHelpers` |
| `MixedFrozenClock` | `clock_module: MyApp.Clock`, `clock_mock: MyApp.Clock.Mox` |
| `NoBareTaskInLiveView` | `render_async_helper: :render_async!`, `task_helpers: [:start_background]` |
| `NoBareTaskStart` | `task_helper_module: MyApp.TaskSupervisor`, `task_helper: :start_child` |
| `NoMigrationTests` | `repo_modules: [Repo]`, `migration_paths: ["repo/migrations"]` |
| `NoRawUnboxedRun`, `SandboxModeInAsyncTest` | `commit_helper_module: MyApp.CommitHelpers`, `commit_helpers: [:committed]` |
| `NoWallClockInFactories`, `NoWallClockOutsideClock`, `TodayHelperUsesClock` | `clock_module: MyApp.Clock` |
| `ObanUniqueConflictWithoutPinnedTime` | `clock_mock: MyApp.Clock.Mox` |
| `OnExitDb` | `repo_modules: [Repo]`, `flag_module: FunWithFlags`, `db_aliases: [:SQL]`, `db_imports: [:insert, :insert!, :insert_list, :insert_pair]`, `commit_helper_module: MyApp.CommitHelpers`, `commit_helpers: [:committed]` |
| `PassthroughClockStub` | `clock_mock: MyApp.Clock.Mox`, `clock_real: MyApp.Clock.Real`, `freeze_helper: :freeze_clock!` |
| `RefuteShortLiteralMatch`, `ShortBarrierTimeout`, `UncheckedRenderAsync` | `render_async_helper: :render_async!` |
| `RequireFreezeClock` | `clock_module: MyApp.Clock`, `clock_mock: MyApp.Clock.Mox`, `clock_real: MyApp.Clock.Real`, `freeze_helper: :freeze_clock!`, `freeze_helper_module: MyApp.ClockHelpers` |
| `SeedsInAsyncTest` | `seeds_module: MyApp.Seeds`, `seed_function: :seed!` |
| `SkipTagRequiresTicket` | `ticket_pattern: "[A-Z][A-Z0-9]+-\\d+"`, `ticket_example: "TICKET-123"`, `quarantine_tag: :quarantine` |
| `WallClockWithFreezeClock` | `clock_module: MyApp.Clock`, `freeze_helper: :freeze_clock!`, `freeze_helper_module: MyApp.ClockHelpers` |

The checks that look for the repo (`DdlInAsyncTest`, `ConstantAdvisoryLock`, `NoMigrationTests`, `OnExitDb`)
match any module whose last segment is `Repo` by default, such as `MyApp.Repo`, but not `MyApp.ReadRepo`.
Setting `repo_modules:` replaces that default, so a project with a second repo lists both, for example
`repo_modules: [Repo, MyApp.ReadRepo]`, on each of them.

The project lists each check's params and defaults with:

```bash
mix credo explain CredoSnowplow.RequireFreezeClock
```

## Rules for coding agents

The package ships `deps/credo_snowplow/usage-rules.md`: every rule from the guide in one imperative
line, for coding agents. With the
[usage_rules](https://hex.pm/packages/usage_rules) package, list it in the `usage_rules` config of
the project's `mix.exs`:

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

`test/example_credo_test.exs` fails when a check is missing from `example.credo.exs`, is out of
alphabetical order there, has no file scope or has no test file. It also fails when a module that is
not a check lives outside the `CredoSnowplow.Helpers` namespace or is not hidden from the docs.

## License

MIT. See [LICENSE](https://github.com/piacsek/credo_snowplow/blob/main/LICENSE).
