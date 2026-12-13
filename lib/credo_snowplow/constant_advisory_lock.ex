defmodule CredoSnowplow.ConstantAdvisoryLock do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [repo_modules: [Repo]],
    explanations: [
      check: """
      `pg_advisory_xact_lock` holds its key until the transaction ends. In tests the
      SQL sandbox wraps the whole test in one transaction, so a constant key
      serializes every async test that reaches the code path, and paired with a
      table lock it deadlocks (40P01). In production it serializes every caller
      across all records.

      Derive the key from the entity being protected, for example
      `pg_advisory_xact_lock(hashtext($1))` with `["namespace:" <> id]`.

      Flags a query that calls `pg_advisory_xact_lock` when every param is a literal,
      or when the SQL has no `$n` param at all. A key computed from a value that is
      constant in practice (a settings prefix) is not caught.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#derive-advisory-lock-keys-from-the-record
      """,
      params: [
        repo_modules: "The Ecto repos whose `query` and `query!` calls are checked."
      ]
    ]

  alias CredoSnowplow.Helpers.ModuleRef

  @query_funs [:query, :query!]
  @param ~r/\$\d/

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    ast = SourceFile.ast(source_file)
    repos = {Params.get(params, :repo_modules, __MODULE__), ModuleRef.aliases(ast)}

    ast
    |> Macro.prewalk([], fn node, acc ->
      if constant_lock?(node, repos) do
        {node, [line(node) | acc]}
      else
        {node, acc}
      end
    end)
    |> elem(1)
    |> Enum.reverse()
    |> Enum.map(&constant_lock_issue(issue_meta, &1))
  end

  defp constant_lock?({{:., _, [receiver, fun]}, _, [sql | rest]}, repos)
       when fun in @query_funs and is_binary(sql) do
    repo?(receiver, repos) and String.contains?(sql, "pg_advisory_xact_lock") and constant_key?(sql, rest)
  end

  defp constant_lock?(_node, _repos) do
    false
  end

  defp repo?({:__aliases__, _, _} = receiver, {repos, aliases}) do
    ModuleRef.refers_to_any?(receiver, repos, aliases)
  end

  defp repo?({:repo, _, context}, _repos) when is_atom(context) do
    true
  end

  defp repo?(_receiver, _repos) do
    false
  end

  defp constant_key?(sql, rest) do
    case rest do
      [params | _] when is_list(params) ->
        not Regex.match?(@param, sql) or Enum.all?(params, &literal?/1)

      [] ->
        not Regex.match?(@param, sql)

      _dynamic ->
        false
    end
  end

  defp literal?(value) when is_binary(value) or is_number(value) or is_atom(value) do
    true
  end

  defp literal?(_value) do
    false
  end

  defp line({_call, meta, _args}) do
    Keyword.get(meta, :line, 1)
  end

  defp constant_lock_issue(issue_meta, line_no) do
    format_issue(
      issue_meta,
      line_no: line_no,
      message:
        "pg_advisory_xact_lock with a constant key serializes every caller until the transaction ends; derive the key from the locked entity."
    )
  end
end
