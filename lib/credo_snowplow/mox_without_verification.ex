defmodule CredoSnowplow.MoxWithoutVerification do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    explanations: [
      check: """
      Please call `setup :verify_on_exit!` when using Mox to make sure that expectations are enforced.
      """
    ]

  @mox_module :Mox
  @mock_verification_statement :verify_on_exit!

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    ast = SourceFile.ast(source_file)

    if imports_mox?(ast) and lacks_mock_verification_statement?(ast) do
      [mock_verification_issue(issue_meta)]
    else
      []
    end
  end

  defp imports_mox?(ast) do
    ast
    |> Macro.prewalk([], fn
      {:import, _meta, [module_ast]} = node, acc -> {node, [module_ast | acc]}
      node, acc -> {node, acc}
    end)
    |> elem(1)
    |> Enum.map(fn {_, _, imported_module} -> imported_module end)
    |> Enum.member?([@mox_module])
  end

  defp lacks_mock_verification_statement?(ast) do
    {_, setup_statements} =
      Macro.prewalk(ast, [], fn
        {:setup, _meta, [module_ast]} = node, acc -> {node, [module_ast | acc]}
        node, acc -> {node, acc}
      end)

    @mock_verification_statement not in setup_statements
  end

  defp mock_verification_issue(issue_meta) do
    format_issue(
      issue_meta,
      line_no: 1,
      message:
        "When importing Mox, you should add `setup :#{@mock_verification_statement}` to ensure expectations are enforced"
    )
  end
end
