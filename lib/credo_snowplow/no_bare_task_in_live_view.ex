defmodule CredoSnowplow.NoBareTaskInLiveView do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [
      render_async_helper: nil,
      task_helpers: []
    ],
    explanations: [
      check: """
      LiveViews and LiveComponents must not start background work with `Task.start`,
      `Task.async`, `Task.Supervisor.*` or a configured project task helper.
      Use `start_async/3` or `assign_async/3` instead. For example, set
      `task_helpers: [{Acme.Jobs, :start_background}]` to check that specific
      wrapper, including aliases and imports.

      A bare task sends its result back with `send/2`, so a test has no way to wait
      for it. The task keeps running after the test ends, can reach real services and
      the shared database, and a test that injects the result message itself only
      races the real task. `start_async/3` and `assign_async/3` run only once the
      socket is connected, are cancelled with the LiveView, and can be awaited with a
      checked project helper (for example `render_async!/2`).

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
        render_async_helper: "Checked wait helper, as a function name or {Module, :function}.",
        task_helpers: "List of {Module, :function} pairs or function names that match any remote module."
      ]
    ]

  alias CredoSnowplow.Helpers.AsyncTestFile
  alias CredoSnowplow.Helpers.ModuleRef
  alias CredoSnowplow.Helpers.ScopedCalls

  @live_kinds [:live_view, :live_component]
  @live_modules [[:Phoenix, :LiveView], [:Phoenix, :LiveComponent]]
  @task_calls [
    {[:Task], :start},
    {[:Task], :start_link},
    {[:Task], :async},
    {[:Task, :Supervisor], :start_child},
    {[:Task, :Supervisor], :async},
    {[:Task, :Supervisor], :async_nolink}
  ]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    task_helpers = Params.get(params, :task_helpers, __MODULE__)
    exact = for {module, fun} <- task_helpers, do: {ModuleRef.segments(module), fun}
    calls = @task_calls ++ exact

    source_file
    |> SourceFile.ast()
    |> ScopedCalls.resolve(calls)
    |> AsyncTestFile.module_bodies()
    |> Enum.filter(&live_module?/1)
    |> Enum.flat_map(&task_call_lines(&1, calls ++ task_helpers))
    |> Enum.sort()
    |> Enum.map(&issue(issue_meta, &1, params[:render_async_helper]))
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
      {{:., _, [{:__aliases__, _, parts}, function]}, meta, _args} = node, acc ->
        if function in task_helpers or {parts, function} in task_helpers do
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
    wait = if render_async_helper, do: " with #{ScopedCalls.helper_name(render_async_helper)}/2", else: ""

    format_issue(
      issue_meta,
      line_no: line_no,
      message:
        "LiveViews and LiveComponents must not start bare tasks. " <>
          "Use start_async/3 or assign_async/3 so tests can await the work#{wait}."
    )
  end
end
