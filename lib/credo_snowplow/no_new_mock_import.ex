defmodule CredoSnowplow.NoNewMockImport do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    explanations: [
      check: """
      New tests must not use the Mock library or :meck. Use a Mox behaviour instead.

      Mock and :meck replace a module for every process on the node, so the test must run
      sync. When the suite runs with --cover and a mock of a cover-compiled module is
      unloaded while another process still runs it (for example a LiveView timer that fires
      after with_mocks returns), :meck crashes in meck_proc:restore_original with a MatchError
      on cover:compile_beam/1 and takes the test down. A CI run without coverage never shows this.

      Files that already use Mock can be listed in this check's `files: %{excluded: [...]}` in
      .credo.exs. Keep that list shrinking: when you migrate a file to Mox, remove it from the list.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#replace-module-swapping-mocks-with-mox
      """
    ]

  @bare_macros [
    :with_mock,
    :with_mocks,
    :test_with_mock,
    :test_with_mocks,
    :setup_with_mocks,
    :mock_modules,
    :called,
    :passthrough,
    :in_series,
    :call_history,
    :assert_called,
    :assert_called_exactly,
    :assert_called_at_least,
    :assert_not_called
  ]

  @message "Use a Mox behaviour instead of Mock or :meck. They patch modules globally and crash under --cover."

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    ast = SourceFile.ast(source_file)
    mock_aliased? = aliases_mock?(ast)

    ast
    |> Macro.prewalk([], &collect(&1, &2, mock_aliased?))
    |> elem(1)
    |> Enum.reverse()
    |> Enum.map(&issue(issue_meta, &1))
  end

  defp aliases_mock?(ast) do
    {_ast, found?} = Macro.prewalk(ast, false, &find_mock_alias/2)
    found?
  end

  defp find_mock_alias({:alias, _, [_target, opts]} = node, acc) when is_list(opts) do
    {node, acc or match?({:__aliases__, _, [:Mock]}, Keyword.get(opts, :as))}
  end

  defp find_mock_alias({:alias, _, [{{:., _, [_base, :{}]}, _, children}]} = node, acc) do
    {node, acc or Enum.any?(children, &child_ends_in_mock?/1)}
  end

  defp find_mock_alias({:alias, _, [target]} = node, acc) do
    {node, acc or ends_in_mock?(target)}
  end

  defp find_mock_alias(node, acc) do
    {node, acc}
  end

  defp ends_in_mock?({:__aliases__, _, [_, _ | _] = parts}) do
    List.last(parts) == :Mock
  end

  defp ends_in_mock?(_node) do
    false
  end

  defp child_ends_in_mock?({:__aliases__, _, [_ | _] = parts}) do
    List.last(parts) == :Mock
  end

  defp child_ends_in_mock?(_node) do
    false
  end

  defp collect({:import, meta, [{:__aliases__, _, [:Mock]} | _]} = node, acc, _mock_aliased?) do
    {node, [meta[:line] | acc]}
  end

  defp collect({{:., meta, [{:__aliases__, _, [:Mock]}, _fun]}, _, args} = node, acc, false)
       when is_list(args) do
    {node, [meta[:line] | acc]}
  end

  defp collect(node, acc, _mock_aliased?) do
    collect(node, acc)
  end

  defp collect({{:., meta, [:meck, _fun]}, _, args} = node, acc) when is_list(args) do
    {node, [meta[:line] | acc]}
  end

  defp collect({name, meta, args} = node, acc) when name in @bare_macros and is_list(args) do
    {node, [meta[:line] | acc]}
  end

  defp collect(node, acc) do
    {node, acc}
  end

  defp issue(issue_meta, line_no) do
    format_issue(issue_meta, line_no: line_no, message: @message)
  end
end
