defmodule CredoSnowplow.PutEnvWithAsync do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    explanations: [
      check: """
      `Application.put_env/3` mutates node-global state, so a test that writes it cannot run
      asynchronously without leaking that value into other concurrently-running tests.

      Note: this check only catches `async: true` occurrences in the test file itself.
      If a custom Case macro adds an `async: true` opt, it won't be reported by this check.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#never-write-global-state-in-async-files
      """
    ]

  alias CredoSnowplow.Helpers.AsyncTestFile

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    ast = SourceFile.ast(source_file)

    if calls_put_env?(ast) and AsyncTestFile.async_true?(ast) do
      [async_unsupported_issue(issue_meta)]
    else
      []
    end
  end

  defp calls_put_env?(ast) do
    ast
    |> Macro.prewalk(false, fn
      {{:., _, [{:__aliases__, _, [:Application]}, :put_env]}, _, _args} = node, _acc ->
        {node, true}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  defp async_unsupported_issue(issue_meta) do
    format_issue(
      issue_meta,
      line_no: 1,
      message: "Tests that call Application.put_env cannot run asynchronously since it mutates global state."
    )
  end
end
