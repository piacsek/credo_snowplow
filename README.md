# credo_snowplow

Custom [Credo](https://hexdocs.pm/credo) checks that reject known causes of flaky tests in Elixir
projects: sleeps, wall clock reads that tests cannot freeze, partial clock stubs, shared rows in
async tests and similar. It clears the flakes off your test suite before they pile up.

Almost every check enforces a rule from the [flaky tests guide](https://hexdocs.pm/credo_snowplow/flaky-tests.html),
which explains the symptom, the cause and a bad and good example for every rule.

## Installation

Add it next to Credo in `mix.exs`:

```elixir
{:credo_snowplow, "~> 0.1", only: [:dev, :test], runtime: false}
```

## Enable the checks

The dependency ships `deps/credo_snowplow/example.credo.exs`, which lists every check under `extra:`
([also on GitHub](https://github.com/piacsek/credo_snowplow/blob/main/example.credo.exs), which can be
ahead of the installed version). Each entry already sets the files the check runs on; change the
globs to fit the project. Where the entries go depends on the project's `.credo.exs`:

- No `.credo.exs`: copy the example as it is.

  ```bash
  cp deps/credo_snowplow/example.credo.exs .credo.exs
  ```

- `checks:` has an `enabled:` list, as in a file from `mix credo gen.config`: add the entries to that
  `enabled:` list. Credo ignores `extra:` when `enabled:` is set, so the checks would not run and
  nothing would warn.
- `checks:` is a map without `enabled:`: add the `extra:` list to that map.
- `checks:` is a plain list: add the entries to that list.

Confirm that every check runs:

```bash
mix credo info --verbose | grep -c CredoSnowplow
```

It prints the number of checks in `example.credo.exs` (46 in this version), and 0 when none run.

`CredoSnowplow.NoMocks` reads config files, and Credo's default `files.included` has no `config/`.
For this check to see anything, set `files:` inside the config map of the project's `.credo.exs`,
next to `name:` and `checks:` (not inside `checks:` and not next to `configs:`). Add the key when
the file has none, as in a copy of the example:

```elixir
files: %{included: ["lib/", "src/", "test/", "web/", "apps/*/lib/", "apps/*/src/", "apps/*/test/", "apps/*/web/", "config/"]}
```

## Configure the checks

Checks that refer to project modules (a clock module, its Mox mock, a freeze helper) take params
with `MyApp` defaults. Set them on the check's tuple:

```elixir
{CredoSnowplow.RequireFreezeClock, [files: %{included: ["test/**/*.exs"]}, clock_mock: Acme.Clock.Mock]}
```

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
