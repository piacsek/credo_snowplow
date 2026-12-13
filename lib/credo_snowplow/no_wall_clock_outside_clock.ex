defmodule CredoSnowplow.NoWallClockOutsideClock do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [clock_module: MyApp.Clock],
    explanations: [
      check: """
      Production code reads "now" and "today" in a time zone through the project's clock module:

          MyApp.Clock.now!(time_zone)
          MyApp.Clock.today(time_zone)

      `DateTime.now/1,2`, `DateTime.now!/1,2`, `Calendar.DateTime.now!/1`, `Timex.now/0,1`
      and `Timex.today/0,1` read the wall clock directly. Tests cannot freeze them, so a
      test that passes a literal date as "today or later" keeps passing until the calendar
      reaches that date, and then fails for everyone. The clock module builds on
      `utc_now/0`, which tests freeze through its Mox mock.

      Exclude the clock module's own file from this check with `files: %{excluded: [...]}`.
      `DateTime.utc_now/0` and `Date.utc_today/0` are not flagged.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#read-time-through-one-clock-module
      """,
      params: [
        clock_module: "The module production code reads the zoned wall clock through."
      ]
    ]

  @wall_clock_calls [
    {[:DateTime], :now},
    {[:DateTime], :now!},
    {[:Calendar, :DateTime], :now!},
    {[:Timex], :now},
    {[:Timex], :today}
  ]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    clock_module = Params.get(params, :clock_module, __MODULE__)

    source_file
    |> SourceFile.ast()
    |> Macro.prewalk([], &collect/2)
    |> elem(1)
    |> Enum.reverse()
    |> Enum.map(&issue(issue_meta, clock_module, &1))
  end

  defp collect({{:., _, [{:__aliases__, _, aliases}, fun]}, meta, _args} = node, acc) do
    if {aliases, fun} in @wall_clock_calls do
      {node, [{Enum.join(aliases, ".") <> "." <> Atom.to_string(fun), meta[:line]} | acc]}
    else
      {node, acc}
    end
  end

  defp collect(node, acc) do
    {node, acc}
  end

  defp issue(issue_meta, clock_module, {trigger, line_no}) do
    clock = inspect(clock_module)

    format_issue(
      issue_meta,
      message: "Read the zoned wall clock with #{clock}.now!/1 or #{clock}.today/1, not #{trigger}.",
      trigger: trigger,
      line_no: line_no
    )
  end
end
