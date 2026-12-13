defmodule CredoSnowplow.NoRawUnboxedRun do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [
      commit_helper_module: MyApp.CommitHelpers,
      commit_helpers: [:committed]
    ],
    explanations: [
      check: """
      Rows committed with `Sandbox.unboxed_run` outlive the test. Database
      triggers and the code under test can write rows to other tables (job
      queues, audit logs) for them, so a later test that asserts on a whole
      table sees extra rows and fails.

      Commit through a helper module that cleans up after the test instead,
      by default `MyApp.CommitHelpers.committed/1`. Such a helper records the highest
      ids of the affected tables on its first call in a test and deletes every
      row above them when the test exits.

      A module that commits rows must not be `async: true`: async modules run
      alongside each other, so committed rows reach tests running at the same
      time. Async is judged per `defmodule`, and a missing `async:` option
      counts as sync.

      The helper module is matched on the last segment of its alias, so
      `alias MyApp.CommitHelpers` followed by `CommitHelpers.committed/1` counts.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#commit-outside-the-sandbox-only-through-a-cleanup-helper
      """,
      params: [
        commit_helper_module: "The module whose helpers commit rows outside the sandbox and clean them up.",
        commit_helpers:
          "The functions of the commit helper module that commit rows outside the sandbox. " <>
            "The first one is named in messages."
      ]
    ]

  use CredoSnowplow.Helpers.RequiredParams,
    together: [commit_helper_module: {:module, Acme.DB}, commit_helpers: {:function_list, [:committed]}]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    ast = SourceFile.ast(source_file)
    commit_helper_module = Params.get(params, :commit_helper_module, __MODULE__)
    commit_helpers = Params.get(params, :commit_helpers, __MODULE__)
    raw_message = raw_message(params[:commit_helper_module], params[:commit_helpers])
    raw_issues = Enum.map(raw_unboxed_run_lines(ast), &issue(issue_meta, &1, raw_message))
    async_issues = async_issues(ast, issue_meta, commit_helper_module, commit_helpers)

    Enum.sort_by(raw_issues ++ async_issues, & &1.line_no)
  end

  defp raw_message(module, helpers) do
    helper =
      case helpers do
        [name | _] when not is_nil(module) -> "#{inspect(module)}.#{name}"
        _ -> "a commit helper"
      end

    "Sandbox.unboxed_run can leave committed rows behind. Use #{helper} and arrange cleanup."
  end

  defp async_issues(ast, issue_meta, module, [_ | _] = helpers) when not is_nil(module) do
    helper_alias = module |> Module.split() |> List.last() |> String.to_atom()
    message = "Modules that commit rows through #{inspect(module)} must not be async: true."

    ast
    |> async_commit_helper_lines(helper_alias, helpers)
    |> Enum.map(&issue(issue_meta, &1, message))
  end

  defp async_issues(_ast, _issue_meta, _module, _helpers), do: []

  defp raw_unboxed_run_lines(ast) do
    ast
    |> Macro.prewalk([], fn
      {{:., meta, [{:__aliases__, _, aliases}, :unboxed_run]}, _, _args} = node, acc ->
        if List.last(aliases) == :Sandbox do
          {node, [Keyword.get(meta, :line, 1) | acc]}
        else
          {node, acc}
        end

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
    |> Enum.reverse()
  end

  defp async_commit_helper_lines(ast, helper_alias, commit_helpers) do
    ast
    |> modules()
    |> Enum.filter(&async_module?/1)
    |> Enum.flat_map(&commit_helper_call_lines(&1, helper_alias, commit_helpers))
  end

  defp modules(ast) do
    ast
    |> Macro.prewalk([], fn
      {:defmodule, _, [_name, [do: body]]} = node, acc ->
        {node, [body | acc]}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
    |> Enum.reverse()
  end

  defp async_module?(body) do
    body
    |> top_level_expressions()
    |> Enum.any?(fn
      {:use, _, [_case, opts]} when is_list(opts) -> Keyword.get(opts, :async) == true
      _expression -> false
    end)
  end

  defp commit_helper_call_lines(body, helper_alias, commit_helpers) do
    imported? = imports_commit_helpers?(body, helper_alias)

    body
    |> Macro.prewalk([], fn
      {{:., meta, [{:__aliases__, _, aliases}, fun]}, _, _args} = node, acc ->
        if fun in commit_helpers and List.last(aliases) == helper_alias do
          {node, [Keyword.get(meta, :line, 1) | acc]}
        else
          {node, acc}
        end

      {fun, meta, args} = node, acc when is_atom(fun) and is_list(args) ->
        if imported? and fun in commit_helpers do
          {node, [Keyword.get(meta, :line, 1) | acc]}
        else
          {node, acc}
        end

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
    |> Enum.reverse()
  end

  defp imports_commit_helpers?(body, helper_alias) do
    body
    |> top_level_expressions()
    |> Enum.any?(fn
      {:import, _, [{:__aliases__, _, aliases} | _opts]} -> List.last(aliases) == helper_alias
      _expression -> false
    end)
  end

  defp top_level_expressions({:__block__, _, expressions}) do
    expressions
  end

  defp top_level_expressions(expression) do
    [expression]
  end

  defp issue(issue_meta, line_no, message) do
    format_issue(issue_meta, line_no: line_no, message: message)
  end
end
