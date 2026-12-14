defmodule CredoSnowplow.EmptyCaptureWithAsync do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    explanations: [
      check: """
      `capture_log/2`, `with_log/2` and `capture_io(:stderr, ...)` collect output from every
      process in the VM. In an `async: true` module, a concurrent test can log or warn
      during the capture window. An assertion on the exact text, including an empty string,
      or the exact line count can fail when that extra output arrives.

      Assert the function's return value instead, or match a line that carries the test's own
      id.

      Note: this check only catches `async: true` occurrences in the test file itself.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#never-assert-an-empty-or-exact-log-capture-in-async-tests
      """
    ]

  alias CredoSnowplow.Helpers.AsyncTestFile

  @capture_log_modules [[:ExUnit, :CaptureLog], [:CaptureLog]]
  @capture_io_modules [[:ExUnit, :CaptureIO], [:CaptureIO]]
  @stderr_devices [:stderr, :standard_error]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)

    source_file
    |> SourceFile.ast()
    |> AsyncTestFile.async_true_module_bodies()
    |> test_bodies()
    |> Enum.flat_map(&violation_lines/1)
    |> Enum.sort()
    |> Enum.map(&issue(issue_meta, &1))
  end

  defp test_bodies(ast) do
    ast
    |> Macro.prewalk([], fn
      {:test, _meta, [_name | rest]} = node, acc ->
        {node, block_bodies(rest) ++ acc}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  defp block_bodies(args) do
    Enum.flat_map(args, fn
      [{:do, body} | _rest] -> [body]
      _other -> []
    end)
  end

  defp violation_lines(body) do
    vars = captured_vars(body)

    body
    |> Macro.prewalk([], fn
      {macro, meta, [expression | _message]} = node, acc when macro in [:assert, :refute] ->
        if violation?(macro, expression, vars) do
          {node, [meta[:line] | acc]}
        else
          {node, acc}
        end

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  defp captured_vars(body) do
    body
    |> Macro.prewalk(MapSet.new(), fn
      {:=, _meta, [pattern, call]} = node, acc ->
        {node, add_bound(acc, pattern, call)}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  defp add_bound(acc, {name, _meta, context}, call) when is_atom(name) and is_atom(context) do
    if capture_call?(call), do: MapSet.put(acc, name), else: acc
  end

  defp add_bound(acc, {_result, {name, _meta, context}}, call) when is_atom(name) and is_atom(context) do
    if with_log_call?(call), do: MapSet.put(acc, name), else: acc
  end

  defp add_bound(acc, _pattern, _call) do
    acc
  end

  defp violation?(:assert, {op, _meta, [left, right]}, vars) when op in [:==, :===] do
    exact_comparison?(left, right, vars) or line_count?(left, vars) or line_count?(right, vars)
  end

  defp violation?(:assert, {:=, _meta, [pattern, value]}, vars) when is_list(pattern) do
    split_of_capture?(value, vars)
  end

  defp violation?(:refute, {op, _meta, [left, right]}, vars) when op in [:!=, :!==] do
    exact_comparison?(left, right, vars)
  end

  defp violation?(_macro, _expression, _vars) do
    false
  end

  defp exact_comparison?(left, right, vars) do
    (is_binary(right) and captured?(left, vars)) or (is_binary(left) and captured?(right, vars))
  end

  defp line_count?({:length, _meta, [value]}, vars) do
    split_of_capture?(value, vars)
  end

  defp line_count?({:|>, _meta, [value, {:length, _length_meta, []}]}, vars) do
    split_of_capture?(value, vars)
  end

  defp line_count?(_expression, _vars) do
    false
  end

  defp split_of_capture?(
         {{:., _meta, [{:__aliases__, _alias_meta, [:String]}, :split]}, _call_meta, [value | _]},
         vars
       ) do
    captured?(value, vars)
  end

  defp split_of_capture?(
         {:|>, _meta, [value, {{:., _dot_meta, [{:__aliases__, _alias_meta, [:String]}, :split]}, _call_meta, _args}]},
         vars
       ) do
    captured?(value, vars)
  end

  defp split_of_capture?(_expression, _vars) do
    false
  end

  defp captured?({name, _meta, context}, vars) when is_atom(name) and is_atom(context) do
    MapSet.member?(vars, name)
  end

  defp captured?(expression, _vars) do
    capture_call?(expression)
  end

  defp capture_call?({:capture_log, _meta, args}) when is_list(args) do
    true
  end

  defp capture_call?({:capture_io, _meta, [device | _]}) do
    device in @stderr_devices
  end

  defp capture_call?({{:., _meta, [{:__aliases__, _alias_meta, module}, :capture_log]}, _call_meta, _args}) do
    module in @capture_log_modules
  end

  defp capture_call?({{:., _meta, [{:__aliases__, _alias_meta, module}, :capture_io]}, _call_meta, [device | _]}) do
    module in @capture_io_modules and device in @stderr_devices
  end

  defp capture_call?(_expression) do
    false
  end

  defp with_log_call?({:with_log, _meta, args}) when is_list(args) do
    true
  end

  defp with_log_call?({{:., _meta, [{:__aliases__, _alias_meta, module}, :with_log]}, _call_meta, _args}) do
    module in @capture_log_modules
  end

  defp with_log_call?(_expression) do
    false
  end

  defp issue(issue_meta, line_no) do
    format_issue(
      issue_meta,
      line_no: line_no,
      message:
        "Async captures can include output from other tests. Assert the return value or match distinctive text with the test's own id."
    )
  end
end
