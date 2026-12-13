defmodule CredoSnowplow.NoSleepInTests do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    explanations: [
      check: """
      A fixed sleep in a test assumes async work finishes within N milliseconds.
      On a loaded CI runner it sometimes does not, and the test flakes. Wait on
      completion instead:

        * async LiveView loads: `render_async/2`
        * work done by a stub: `assert_receive` a message the stub sends, or a
          `receive` gate the test releases
        * Oban jobs: `perform_job/2` or `drain_jobs/1`
        * row locks: a helper that waits until the blocked writer is waiting on the lock
        * background results: a helper that polls until the result shows up
        * time: explicit timestamps or a stub of the clock mock

      `Process.sleep(:infinity)` is allowed for a stub that must never answer.
      A `receive` with only a non-zero `after` clause is a sleep and is flagged too.
      Helpers in `test/support` are out of scope; moving a sleep there is not a
      way around this check.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#wait-on-the-event-never-sleep
      """
    ]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)

    source_file
    |> SourceFile.ast()
    |> Macro.prewalk([], &collect/2)
    |> elem(1)
    |> Enum.reverse()
    |> Enum.map(fn {line, message} -> format_issue(issue_meta, line_no: line, message: message) end)
  end

  defp collect({{:., meta, [{:__aliases__, _, [:Process]}, :sleep]}, _, [arg]} = node, acc) do
    {node, sleep_issue(arg, meta, "Process.sleep", acc)}
  end

  defp collect({{:., meta, [:timer, :sleep]}, _, [arg]} = node, acc) do
    {node, sleep_issue(arg, meta, ":timer.sleep", acc)}
  end

  defp collect(
         {:&, meta, [{:/, _, [{{:., _, [{:__aliases__, _, [:Process]}, :sleep]}, _, _}, 1]}]} = node,
         acc
       ) do
    {node, [{meta[:line], "Don't pass Process.sleep/1 around in tests; wait on completion instead."} | acc]}
  end

  defp collect({:receive, meta, [[do: {:__block__, _, []}, after: [{:->, _, [[timeout], _]}]]]} = node, acc)
       when is_integer(timeout) and timeout > 0 do
    {node, [{meta[:line], "A receive with only an after clause is a sleep; wait on a message instead."} | acc]}
  end

  defp collect(node, acc) do
    {node, acc}
  end

  defp sleep_issue(:infinity, _meta, _name, acc) do
    acc
  end

  defp sleep_issue(_arg, meta, name, acc) do
    [{meta[:line], "Don't call #{name} in tests; wait on completion instead."} | acc]
  end
end
