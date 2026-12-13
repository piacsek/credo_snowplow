defmodule CredoSnowplow.MixedFrozenClock do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [clock_module: MyApp.Clock, clock_mock: MyApp.Clock.Mox],
    explanations: [
      check: """
      A test file that freezes the clock mock (by default `MyApp.Clock.Mox`, with `stub` or
      `expect` of `:utc_now` or `:utc_today` and a fixed value) must not also read the wall
      clock with `DateTime.utc_now`, `Date.utc_today`, `DateTime.now`, `NaiveDateTime.utc_now`
      or `NaiveDateTime.local_now`.

      The app reads the frozen instant and the test reads the real one. Once the real time
      passes the frozen instant, or crosses a day or month boundary the frozen instant does
      not, the two disagree: a record stamped with the wall clock lands in the future, or
      outside the month the app shows. Build every timestamp and expected date from
      `MyApp.Clock.utc_now/0` or from the frozen value itself.

      The mock is matched when the written alias is a trailing part of the configured module,
      so `alias MyApp.Clock` followed by `Clock.Mox`, or `alias MyApp.ClockMock` followed by
      `ClockMock`, counts as the mock.
      A mock whose last segment is `Mox` needs at least two segments, so a bare `Mox` is the
      Mox library, not the mock.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#never-mix-a-frozen-clock-with-the-wall-clock
      """,
      params: [
        clock_module: "The clock module tests should read instead of the wall clock.",
        clock_mock: "The Mox mock of the clock module."
      ]
    ]

  use CredoSnowplow.Helpers.RequiredParams, required: [clock_mock: {:module, Acme.Clock.Mock}]

  alias CredoSnowplow.Helpers.ClockMoxCalls

  @clock_functions [:utc_now, :utc_today]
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
    clock_mock = Params.get(params, :clock_mock, __MODULE__)
    message = message(params)

    {_ast, %{frozen?: frozen?, lines: lines}} =
      source_file
      |> SourceFile.ast()
      |> Macro.prewalk(%{frozen?: false, lines: []}, &walk(&1, &2, clock_mock))

    if frozen? do
      lines
      |> Enum.reverse()
      |> Enum.map(&format_issue(issue_meta, line_no: &1, message: message))
    else
      []
    end
  end

  defp walk({:|>, _meta, _args} = node, acc, clock_mock) do
    [head | stages] = pipe_stages(node)

    if ClockMoxCalls.alias_of?(head, clock_mock) do
      {stubs, rest} = Enum.split_with(stages, &piped_clock_stub?/1)
      frozen? = Enum.any?(stubs, &frozen_stub?/1)
      {{:__block__, [], rest}, %{acc | frozen?: acc.frozen? or frozen?}}
    else
      {node, acc}
    end
  end

  defp walk(node, acc, clock_mock) do
    cond do
      clock_stub?(node, clock_mock) ->
        {:skipped_clock_stub, %{acc | frozen?: acc.frozen? or frozen_stub?(node)}}

      line = wall_clock_line(node) ->
        {node, %{acc | lines: [line | acc.lines]}}

      true ->
        {node, acc}
    end
  end

  defp pipe_stages({:|>, _meta, [left, right]}) do
    pipe_stages(left) ++ [right]
  end

  defp pipe_stages(node) do
    [node]
  end

  defp piped_clock_stub?({{:., _, [{:__aliases__, _, [:Mox]}, fun]}, _meta, [clock_fun | _rest]})
       when fun in [:stub, :expect] do
    clock_fun in @clock_functions
  end

  defp piped_clock_stub?({fun, _meta, [clock_fun | _rest]}) when fun in [:stub, :expect] do
    clock_fun in @clock_functions
  end

  defp piped_clock_stub?(_node) do
    false
  end

  defp clock_stub?({{:., _, [{:__aliases__, _, [:Mox]}, fun]}, _meta, args}, clock_mock)
       when fun in [:stub, :expect] do
    clock_mock_args?(args, clock_mock)
  end

  defp clock_stub?({fun, _meta, args}, clock_mock) when fun in [:stub, :expect] and is_list(args) do
    clock_mock_args?(args, clock_mock)
  end

  defp clock_stub?(_node, _clock_mock) do
    false
  end

  defp clock_mock_args?([mock, fun | _rest], clock_mock) when fun in @clock_functions do
    ClockMoxCalls.alias_of?(mock, clock_mock)
  end

  defp clock_mock_args?(_args, _clock_mock) do
    false
  end

  defp frozen_stub?({_call, _meta, args}) do
    case List.last(args) do
      {:fn, _, _clauses} = stub_fn -> not reads_wall_clock?(stub_fn)
      _other -> false
    end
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
    clock = if params[:clock_module], do: inspect(params[:clock_module]), else: "the frozen clock"
    mock = if params[:clock_mock], do: inspect(params[:clock_mock]), else: "the clock"

    "This file freezes #{mock} but reads the wall clock here. Read #{clock} instead."
  end
end
