defmodule CredoSnowplow.LiveViewEndsWithPendingExpect do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    explanations: [
      check: """
      A test that ends on `{:ok, _view, _html} = live(conn, path)` stops as soon as
      the LiveView has mounted. Anything the LiveView still has to do, such as a
      message it sent itself in mount (`send(self(), :load)`) or a
      `handle_params` follow-up, races the end of the test. When that work is what
      satisfies a Mox `expect`, `verify_on_exit!` fails whenever the test process
      exits first:

          expect(MyApp.Api.Mox, :fetch, fn _, _ -> :ok end)
          {:ok, _view, _html} = live(conn, ~p"/posts")

      End the test with a barrier on the LiveView process instead. `render(view)`
      is a call into the LiveView, so it returns only after every message already
      in its mailbox has been handled:

          {:ok, view, _html} = live(conn, ~p"/posts")
          render(view)

      Only files that import Mox and call `expect` are checked. A test that ends on
      a refused mount (`{:error, _} = live(...)`) has no LiveView left and is not
      reported.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#never-end-a-liveview-test-with-an-expectation-pending
      """
    ]

  @live_calls [:live, :live_isolated]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    ast = SourceFile.ast(source_file)

    if imports_mox?(ast) and calls_expect?(ast) do
      ast
      |> test_bodies()
      |> Enum.map(&last_expression/1)
      |> Enum.flat_map(&live_mount_line/1)
      |> Enum.map(&issue(issue_meta, &1))
    else
      []
    end
  end

  defp imports_mox?(ast) do
    ast
    |> Macro.prewalk(false, fn
      {:import, _meta, [{:__aliases__, _, [:Mox]} | _]} = node, _acc -> {node, true}
      node, acc -> {node, acc}
    end)
    |> elem(1)
  end

  defp calls_expect?(ast) do
    ast
    |> Macro.prewalk(false, fn
      {:expect, _meta, args} = node, _acc when is_list(args) -> {node, true}
      node, acc -> {node, acc}
    end)
    |> elem(1)
  end

  defp test_bodies(ast) do
    ast
    |> Macro.prewalk([], fn
      {:test, _meta, [_name | rest]} = node, acc when is_list(rest) -> {node, body(rest) ++ acc}
      node, acc -> {node, acc}
    end)
    |> elem(1)
  end

  defp body(args) do
    case List.last(args) do
      [{:do, body} | _] -> [body]
      _other -> []
    end
  end

  defp last_expression({:__block__, _meta, expressions}) when expressions != [] do
    List.last(expressions)
  end

  defp last_expression(expression) do
    expression
  end

  defp live_mount_line({:assert, _meta, [expression]}) do
    live_mount_line(expression)
  end

  defp live_mount_line({:=, _meta, [pattern, call]}) do
    if mounted_pattern?(pattern), do: live_call_line(call), else: []
  end

  defp live_mount_line(expression) do
    live_call_line(expression)
  end

  defp mounted_pattern?({:{}, _meta, [:ok | _]}) do
    true
  end

  defp mounted_pattern?(_pattern) do
    false
  end

  defp live_call_line({:|>, _meta, [_subject, call]}) do
    live_call_line(call)
  end

  defp live_call_line({call, meta, args}) when call in @live_calls and is_list(args) do
    [meta[:line]]
  end

  defp live_call_line({{:., _, [{:__aliases__, _, [:Phoenix, :LiveViewTest]}, call]}, meta, args})
       when call in @live_calls and is_list(args) do
    [meta[:line]]
  end

  defp live_call_line(_expression) do
    []
  end

  defp issue(issue_meta, line_no) do
    format_issue(
      issue_meta,
      line_no: line_no,
      message:
        "Test ends right after mounting a LiveView while a Mox `expect` may still be pending; end with `render(view)`"
    )
  end
end
