defmodule CredoSnowplow.NoBareTaskInLiveView do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [
      render_async_helper: :render_async!,
      task_helpers: [:start_background]
    ],
    explanations: [
      check: """
      LiveViews and LiveComponents must not start background work with `Task.start`,
      `Task.async`, `Task.Supervisor.*` or a project task helper (by default any
      `*.start_background` call). Use `start_async/3` or `assign_async/3` instead.

      A bare task sends its result back with `send/2`, so a test has no way to wait
      for it. The task keeps running after the test ends, can reach real services and
      the shared database, and a test that injects the result message itself only
      races the real task. `start_async/3` and `assign_async/3` run only once the
      socket is connected, are cancelled with the LiveView, and can be awaited with a
      checked project helper (by default `render_async!/2`).

          # before
          MyAppWeb.TaskSupervisor.start_background(fn ->
            send(pid, {:posts_loaded, load_all_posts()})
          end)

          # after
          start_async(socket, :posts, fn -> load_all_posts() end)

      A `start_async/3` task is linked to the LiveView and dies with it. When the work
      must finish even if the user leaves (a batch of external writes, for example),
      run it through a detached supervisor helper inside `start_async/3`. Tests can
      still wait for it with the same helper.

          start_async(socket, :invites, fn ->
            MyAppWeb.TaskSupervisor.run_unlinked(fn -> send_invites(users) end)
          end)

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#never-start-a-bare-task-in-a-liveview
      """,
      params: [
        render_async_helper: "The name of the project helper that waits on async work and raises its failures.",
        task_helpers: "Function names that start background work on any module."
      ]
    ]

  @live_kinds [:live_view, :live_component]
  @live_modules [[:Phoenix, :LiveView], [:Phoenix, :LiveComponent]]
  @task_functions [:start, :start_link, :async]
  @supervisor_functions [:start_child, :async, :async_nolink]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    ast = SourceFile.ast(source_file)

    if live_module?(ast) do
      ast
      |> task_call_lines(Params.get(params, :task_helpers, __MODULE__))
      |> Enum.map(&issue(issue_meta, &1, params[:render_async_helper]))
    else
      []
    end
  end

  defp live_module?(ast) do
    ast
    |> Macro.prewalk(false, fn
      {:use, _meta, [_module, kind | _]} = node, _acc when kind in @live_kinds ->
        {node, true}

      {:use, _meta, [{:__aliases__, _, module} | _]} = node, acc ->
        {node, acc or module in @live_modules}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  defp task_call_lines(ast, task_helpers) do
    ast
    |> Macro.prewalk([], fn
      {{:., _, [{:__aliases__, _, [:Task]}, function]}, meta, _args} = node, acc
      when function in @task_functions ->
        {node, [meta[:line] | acc]}

      {{:., _, [{:__aliases__, _, [:Task, :Supervisor]}, function]}, meta, _args} = node, acc
      when function in @supervisor_functions ->
        {node, [meta[:line] | acc]}

      {{:., _, [{:__aliases__, _, _module}, function]}, meta, _args} = node, acc ->
        if function in task_helpers do
          {node, [meta[:line] | acc]}
        else
          {node, acc}
        end

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
    |> Enum.reverse()
  end

  defp issue(issue_meta, line_no, render_async_helper) do
    wait = if render_async_helper, do: " with #{render_async_helper}/2", else: ""

    format_issue(
      issue_meta,
      line_no: line_no,
      message:
        "LiveViews and LiveComponents must not start bare tasks. " <>
          "Use start_async/3 or assign_async/3 so tests can await the work#{wait}."
    )
  end
end
