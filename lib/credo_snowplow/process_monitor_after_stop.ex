defmodule CredoSnowplow.ProcessMonitorAfterStop do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [stop_messages: []],
    explanations: [
      check: """
      Set `stop_messages` to detect a late monitor followed by a specific exit reason assertion.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#monitor-the-worker-before-requesting-shutdown
      """,
      params: [stop_messages: "Literal atom messages sent with send/2 to request worker termination."]
    ]

  use CredoSnowplow.Helpers.RequiredParams, required: [stop_messages: {:stop_messages, [:stop]}]

  alias CredoSnowplow.Helpers.StatementBlocks

  def run(%SourceFile{} = file, params \\ []) do
    stops = Params.get(params, :stop_messages, __MODULE__)
    meta = IssueMeta.for(file, params)

    lines =
      StatementBlocks.flat_map(SourceFile.ast(file), [{[:Process], :monitor}], fn statements ->
        for [request, monitor, assertion] <- Enum.chunk_every(statements, 3, 1, :discard),
            line = late_monitor(request, monitor, assertion, stops),
            do: line
      end)

    for line <- lines,
        do:
          format_issue(meta,
            line_no: line,
            message:
              "Process.monitor can see :noproc if the worker already stopped. Install the monitor before sending the stop request."
          )
  end

  defp late_monitor(request, monitor, assertion, stops) do
    with {:send, _, [{pid, _, nil}, message]} <- StatementBlocks.value(request),
         true <- message in stops,
         {:=, _, [{ref, _, nil}, call]} <- monitor,
         {{:., _, [{:__aliases__, _, [:Process]}, :monitor]}, meta, [{^pid, _, nil}]} <- call,
         true <- pid != ref,
         {:assert_receive, _, [{:{}, _, [:DOWN, pinned_ref, :process, pinned_pid, reason]} | _]} <- assertion,
         {:^, _, [{^ref, _, nil}]} <- pinned_ref,
         {:^, _, [{^pid, _, nil}]} <- pinned_pid,
         true <- reason != :noproc and Macro.quoted_literal?(reason) do
      meta[:line]
    else
      _ -> nil
    end
  end
end
