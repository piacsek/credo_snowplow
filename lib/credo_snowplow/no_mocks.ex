defmodule CredoSnowplow.NoMocks do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    explanations: [
      check: """
      Don't reference `Mock` modules (modules whose last segment is `Mock` or `Mox`, such as
      `MyApp.HTTPClient.Mock`; `MyApp.HTTPClientMock` is not reported) in config files that apply
      outside of test or dev, as it violates the principle of least surprise.

      The check reports every file it runs on, so scope it with `files: %{included: [...]}` on its
      tuple. Credo's default top-level `files.included` has no `config/`, so the consuming project
      must add `"config/"` to the top-level `files.included` of its `.credo.exs` for this check to
      see anything.
      """
    ]

  @mock_module_suffixes [:Mock, :Mox]

  def run(%SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)

    Credo.Code.prewalk(source_file, &traverse(&1, &2, issue_meta))
  end

  defp traverse({:__aliases__, meta, segments} = ast, issues, issue_meta) do
    if mock_module?(segments),
      do: {ast, [issue_for(issue_meta, meta[:line]) | issues]},
      else: {ast, issues}
  end

  defp traverse(ast, issues, _), do: {ast, issues}

  defp issue_for(issue_meta, line_no) do
    format_issue(
      issue_meta,
      message: "Mock modules should not be referenced in config files",
      line_no: line_no
    )
  end

  defp mock_module?(segments) do
    segments
    |> List.last()
    |> case do
      suffix when suffix in @mock_module_suffixes -> true
      _ -> false
    end
  end
end
