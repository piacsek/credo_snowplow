defmodule CredoSnowplow.UncheckedRenderAsync do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [render_async_helper: nil],
    explanations: [
      check: """
      Wait on async LiveView work with a checked project helper (for example
      `render_async!/2`), not with a plain `render_async/2`.

      A checked helper waits for completion and raises when async work crashes.
      To identify an imported wrapper that shares the name `render_async`, set
      `render_async_helper: {Acme.Live, :render_async}`. Bare Phoenix calls still
      get checked outside that import.

      Plain `render_async/2` has two problems:

        * It waits `assert_receive_timeout` (100ms unless the project configures
          it). Database-heavy `assign_async/3` or `start_async/3` work on a loaded
          CI runner can take longer, and the test fails with "expected async
          processes to finish".
        * LiveView catches exceptions raised inside the task and parks them on the
          assign as `%AsyncResult{failed: reason}`. Nothing re-raises them, so a
          crash or a `Mox.UnexpectedCallError` never reaches ExUnit and the test
          passes or fails on the wrong signal.

      A checked helper waits a few seconds, prints the LiveView's state when it
      times out, and re-raises a failed `AsyncResult` as the original error.

      Every local call is reported, including `view |> render_async` and
      `&render_async/1`. A call on an element (`view |> element(...) |>
      render_async()`) is left alone, because the checked helper only takes a view.

      A test that means to leave a failure in place, one asserting the failure
      path itself, calls `Phoenix.LiveViewTest.render_async/2` explicitly. This
      check ignores the qualified call.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#wait-for-async-work-through-one-checked-helper
      """,
      params: [
        render_async_helper: "Checked wait helper, as a function name or {Module, :function}."
      ]
    ]

  alias CredoSnowplow.Helpers.ModuleRef
  alias CredoSnowplow.Helpers.ScopedCalls

  @unchecked_call :render_async

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    checked_call = params[:render_async_helper]

    source_file
    |> SourceFile.ast()
    |> resolve_helper(checked_call)
    |> unchecked_call_lines()
    |> Enum.map(&issue(issue_meta, &1, checked_call))
  end

  defp resolve_helper(ast, {module, @unchecked_call}) do
    ScopedCalls.resolve(ast, [{ModuleRef.segments(module), @unchecked_call}])
  end

  defp resolve_helper(ast, _helper), do: ast

  defp unchecked_call_lines(ast) do
    ast
    |> Macro.prewalk([], &collect/2)
    |> elem(1)
    |> Enum.reverse()
  end

  defp collect({:|>, meta, [left, {@unchecked_call, _call_meta, _args}]} = node, acc) do
    if element?(left) do
      {{:|>, meta, [left, :element_call]}, acc}
    else
      {node, acc}
    end
  end

  defp collect({@unchecked_call, _meta, [first | _rest]} = node, acc) do
    if element?(first) do
      {:element_call, acc}
    else
      {node, [line(node) | acc]}
    end
  end

  defp collect({@unchecked_call, _meta, args} = node, acc) when is_list(args) or is_nil(args) do
    {node, [line(node) | acc]}
  end

  defp collect(node, acc) do
    {node, acc}
  end

  defp element?({:element, _meta, args}) when is_list(args) do
    true
  end

  defp element?({:|>, _meta, [_left, right]}) do
    element?(right)
  end

  defp element?(_node) do
    false
  end

  defp line({_call, meta, _args}) do
    meta[:line]
  end

  defp issue(issue_meta, line_no, checked_call) do
    advice =
      if checked_call do
        "Use `#{ScopedCalls.helper_name(checked_call)}` to check the result."
      else
        "Check the result for failures after waiting."
      end

    format_issue(issue_meta,
      line_no: line_no,
      message: "`#{@unchecked_call}` can hide async task failures. #{advice}"
    )
  end
end
