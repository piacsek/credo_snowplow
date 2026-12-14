defmodule CredoSnowplow.PostgreSQLClockAfterFreeze do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [freeze_helper: nil, freeze_helper_module: nil, repo_modules: []],
    explanations: [
      check: """
      Set `freeze_helper` to catch PostgreSQL time reads in Ecto fragments. List `repo_modules` to include literal SQL queries.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#bind-frozen-time-in-postgresql-queries
      """,
      params: [
        freeze_helper: "Local one-argument helper that freezes the application clock.",
        freeze_helper_module: "Module for qualified helper calls.",
        repo_modules: "Exact Ecto repos to check for literal SQL."
      ]
    ]

  use CredoSnowplow.Helpers.RequiredParams,
    required: [freeze_helper: {:function, :freeze_clock!}],
    optional: [freeze_helper_module: {:module, Acme.ClockHelpers}, repo_modules: {:module_list, [Acme.Repo]}]

  alias CredoSnowplow.Helpers.ModuleRef
  alias CredoSnowplow.Helpers.PostgresQuery

  alias CredoSnowplow.Helpers.StatementBlocks

  def run(%SourceFile{} = file, params \\ []) do
    meta = IssueMeta.for(file, params)
    repos = params |> Params.get(:repo_modules, __MODULE__) |> Enum.map(&ModuleRef.segments/1)
    helper = params[:freeze_helper]
    module = params[:freeze_helper_module] && ModuleRef.segments(params[:freeze_helper_module])
    imports = for repo <- [[:Ecto, :Adapters, :SQL] | repos], fun <- [:query, :query!], do: {repo, fun}
    imports = if module, do: [{module, helper} | imports], else: imports

    hits =
      StatementBlocks.flat_map(SourceFile.ast(file), imports, fn statements ->
        case Enum.drop_while(statements, &(not freeze?(StatementBlocks.value(&1), module, helper))) do
          [_ | later] -> reads(later, repos)
          [] -> []
        end
      end)

    for {line, expression} <- Enum.uniq(hits) do
      format_issue(meta,
        line_no: line,
        message:
          "#{expression} reads PostgreSQL time independently of the frozen application clock. Bind the frozen value as a query parameter."
      )
    end
  end

  defp freeze?({helper, _, [_]}, nil, helper) when is_atom(helper), do: true
  defp freeze?({{:., _, [{:__aliases__, _, module}, helper]}, _, [_]}, module, helper), do: true
  defp freeze?(_, _, _), do: false

  defp reads(statements, repos) do
    statements
    |> Macro.prewalk([], fn
      {kind, _, _}, acc when kind in [:quote, :fn, :def, :defp, :defmodule, :test, :setup, :setup_all] ->
        {nil, acc}

      {fun, meta, [sql | _]} = node, acc when is_binary(sql) ->
        if fragment?(fun), do: {node, add(sql, :fragment, meta[:line], acc)}, else: query(node, repos, acc)

      node, acc ->
        query(node, repos, acc)
    end)
    |> elem(1)
  end

  defp fragment?(:fragment), do: true
  defp fragment?({:., _, [{:__aliases__, _, [:Ecto, :Query, :API]}, :fragment]}), do: true
  defp fragment?(_), do: false

  defp query(node, repos, acc) do
    case PostgresQuery.query(node, repos) do
      {line, sql} -> {node, add(sql, :query, line, acc)}
      nil -> {node, acc}
    end
  end

  defp add(sql, kind, line, acc) do
    case PostgresQuery.clock_read(sql, kind) do
      nil -> acc
      expression -> [{line, expression} | acc]
    end
  end
end
