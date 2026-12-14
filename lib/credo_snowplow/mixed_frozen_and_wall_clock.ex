defmodule CredoSnowplow.MixedFrozenAndWallClock do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [
      clock_module: nil,
      clock_mock: nil,
      clock_callbacks: [],
      freeze_helper: nil,
      freeze_helper_module: nil
    ],
    explanations: [
      check: """
      A file that freezes time should build timestamps from the same instant.
      Configure a Mox clock, a freeze helper or both. A fixed anonymous stub or
      a call to the helper makes the whole file subject to this check. A callback
      that reads real time does not freeze the clock.

      Wall-clock reads inside stubs and the helper argument itself are excluded.
      The same external read produces one issue even if both signals are present.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#never-mix-a-frozen-clock-with-the-wall-clock
      """,
      params: [
        clock_module: "The clock to recommend in the message.",
        clock_mock: "The clock mock used with Mox.",
        clock_callbacks: "Optional callback names and arities to check.",
        freeze_helper: "The name of the 1-arity function that freezes time.",
        freeze_helper_module: "The module to recognize in qualified freeze helper calls."
      ]
    ]

  use CredoSnowplow.Helpers.RequiredParams,
    one_of: [clock_mock: {:module, Acme.Clock.Mock}, freeze_helper: {:function, :freeze_clock!}],
    optional: [clock_callbacks: {:callbacks, [instant: 0]}, freeze_helper_module: {:module, Acme.ClockHelpers}]

  alias CredoSnowplow.Helpers.ClockMoxCalls
  alias CredoSnowplow.Helpers.WallClock

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    {rest, stubs} = ClockMoxCalls.extract(SourceFile.ast(source_file), params)
    {rest, helper?} = Macro.prewalk(rest, false, &freeze(&1, &2, params))

    if helper? or Enum.any?(stubs, &(&1.kind == :frozen)) do
      message = message(params, helper?)
      for {line, _} <- WallClock.reads(rest), do: format_issue(issue_meta, line_no: line, message: message)
    else
      []
    end
  end

  defp freeze({call, _, [arg]} = node, frozen?, params) do
    if params[:freeze_helper] && helper?(call, params) do
      {nil, frozen? or fixed?(arg)}
    else
      {node, frozen?}
    end
  end

  defp freeze(node, frozen?, _params), do: {node, frozen?}

  defp helper?({:., _, [module, name]}, params) do
    name == params[:freeze_helper] and ClockMoxCalls.alias_of?(module, params[:freeze_helper_module])
  end

  defp helper?(name, params), do: name == params[:freeze_helper]

  defp fixed?({kind, _, _} = fun) when kind in [:fn, :&], do: WallClock.reads(fun) == []
  defp fixed?(_), do: true

  defp message(params, true) do
    clock = if params[:clock_module], do: inspect(params[:clock_module]), else: "the clock"

    "This file freezes #{clock} with #{params[:freeze_helper]}/1 but reads the wall clock here. " <>
      "Read #{clock} or the frozen value instead."
  end

  defp message(params, false) do
    clock = if params[:clock_module], do: inspect(params[:clock_module]), else: "the frozen clock"
    "This file freezes #{inspect(params[:clock_mock])} but reads the wall clock here. Read #{clock} instead."
  end
end
