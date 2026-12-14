defmodule CredoSnowplow.TaskAsyncStreamOrderAssertion do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    explanations: [
      check: """
      With `ordered: false`, `Task.async_stream` can yield a faster task's result
      before a slower one. Keep ordered delivery when input order matters, or sort
      both lists when comparing only the results.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#compare-unordered-task-results-by-value
      """
    ]

  alias CredoSnowplow.Helpers.UnorderedAssertion

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)

    for line <- UnorderedAssertion.lines(SourceFile.ast(source_file), :task) do
      format_issue(issue_meta,
        line_no: line,
        message:
          "Task.async_stream with ordered: false can yield results in any order. Keep ordered delivery or sort both lists."
      )
    end
  end
end
