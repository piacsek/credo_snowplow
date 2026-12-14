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
      commit_helper_module: nil,
      commit_helpers: []
    ],
    explanations: [
      check: """
      `on_exit` callbacks run in `ExUnit.OnExitHandler` after the test process
      has exited. In an async file that process has no sandbox allowance. In a
      sync file the shared sandbox owner unshares as soon as a linked LiveView,
      `live/2` client or task dies mid-query at test end. Either way a `Repo`,
      `Ecto.Adapters.SQL`, ExMachina `insert` or `FunWithFlags` call there can
      raise `DBConnection.OwnershipError`.

      Let the SQL sandbox roll back sandboxed writes. For rows committed outside
      the sandbox, perform cleanup inside the callback to `Sandbox.unboxed_run`
      or a configured wrapper. Set both `commit_helper_module` and `commit_helpers`
      to recognize module-qualified, aliased and imported wrappers. The check still
      reports calls made before entering the wrapper or elsewhere in `on_exit`.

      Known blind spots: DB calls hidden behind a local helper function, and
      `on_exit` in `test/support/*.ex`.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#keep-the-database-and-feature-flags-out-of-exit-callbacks
      """,
      params: [
        repo_modules: "The Ecto repos whose calls touch the database.",
        flag_module: "The feature-flag module whose calls touch the database.",
        db_aliases: "Last alias segments of other modules whose calls touch the database, such as `:SQL`.",
        db_imports: "Imported fixture functions that write to the database, such as `:insert`.",
        commit_helper_module: "The module providing wrappers that commit outside the sandbox.",
        commit_helpers: "Functions on that module whose callbacks can clean up committed rows."
      ]
    ]

  use CredoSnowplow.Helpers.RequiredParams,
    together: [commit_helper_module: {:module, Acme.DB}, commit_helpers: {:function_list, [:committed]}]

  alias CredoSnowplow.Helpers.ModuleRef
  alias CredoSnowplow.Helpers.ScopedCalls

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    helpers = ScopedCalls.commit_helpers(params)
    ast = ScopedCalls.resolve_sandbox(SourceFile.ast(source_file), helpers)

    config = %{
      db_modules: [Params.get(params, :flag_module, __MODULE__) | Params.get(params, :repo_modules, __MODULE__)],
      helpers: helpers,
      db_aliases: Params.get(params, :db_aliases, __MODULE__),
      db_imports: Params.get(params, :db_imports, __MODULE__)
    }

    ast
    |> db_touching_on_exit_lines(config)
    |> Enum.map(&db_in_on_exit_issue(issue_meta, &1))
  end

  defp db_touching_on_exit_lines(ast, config) do
    ast
    |> Macro.prewalk([], fn
      {:on_exit, meta, args} = node, acc when is_list(args) ->
        {node, Enum.reverse(db_call_lines(args, Keyword.get(meta, :line, 1), config), acc)}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
    |> Enum.reverse()
  end

  defp db_call_lines(args, on_exit_line, config) do
    args
    |> Macro.prewalk([], fn node, acc ->
      node = skip_committed_work(node, config.helpers)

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
    List.last(aliases) in config.db_aliases or ModuleRef.refers_to_any?(node, config.db_modules, %{})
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

  # Callback bodies run outside the sandbox. Arguments evaluated before entering
  # the wrapper and sibling operations still need a database connection.
  defp skip_committed_work({{:., _, [{:__aliases__, _, parts}, fun]}, _, args} = node, helpers) when is_list(args) do
    cond do
      fun == :unboxed_run and ScopedCalls.sandbox?(parts) ->
        args |> drop_repo_name() |> Enum.reject(&callback?/1)

      {parts, fun} in helpers ->
        Enum.reject(args, &callback?/1)

      true ->
        node
    end
  end

  defp skip_committed_work(node, _helpers), do: node

  defp drop_repo_name([{:__aliases__, _, _} | args]), do: args
  defp drop_repo_name(args), do: args

  defp callback?({kind, _, _}) when kind in [:fn, :&], do: true
  defp callback?(_), do: false

  defp db_in_on_exit_issue(issue_meta, line_no) do
    format_issue(
      issue_meta,
      line_no: line_no,
      message:
        "on_exit runs after the test process exits. Database calls can lose sandbox access. Rely on rollback for sandboxed writes and arrange separate cleanup for committed rows."
    )
  end
end
