defmodule CredoSnowplow.NoWallClockInFactories do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [clock_module: MyApp.Clock],
    explanations: [
      check: """
      Factories read the current time through the clock module (by default `MyApp.Clock`),
      never the wall clock.

      A test that freezes the clock module's Mox mock expects its fixtures to share the frozen
      instant. A factory that calls `DateTime.utc_now/0`, `Date.utc_today/0`,
      `NaiveDateTime.utc_now/0`, `System.system_time/0,1` or `System.os_time/0,1` builds
      rows on the real date, so the test and the code under test disagree near midnight,
      at month ends and on leap days. `DateTime.now!/1` and `Timex` are covered by
      `CredoSnowplow.NoWallClockOutsideClock`.

      To adopt the check gradually, list factories that already read the wall clock in the
      check's `files: %{excluded: [...]}` and shrink the list over time.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#read-time-through-one-clock-module
      """,
      params: [
        clock_module: "The clock module factories read the time through."
      ]
    ]

  @wall_clock [
    {[:DateTime], :utc_now},
    {[:Date], :utc_today},
    {[:NaiveDateTime], :utc_now},
    {[:System], :system_time},
    {[:System], :os_time}
  ]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    clock = if params[:clock_module], do: inspect(params[:clock_module]), else: "an injectable clock"

    source_file
    |> SourceFile.ast()
    |> Macro.prewalk([], &collect/2)
    |> elem(1)
    |> Enum.reverse()
    |> Enum.map(&issue(issue_meta, clock, &1))
  end

  defp collect({{:., _, [{:__aliases__, _, aliases}, function]}, meta, args} = node, acc)
       when is_list(args) do
    if {aliases, function} in @wall_clock do
      {node, [{Enum.join(aliases, ".") <> "." <> Atom.to_string(function), meta[:line]} | acc]}
    else
      {node, acc}
    end
  end

  defp collect(node, acc) do
    {node, acc}
  end

  defp issue(issue_meta, clock, {trigger, line_no}) do
    format_issue(
      issue_meta,
      message: "#{trigger} in a factory. Read the time through #{clock}.",
      trigger: trigger,
      line_no: line_no
    )
  end
end
