defmodule CredoSnowplow.MockWithAsync do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    explanations: [
      check: """
      As stated on the library's docs, Mock-based tests cannot run asynchronously due to global side effects.

      Note: this check only catches `async: true` occurrences in the test file itself.
      If a custom Case macro adds an `async: true` opt, it won't be reported by this check.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#replace-module-swapping-mocks-with-mox
      """
    ]

  alias CredoSnowplow.Helpers.AsyncTestFile

  @mock_module :Mock

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    ast = SourceFile.ast(source_file)

    if imports_mock?(ast) and AsyncTestFile.async_true?(ast) do
      [async_unsupported_issue(issue_meta)]
    else
      []
    end
  end

  defp imports_mock?(ast) do
    imported_modules =
      ast
      |> Macro.prewalk([], fn
        {:import, _meta, [{_, _, imported_module}]} = node, acc -> {node, [imported_module | acc]}
        node, acc -> {node, acc}
      end)
      |> elem(1)
      |> List.flatten()

    @mock_module in imported_modules
  end

  defp async_unsupported_issue(issue_meta) do
    format_issue(
      issue_meta,
      line_no: 1,
      message: "Tests that import Mock cannot run asynchronously since this library alters global state."
    )
  end
end
