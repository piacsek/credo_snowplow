defmodule CredoSnowplow.DdlInAsyncTest do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [repo_modules: [Repo]],
    explanations: [
      check: """
      Schema and table-lock SQL (`ALTER TABLE`, `TRUNCATE`, `LOCK TABLE`, `CREATE/DROP`
      of triggers, functions, indexes or tables, `REFRESH MATERIALIZED`, `VACUUM`,
      `REINDEX`) takes an ACCESS EXCLUSIVE or SHARE ROW EXCLUSIVE lock. Inside the SQL
      sandbox a successful statement keeps that lock until the test rolls back, and a
      statement that raises still queues every later writer of the table while it
      waits. Concurrent async tests then hit the query timeout (57014) or deadlock
      (40P01) in unrelated inserts.

      Move the test that runs it into its own `async: false` module next to the
      original file, and keep the rest of the file async.

      Note: this check only sees SQL written as the query argument in the test file
      itself. SQL built in a helper, a module attribute or lib code is not checked.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#keep-schema-changes-and-table-locks-out-of-async-tests
      """,
      params: [
        repo_modules: "The Ecto repos whose `query` and `query!` calls are checked."
      ]
    ]

  alias CredoSnowplow.Helpers.AsyncTestFile
  alias CredoSnowplow.Helpers.ModuleRef

  @ddl ~r/\A\s*(TRUNCATE|ALTER\s+TABLE|CREATE\s+(OR\s+REPLACE\s+)?(UNIQUE\s+)?(TRIGGER|FUNCTION|INDEX|TABLE)|DROP\s+(TRIGGER|TABLE|INDEX|CONSTRAINT|FUNCTION)|LOCK\b|REFRESH\s+MATERIALIZED|VACUUM|REINDEX)/i
  @query_funs [:query, :query!]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    ast = SourceFile.ast(source_file)

    if AsyncTestFile.async_true?(ast) do
      repos = {Params.get(params, :repo_modules, __MODULE__), ModuleRef.aliases(ast)}

      ast
      |> ddl_query_lines(repos)
      |> Enum.map(&ddl_issue(issue_meta, &1))
    else
      []
    end
  end

  defp ddl_query_lines(ast, repos) do
    ast
    |> Macro.prewalk([], fn node, acc -> {node, ddl_query_line(sql_argument(node, repos), acc)} end)
    |> elem(1)
    |> Enum.reverse()
  end

  defp ddl_query_line({:ok, line, sql}, acc) do
    if ddl?(sql) do
      [line | acc]
    else
      acc
    end
  end

  defp ddl_query_line(:error, acc) do
    acc
  end

  defp sql_argument({{:., _, [{:__aliases__, _, aliases} = module, fun]}, meta, args}, {repos, file_aliases})
       when fun in @query_funs and is_list(args) do
    cond do
      args != [] and ModuleRef.refers_to_any?(module, repos, file_aliases) ->
        {:ok, Keyword.get(meta, :line, 1), hd(args)}

      List.last(aliases) == :SQL and length(args) >= 2 ->
        {:ok, Keyword.get(meta, :line, 1), Enum.at(args, 1)}

      true ->
        :error
    end
  end

  defp sql_argument(_node, _repos) do
    :error
  end

  defp ddl?(sql) when is_binary(sql) do
    Regex.match?(@ddl, sql)
  end

  defp ddl?({:<<>>, _, [prefix | _]}) when is_binary(prefix) do
    Regex.match?(@ddl, prefix)
  end

  defp ddl?(_sql) do
    false
  end

  defp ddl_issue(issue_meta, line_no) do
    format_issue(
      issue_meta,
      line_no: line_no,
      message:
        "DDL, TRUNCATE or LOCK in an async test holds a table lock that blocks concurrent tests; move this test into an async: false module."
    )
  end
end
