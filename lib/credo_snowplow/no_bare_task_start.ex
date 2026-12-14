defmodule CredoSnowplow.NoBareTaskStart do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [
      task_helper_module: nil,
      task_helper: nil
    ],
    explanations: [
      check: """
      `Task.start/1,3` and `spawn/1,3` start a process that nothing supervises or waits for.
      In tests it outlives the request and the SQL sandbox owner, so it can touch the database
      after the test ends and fail a later test with `DBConnection.OwnershipError`.

      Start background work through the project's task helper (for example
      `MyApp.TaskSupervisor.start_child/2`, which case templates drain in `on_exit`) or another
      `Task.Supervisor`. `Task.start_link` is allowed: it is how supervised child specs start.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#run-background-work-under-a-supervisor
      """,
      params: [
        task_helper_module: "The module whose helper starts supervised background work.",
        task_helper: "The name of the 2-arity function that starts supervised background work."
      ]
    ]

  alias CredoSnowplow.Helpers.ScopedCalls

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)

    helper =
      if params[:task_helper_module] && params[:task_helper] do
        "#{inspect(params[:task_helper_module])}.#{params[:task_helper]}/2"
      else
        "Task.Supervisor"
      end

    source_file
    |> SourceFile.ast()
    |> ScopedCalls.resolve([{[:Task], :start}])
    |> Macro.prewalk([], fn
      {{:., _, [{:__aliases__, _, [:Task]}, :start]}, meta, args} = node, acc when is_list(args) ->
        {node, [{Keyword.get(meta, :line, 1), "Task.start"} | acc]}

      {{:., _, [{:__aliases__, _, [:Kernel]}, :spawn]}, meta, args} = node, acc when is_list(args) ->
        {node, [{Keyword.get(meta, :line, 1), "spawn"} | acc]}

      {:spawn, meta, args} = node, acc when is_list(args) and length(args) in [1, 3] ->
        {node, [{Keyword.get(meta, :line, 1), "spawn"} | acc]}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
    |> Enum.reverse()
    |> Enum.map(fn {line_no, call} -> issue(issue_meta, line_no, call, helper) end)
  end

  defp issue(issue_meta, line_no, call, helper) do
    format_issue(
      issue_meta,
      line_no: line_no,
      message: "#{call} starts an unsupervised process that can outlive the caller. Use #{helper}."
    )
  end
end
