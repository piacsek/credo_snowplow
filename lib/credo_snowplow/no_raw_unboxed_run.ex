defmodule CredoSnowplow.NoRawUnboxedRun do
  alias CredoSnowplow.Helpers.AsyncTestFile
  alias CredoSnowplow.Helpers.ScopedCalls

  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [
      commit_helper_module: nil,
      commit_helpers: []
    ],
    explanations: [
      check: """
      Rows committed with `Sandbox.unboxed_run` outlive the test. Database
      triggers and the code under test can write rows to other tables (job
      queues, audit logs) for them, so a later test that asserts on a whole
      table sees extra rows and fails.

      Use a helper for committed writes and arrange cleanup for every affected
      table, including changes made by triggers. Configure both
      `commit_helper_module` and `commit_helpers` to check for calls to that
      helper in async tests.

      A module that commits rows must not be `async: true`: async modules run
      alongside each other, so committed rows reach tests running at the same
      time. Async is judged per `defmodule`, and a missing `async:` option
      counts as sync.

      The check matches the configured module and function, including aliased
      and imported calls. Another module with the same last segment is unrelated.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#commit-outside-the-sandbox-only-through-a-cleanup-helper
      """,
      params: [
        commit_helper_module: "The module whose helpers commit rows outside the sandbox.",
        commit_helpers:
          "The functions of the commit helper module that commit rows outside the sandbox. " <>
            "The first one is named in messages."
      ]
    ]

  use CredoSnowplow.Helpers.RequiredParams,
    together: [commit_helper_module: {:module, Acme.DB}, commit_helpers: {:function_list, [:committed]}]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    helpers = ScopedCalls.commit_helpers(params)
    ast = ScopedCalls.resolve_sandbox(SourceFile.ast(source_file), helpers)
    commit_helper_module = Params.get(params, :commit_helper_module, __MODULE__)
    commit_helpers = Params.get(params, :commit_helpers, __MODULE__)
    raw_message = raw_message(commit_helper_module, commit_helpers)
    raw_issues = Enum.map(raw_unboxed_run_lines(ast), &issue(issue_meta, &1, raw_message))
    async_issues = async_issues(ast, issue_meta, commit_helper_module, helpers)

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

  defp async_issues(_ast, _issue_meta, _module, []), do: []

  defp async_issues(ast, issue_meta, module, helpers) do
    message = "Modules that commit rows through #{inspect(module)} must not be async: true."

    ast
    |> AsyncTestFile.async_true_module_bodies()
    |> Enum.flat_map(fn body -> call_lines(body, fn parts, fun -> {parts, fun} in helpers end) end)
    |> Enum.map(&issue(issue_meta, &1, message))
  end

  defp raw_unboxed_run_lines(ast) do
    call_lines(ast, fn parts, fun -> fun == :unboxed_run and ScopedCalls.sandbox?(parts) end)
  end

  defp call_lines(ast, matches?) do
    ast
    |> Macro.prewalk([], fn
      {{:., meta, [{:__aliases__, _, parts}, fun]}, _, _} = node, acc ->
        if matches?.(parts, fun), do: {node, [Keyword.get(meta, :line, 1) | acc]}, else: {node, acc}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
    |> Enum.reverse()
  end

  defp issue(issue_meta, line_no, message) do
    format_issue(issue_meta, line_no: line_no, message: message)
  end
end
