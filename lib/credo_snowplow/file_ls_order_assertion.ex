defmodule CredoSnowplow.FileLsOrderAssertion do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    explanations: [
      check: """
      `File.ls/1` and `File.ls!/1` can return filenames in different orders across
      filesystems and runs. Sort the names before asserting an exact list.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#sort-directory-listings-before-comparison
      """
    ]

  alias CredoSnowplow.Helpers.UnorderedAssertion

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)

    for line <- UnorderedAssertion.lines(SourceFile.ast(source_file), :file) do
      format_issue(issue_meta,
        line_no: line,
        message: "File.ls and File.ls! can return filenames in any order. Sort the names before comparing lists."
      )
    end
  end
end
