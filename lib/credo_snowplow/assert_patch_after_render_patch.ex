defmodule CredoSnowplow.AssertPatchAfterRenderPatch do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    explanations: [
      check: """
      `render_patch/2` sends a `{:patch, ...}` notification for its own path to the
      test process before it returns. A later `assert_patch(view)`, or
      `assert_patch(view, same_path)`, takes that stale notification instead of the
      patch the LiveView pushes in response to an event. The test mailbox is FIFO,
      so the assertion always passes, even when the LiveView never patches:

          render_patch(view, ~p"/posts?page=2")
          assert_patch(view)

      Drain the notification right after `render_patch`, with the same path, then
      assert the LiveView's own patch with its explicit path:

          render_patch(view, ~p"/posts?page=2")
          assert_patch(view, ~p"/posts?page=2")
          assert_patch(view, ~p"/posts")

      Inside one `test`, `setup`, `def` or `defp` body, the check reports the first
      `assert_patch` on the same view, after an undrained `render_patch`, that is
      bare (or takes only a timeout) or names the same path. An `assert_patch` with
      a different path is allowed.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#assert-the-patch-the-page-pushes
      """
    ]

  @bodies [:test, :setup, :setup_all, :def, :defp]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)

    source_file
    |> SourceFile.ast()
    |> bodies()
    |> Enum.flat_map(&stale_assert_lines/1)
    |> Enum.sort()
    |> Enum.map(&issue(issue_meta, &1))
  end

  defp bodies(ast) do
    ast
    |> Macro.prewalk([], fn
      {name, _meta, args} = node, acc when name in @bodies and is_list(args) ->
        {node, do_body(List.last(args), acc)}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  defp do_body(opts, acc) when is_list(opts) do
    case Keyword.fetch(opts, :do) do
      {:ok, body} -> [body | acc]
      :error -> acc
    end
  end

  defp do_body(_args, acc) do
    acc
  end

  defp stale_assert_lines(body) do
    body
    |> statements()
    |> Enum.reduce({%{}, nil, []}, &scan_statement/2)
    |> elem(2)
  end

  defp statements({:__block__, _meta, statements}) do
    Enum.flat_map(statements, &statements/1)
  end

  defp statements({name, meta, args} = statement) when is_list(args) and args != [] do
    case List.last(args) do
      [{:do, _body} | _rest] = blocks ->
        [{name, meta, Enum.drop(args, -1)} | Enum.flat_map(blocks, fn {_key, body} -> statements(body) end)]

      _other ->
        [statement]
    end
  end

  defp statements(statement) do
    [statement]
  end

  defp scan_statement(statement, {pending, previous_render, lines}) do
    events = events(statement)

    case {previous_render, events} do
      {{view, path}, [{:assert, view, path, _line}]} ->
        {Map.delete(pending, view), nil, lines}

      _other ->
        {pending, lines} = Enum.reduce(events, {pending, lines}, &apply_event/2)
        {pending, last_render(events), lines}
    end
  end

  defp apply_event({:render, view, path, _line}, {pending, lines}) do
    {Map.put(pending, view, path), lines}
  end

  defp apply_event({:assert, view, path, line}, {pending, lines}) do
    case Map.fetch(pending, view) do
      {:ok, pending_path} when path in [nil, pending_path] -> {Map.delete(pending, view), [line | lines]}
      _other -> {pending, lines}
    end
  end

  defp last_render(events) do
    case List.last(events) do
      {:render, view, path, _line} -> {view, path}
      _other -> nil
    end
  end

  defp events(statement) do
    statement
    |> Macro.prewalk([], &collect_event/2)
    |> elem(1)
    |> Enum.reverse()
  end

  defp collect_event({:|>, _meta, [view, {:render_patch, meta, [path]}]}, acc) do
    {view, [{:render, strip(view), strip(path), meta[:line]} | acc]}
  end

  defp collect_event({:|>, _meta, [view, {:assert_patch, meta, args}]}, acc) when is_list(args) do
    {view, [{:assert, strip(view), expected_path(args), meta[:line]} | acc]}
  end

  defp collect_event({:render_patch, meta, [view, path]} = node, acc) do
    {node, [{:render, strip(view), strip(path), meta[:line]} | acc]}
  end

  defp collect_event({:assert_patch, meta, [view | args]} = node, acc) do
    {node, [{:assert, strip(view), expected_path(args), meta[:line]} | acc]}
  end

  defp collect_event(node, acc) do
    {node, acc}
  end

  defp expected_path([]) do
    nil
  end

  defp expected_path([timeout]) when is_integer(timeout) do
    nil
  end

  defp expected_path([path | _timeout]) do
    strip(path)
  end

  defp strip(ast) do
    Macro.prewalk(ast, fn
      {name, _meta, args} -> {name, [], args}
      node -> node
    end)
  end

  defp issue(issue_meta, line_no) do
    format_issue(
      issue_meta,
      line_no: line_no,
      message:
        "This `assert_patch` takes the notification of an earlier `render_patch`. " <>
          "Drain it right after `render_patch` with the same path, then assert the LiveView's patch explicitly"
    )
  end
end
