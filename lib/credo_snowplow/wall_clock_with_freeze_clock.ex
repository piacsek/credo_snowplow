defmodule CredoSnowplow.WallClockWithFreezeClock do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [
      clock_module: MyApp.Clock,
      freeze_helper: :freeze_clock!,
      freeze_helper_module: MyApp.ClockHelpers
    ],
    explanations: [
      check: """
      A file that freezes the clock module with the freeze helper (by default
      `MyApp.ClockHelpers.freeze_clock!/1`) must not also read the wall clock with
      `DateTime.utc_now`, `Date.utc_today`, `DateTime.now`, `NaiveDateTime.utc_now` or
      `NaiveDateTime.local_now`.

      The app reads the frozen instant and the test reads the real one. Once the real date
      crosses a day or month boundary the frozen one does not, a fixture built from the wall
      clock lands outside the window the app shows. Build every timestamp and expected date from
      the clock module or from the value the freeze helper returns.

      A freeze helper call given a function that reads the wall clock follows real time, so it
      does not count as a freeze. The wall-clock read inside the freeze helper call itself is
      allowed.

      A remote call counts as the freeze helper when the last segment of its module alias matches
      the last segment of the helper module, so `alias MyApp.ClockHelpers` followed by
      `ClockHelpers.freeze_clock!/1` counts.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#never-mix-a-frozen-clock-with-the-wall-clock
      """,
      params: [
        clock_module: "The clock module tests should read instead of the wall clock.",
        freeze_helper: "The name of the 1-arity function that freezes the clock.",
        freeze_helper_module: "The module that defines the freeze helper."
      ]
    ]

  use CredoSnowplow.Helpers.RequiredParams, required: [freeze_helper: {:function, :freeze_clock!}]

  @wall_clock [
    {:DateTime, :utc_now},
    {:Date, :utc_today},
    {:DateTime, :now},
    {:DateTime, :now!},
    {:NaiveDateTime, :utc_now},
    {:NaiveDateTime, :local_now}
  ]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    freeze_helper = Params.get(params, :freeze_helper, __MODULE__)

    helper_module =
      params
      |> Params.get(:freeze_helper_module, __MODULE__)
      |> Module.split()
      |> List.last()
      |> String.to_atom()

    message = message(params)

    {_ast, %{frozen?: frozen?, lines: lines}} =
      source_file
      |> SourceFile.ast()
      |> Macro.prewalk(%{frozen?: false, lines: []}, &walk(&1, &2, {freeze_helper, helper_module}))

    if frozen? do
      lines
      |> Enum.reverse()
      |> Enum.map(&format_issue(issue_meta, line_no: &1, message: message))
    else
      []
    end
  end

  defp walk(node, acc, helper) do
    cond do
      freeze_call?(node, helper) ->
        {:skipped_freeze_clock, %{acc | frozen?: acc.frozen? or frozen?(node)}}

      line = wall_clock_line(node) ->
        {node, %{acc | lines: [line | acc.lines]}}

      true ->
        {node, acc}
    end
  end

  defp freeze_call?({freeze_helper, _meta, [_arg]}, {freeze_helper, _helper_module}) do
    true
  end

  defp freeze_call?({{:., _, [{:__aliases__, _, parts}, freeze_helper]}, _meta, [_arg]}, {freeze_helper, helper_module}) do
    List.last(parts) == helper_module
  end

  defp freeze_call?(_node, _helper) do
    false
  end

  defp frozen?({_call, _meta, [{:fn, _, _clauses} = now_fun]}) do
    not reads_wall_clock?(now_fun)
  end

  defp frozen?(_node) do
    true
  end

  defp reads_wall_clock?(ast) do
    ast
    |> Macro.prewalk(false, fn node, found -> {node, found or wall_clock_line(node) != nil} end)
    |> elem(1)
  end

  defp wall_clock_line({{:., _, [{:__aliases__, _, [module]}, fun]}, meta, _args}) do
    if {module, fun} in @wall_clock do
      meta[:line]
    end
  end

  defp wall_clock_line(_node) do
    nil
  end

  defp message(params) do
    clock = if params[:clock_module], do: inspect(params[:clock_module]), else: "the clock"
    helper = if params[:freeze_helper], do: " with #{params[:freeze_helper]}/1", else: ""

    "This file freezes #{clock}#{helper} but reads the wall clock here. " <>
      "Read #{clock} or the frozen value instead."
  end
end
