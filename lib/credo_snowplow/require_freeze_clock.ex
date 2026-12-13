defmodule CredoSnowplow.RequireFreezeClock do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [
      clock_module: nil,
      clock_mock: nil,
      clock_real: nil,
      freeze_helper: nil,
      freeze_helper_module: nil
    ],
    explanations: [
      check: """
      Tests freeze the clock module only through the freeze helper (for example
      `MyApp.ClockHelpers.freeze_clock!/1`).

      Mox stubs are per function and arity. A test that stubs `utc_now/0` alone still gets the
      real clock from `utc_now/1` and `utc_today/0`, and a test that stubs `utc_today` and
      `utc_now` with different literals sees two different days. The freeze helper stubs all
      three from one instant (or from one function, for a clock the test moves).

      Set `clock_real` to allow resets with `Mox.stub_with/2`. For example, when
      `clock_real` is `MyApp.Clock.Real`, `Mox.stub_with(MyApp.Clock.Mox, MyApp.Clock.Real)`
      resets the configured mock to real time.

      Mocks and real clocks are matched when the written alias is a trailing part of the
      configured module, so `alias MyApp.Clock` followed by `Clock.Mox`, or
      `alias MyApp.ClockMock` followed by `ClockMock`, counts as the mock.
      A mock whose last segment is `Mox` needs at least two segments, so a bare `Mox` is the
      Mox library, not the mock.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#freeze-the-whole-clock-through-one-helper
      """,
      params: [
        clock_module: "The clock module that tests freeze.",
        clock_mock: "The Mox mock of the clock module.",
        clock_real: "The real implementation `stub_with` may reset the mock to.",
        freeze_helper: "The name of the 1-arity function that freezes the clock.",
        freeze_helper_module: "The module that defines the freeze helper."
      ]
    ]

  use CredoSnowplow.Helpers.RequiredParams, required: [clock_mock: {:module, Acme.Clock.Mock}]

  alias CredoSnowplow.Helpers.ClockMoxCalls

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    clock_real = Params.get(params, :clock_real, __MODULE__)
    message = message(params)

    source_file
    |> SourceFile.ast()
    |> ClockMoxCalls.collect(Params.get(params, :clock_mock, __MODULE__))
    |> Enum.reject(&reset_to_real?(&1, clock_real))
    |> Enum.map(&format_issue(issue_meta, line_no: &1.line, message: message))
  end

  defp reset_to_real?(%{fun: :stub_with, args: [_mock, real]}, clock_real) do
    ClockMoxCalls.alias_of?(real, clock_real)
  end

  defp reset_to_real?(_call, _clock_real) do
    false
  end

  defp message(params) do
    clock = if params[:clock_module], do: inspect(params[:clock_module]), else: "the clock"

    helper =
      case {params[:freeze_helper_module], params[:freeze_helper]} do
        {_, nil} -> "one helper"
        {nil, function} -> "#{function}/1"
        {module, function} -> "#{inspect(module)}.#{function}/1"
      end

    "Freeze #{clock} with #{helper} so all clock functions read the same instant."
  end
end
