defmodule CredoSnowplow.NoMigrationTests do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [
      repo_modules: [MyApp.Repo],
      migration_paths: ["repo/migrations"]
    ],
    explanations: [
      check: """
      Do not test migrations. A migration test runs or loads a migration module
      (through `Ecto.Migrator`, `Ecto.Migration.Runner`, a `<Repo>.Migrations.*` module of
      one of the configured repos, or a file whose path contains one of the configured
      migration paths, by default `repo/migrations`) against the shared test database.
      Any test file in a `migrations` folder also counts, even one that only checks the
      schema a migration created: test that behavior next to the code that relies on it
      instead. It issues DDL and takes table locks while other tests run, it must stay synchronous, and it replays an old migration
      against today's schema, so it breaks when a later migration changes the same
      table. A migration runs once per environment; its test costs CI time and
      flakes forever.

      Test the behavior the schema enables through the application code instead,
      and verify the migration by running it (`mix ecto.migrate` and
      `mix ecto.rollback`) before you push.

      Repos are matched on the last segment of their alias, so `alias MyApp.Repo`
      followed by `Repo.Migrations.AddThing` counts.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#keep-migrations-out-of-the-test-suite
      """,
      params: [
        repo_modules: "The Ecto repos whose `Migrations` namespace holds migration modules.",
        migration_paths: "Path fragments that mark a migrations folder, such as `repo/migrations`."
      ]
    ]

  @message "Do not test migrations: test the behavior the schema enables, and run the migration to verify it."

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)

    config = %{
      repos: params |> Params.get(:repo_modules, __MODULE__) |> Enum.map(&last_segment/1),
      paths: Params.get(params, :migration_paths, __MODULE__)
    }

    case Code.string_to_quoted(SourceFile.source(source_file), literal_encoder: &encode_literal/2) do
      {:ok, ast} ->
        lines =
          ast
          |> Macro.prewalk([], &collect(&1, &2, config))
          |> elem(1)
          |> Enum.reverse()

        source_file.filename
        |> folder_lines()
        |> Kernel.++(lines)
        |> Enum.map(&issue(issue_meta, &1))

      {:error, _reason} ->
        []
    end
  end

  defp folder_lines(filename) when is_binary(filename) do
    if "migrations" in Path.split(Path.dirname(filename)) do
      [1]
    else
      []
    end
  end

  defp folder_lines(_filename) do
    []
  end

  defp last_segment(module) do
    module |> Module.split() |> List.last() |> String.to_atom()
  end

  defp encode_literal(literal, meta) do
    {:ok, {:__block__, meta, [literal]}}
  end

  defp collect({{:., _, [{:__aliases__, _, base}, :{}]}, meta, children} = node, lines, config)
       when is_list(base) and is_list(children) do
    if Enum.any?(children, &multi_alias_migration?(base, &1, config.repos)) do
      {node, [meta[:line] | lines]}
    else
      {node, lines}
    end
  end

  defp collect({:__aliases__, meta, segments} = node, lines, config) when is_list(segments) do
    if migration_module?(segments, config.repos) do
      {node, [meta[:line] | lines]}
    else
      {node, lines}
    end
  end

  defp collect({:__block__, meta, [string]} = node, lines, config) when is_binary(string) do
    if migration_path?(string, config.paths) do
      {node, [meta[:line] | lines]}
    else
      {node, lines}
    end
  end

  defp collect({:__block__, meta, [charlist]} = node, lines, config) when is_list(charlist) and charlist != [] do
    if List.ascii_printable?(charlist) and migration_path?(List.to_string(charlist), config.paths) do
      {node, [meta[:line] | lines]}
    else
      {node, lines}
    end
  end

  defp collect({:<<>>, meta, parts} = node, lines, config) when is_list(parts) do
    if Enum.any?(parts, &(is_binary(&1) and migration_path?(&1, config.paths))) do
      {node, [meta[:line] | lines]}
    else
      {node, lines}
    end
  end

  defp collect(node, lines, _config) do
    {node, lines}
  end

  defp migration_module?([:Ecto, :Migrator | _rest], _repos) do
    true
  end

  defp migration_module?([:Ecto, :Migration | _rest], _repos) do
    true
  end

  defp migration_module?(segments, repos) do
    segments
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.any?(fn [repo, next] -> repo in repos and next == :Migrations end)
  end

  defp multi_alias_migration?(base, {:__aliases__, _, segments}, repos) when is_list(segments) do
    migration_module?(base ++ segments, repos)
  end

  defp multi_alias_migration?(_base, _child, _repos) do
    false
  end

  defp migration_path?(string, paths) do
    string == "migrations" or String.contains?(string, paths)
  end

  defp issue(issue_meta, line_no) do
    format_issue(issue_meta, line_no: line_no, message: @message)
  end
end
