defmodule CredoSnowplow.ShortBarrierTimeout do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [min_timeout: 1_000, render_async_helper: nil],
    explanations: [
      check: """
      Do not give a test barrier a timeout below the configured minimum (1_000 ms by default).

      `assert_receive`, `assert_redirect`, `assert_patch`, `assert_push_event`,
      `Task.await`, `Task.await_many`, `render_async` and the project's checked
      helper (such as `render_async!`) wait for another process. On a loaded CI
      runner that work can take longer than a few hundred milliseconds, so a short
      timeout fails a correct test. A passing test returns as soon as the message
      arrives, so a longer wait costs nothing.

      Leave the timeout out to use the function's default or pass at least the
      minimum. Raising ExUnit's `assert_receive_timeout` does not change Task waits.

      The check reads integer literals and integer module attributes defined in
      the same file (`@timeout 500`). `refute_receive` and `refute_push_event` are
      not checked: a short refute window is intentional. Neither is a barrier
      inside `assert_raise` or `catch_exit`, where a timeout may be intentional.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#never-wait-less-than-one-second
      """,
      params: [
        min_timeout: "Minimum explicit timeout in milliseconds, as a positive integer. The cutoff itself is allowed.",
        render_async_helper: "The name of the project helper that waits on async work and raises its failures."
      ]
    ]

  use CredoSnowplow.Helpers.RequiredParams, optional: [min_timeout: {:positive_integer, 1_000}]

  alias CredoSnowplow.Helpers.ScopedCalls

  @task_waits [:await, :await_many]
  @task_calls Enum.map(@task_waits, &{[:Task], &1})
  @last_argument_timeouts [:assert_redirect, :assert_patch, :assert_push_event, :render_async]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    ast = ScopedCalls.resolve(SourceFile.ast(source_file), @task_calls)
    minimum = Params.get(params, :min_timeout, __MODULE__)
    attributes = integer_attributes(ast)
    timeouts = @last_argument_timeouts ++ List.wrap(Params.get(params, :render_async_helper, __MODULE__))

    ast
    |> Macro.prewalk([], fn node, acc -> collect(node, acc, attributes, timeouts) end)
    |> elem(1)
    |> Enum.filter(fn {_line, timeout} -> timeout < minimum end)
    |> Enum.reverse()
    |> Enum.map(fn {line_no, timeout} -> issue(issue_meta, line_no, timeout, minimum) end)
  end

  defp integer_attributes(ast) do
    ast
    |> Macro.prewalk(%{}, fn
      {:@, _meta, [{name, _attr_meta, [value]}]} = node, acc when is_atom(name) and is_integer(value) ->
        {node, Map.put(acc, name, value)}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  defp collect({macro, _, _}, acc, _attributes, _timeouts) when macro in [:assert_raise, :catch_exit] do
    {nil, acc}
  end

  defp collect({{:., _, [{:__aliases__, _, [:ExUnit, :Assertions]}, :catch_exit]}, _, _}, acc, _, _) do
    {nil, acc}
  end

  defp collect({:|>, _, [_, {:catch_exit, _, []}]}, acc, _, _), do: {nil, acc}

  defp collect({{:., _, [{:__aliases__, _, [:Task]}, fun]}, meta, [_, timeout]} = node, acc, attributes, _)
       when fun in @task_waits do
    {node, add_timeout(acc, meta, timeout, attributes)}
  end

  defp collect({:|>, meta, [left, {call, call_meta, args}]} = node, acc, attributes, timeouts)
       when is_list(args) do
    if call in timeouts do
      {{:|>, meta, [left, :piped_call]}, report({call, call_meta, [:piped | args]}, acc, attributes, timeouts)}
    else
      collect_call(node, acc, attributes, timeouts)
    end
  end

  defp collect(node, acc, attributes, timeouts) do
    collect_call(node, acc, attributes, timeouts)
  end

  defp collect_call({call, _meta, args} = node, acc, attributes, timeouts) when is_atom(call) and is_list(args) do
    {node, report(node, acc, attributes, timeouts)}
  end

  defp collect_call(node, acc, _attributes, _timeouts) do
    {node, acc}
  end

  defp report({:assert_receive, meta, [_pattern, timeout | _message]}, acc, attributes, _timeouts) do
    add_timeout(acc, meta, timeout, attributes)
  end

  defp report({call, meta, [_first, _second | _rest] = args}, acc, attributes, timeouts) do
    if call in timeouts do
      add_timeout(acc, meta, List.last(args), attributes)
    else
      acc
    end
  end

  defp report(_node, acc, _attributes, _timeouts) do
    acc
  end

  defp add_timeout(acc, meta, timeout_ast, attributes) do
    case resolve(timeout_ast, attributes) do
      timeout when is_integer(timeout) -> [{meta[:line], timeout} | acc]
      _other -> acc
    end
  end

  defp resolve(value, _attributes) when is_integer(value) do
    value
  end

  defp resolve({:@, _meta, [{name, _attr_meta, context}]}, attributes) when is_atom(context) do
    Map.get(attributes, name)
  end

  defp resolve(_value, _attributes) do
    nil
  end

  defp issue(issue_meta, line_no, timeout, minimum) do
    format_issue(
      issue_meta,
      line_no: line_no,
      message: "Barrier timeout of #{timeout} ms is below #{minimum} ms; use the default or at least #{minimum}"
    )
  end
end
