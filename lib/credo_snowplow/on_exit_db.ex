defmodule CredoSnowplow.OnExitDb do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [
      repo_modules: [Repo],
      flag_module: FunWithFlags,
      db_aliases: [:SQL],
      db_imports: [:insert, :insert!, :insert_list, :insert_pair],
      commit_helper_module: MyApp.CommitHelpers,
      commit_helpers: [:committed]
    ],
    explanations: [
      check: """
      `on_exit` callbacks run in `ExUnit.OnExitHandler` after the test process
      has exited. In an async file that process has no sandbox allowance. In a
      sync file the shared sandbox owner unshares as soon as a linked LiveView,
      `live/2` client or task dies mid-query at test end. Either way a `Repo`,
      `Ecto.Adapters.SQL`, ExMachina `insert` or `FunWithFlags` call there can
      raise `DBConnection.OwnershipError`.

      The SQL sandbox already rolls the test's writes back, flag toggles
      included, so delete the cleanup. Keep non-DB cleanup (env, cache, ETS,
      `:meck`) in the callback.

      Cleanup of rows committed outside the sandbox is allowed when the body
      goes through `Sandbox.unboxed_run`, the commit helper module (by default
      `MyApp.CommitHelpers`, matched on the last segment of its alias) or one of
      its helpers (by default `committed/1`) called on any module or imported.

      Known blind spots: DB calls hidden behind a local helper function, and
      `on_exit` in `test/support/*.ex`.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#keep-the-database-and-feature-flags-out-of-exit-callbacks
      """,
      params: [
        repo_modules: "The Ecto repos whose calls touch the database.",
        flag_module: "The feature-flag module whose calls touch the database.",
        db_aliases: "Last alias segments of other modules whose calls touch the database, such as `:SQL`.",
        db_imports: "Imported fixture functions that write to the database, such as `:insert`.",
        commit_helper_module:
          "The module whose helpers commit rows outside the sandbox and clean them up; " <>
            "an `on_exit` that references it is not reported.",
        commit_helpers:
          "The functions of the commit helper module that commit rows outside the sandbox; " <>
            "an `on_exit` that calls one is not reported."
      ]
    ]

  alias CredoSnowplow.Helpers.ModuleRef

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    ast = SourceFile.ast(source_file)

    config = %{
      db_modules: [Params.get(params, :flag_module, __MODULE__) | Params.get(params, :repo_modules, __MODULE__)],
      file_aliases: ModuleRef.aliases(ast),
      db_aliases: Params.get(params, :db_aliases, __MODULE__),
      db_imports: Params.get(params, :db_imports, __MODULE__),
      helper_alias: helper_alias(params),
      committing_calls: [:unboxed_run | Params.get(params, :commit_helpers, __MODULE__)]
    }

    ast
    |> db_touching_on_exit_lines(config)
    |> Enum.map(&db_in_on_exit_issue(issue_meta, &1))
  end

  defp helper_alias(params) do
    params
    |> Params.get(:commit_helper_module, __MODULE__)
    |> Module.split()
    |> List.last()
    |> String.to_atom()
  end

  defp db_touching_on_exit_lines(ast, config) do
    ast
    |> Macro.prewalk([], fn
      {:on_exit, meta, args} = node, acc when is_list(args) ->
        if commits_outside_sandbox?(args, config) do
          {node, acc}
        else
          {node, Enum.reverse(db_call_lines(args, Keyword.get(meta, :line, 1), config), acc)}
        end

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
    |> Enum.reverse()
  end

  defp db_call_lines(args, on_exit_line, config) do
    args
    |> Macro.prewalk([], fn node, acc ->
      if db_node?(node, config) do
        {node, [line_of(node, on_exit_line) | acc]}
      else
        {node, acc}
      end
    end)
    |> elem(1)
    |> Enum.reverse()
    |> Enum.uniq()
  end

  defp db_node?({:__aliases__, _, aliases} = node, config) do
    List.last(aliases) in config.db_aliases or ModuleRef.refers_to_any?(node, config.db_modules, config.file_aliases)
  end

  defp db_node?({name, _, call_args}, config) when is_atom(name) and is_list(call_args) do
    name in config.db_imports
  end

  defp db_node?(_node, _config) do
    false
  end

  defp line_of({_, meta, _}, fallback) do
    Keyword.get(meta, :line, fallback)
  end

  defp commits_outside_sandbox?(args, config) do
    committing_calls = config.committing_calls

    any_node?(args, fn
      {:__aliases__, _, aliases} ->
        List.last(aliases) == config.helper_alias

      {{:., _, [_module, name]}, _, _} when is_atom(name) ->
        name in committing_calls

      {name, _, call_args} when is_atom(name) and is_list(call_args) ->
        name in committing_calls

      _node ->
        false
    end)
  end

  defp any_node?(ast, predicate) do
    ast
    |> Macro.prewalk(false, fn node, acc -> {node, acc or predicate.(node)} end)
    |> elem(1)
  end

  defp db_in_on_exit_issue(issue_meta, line_no) do
    format_issue(
      issue_meta,
      line_no: line_no,
      message:
        "on_exit runs after the test process exits, so DB and feature-flag calls there can raise DBConnection.OwnershipError; the sandbox rolls test writes back, so delete the cleanup."
    )
  end
end
