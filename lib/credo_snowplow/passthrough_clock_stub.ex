defmodule CredoSnowplow.PassthroughClockStub do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [
      clock_mock: MyApp.Clock.Mox,
      clock_real: MyApp.Clock.Real,
      freeze_helper: :freeze_clock!
    ],
    explanations: [
      check: """
      A `stub` or `expect` on the clock mock (by default `MyApp.Clock.Mox`) that returns the
      wall clock (`&DateTime.utc_now/0`, `&Date.utc_today/0`, `&NaiveDateTime.utc_now/0`, or a
      `fn` that only calls one of them) freezes nothing. It reads like a frozen clock, so
      readers and reviewers assume the test is deterministic when it is not.

      When the case templates already call `Mox.stub_with(MyApp.Clock.Mox, MyApp.Clock.Real)`,
      such a stub is redundant: delete it. When it deliberately undoes a module-level freeze,
      write `Mox.stub_with(MyApp.Clock.Mox, MyApp.Clock.Real)` instead, which also resets
      `utc_now/1`. To freeze time, use the freeze helper (by default `freeze_clock!/1`).

      The mock is matched when the written alias is a trailing part of the configured module,
      so `alias MyApp.Clock` followed by `Clock.Mox`, or `alias MyApp.ClockMock` followed by
      `ClockMock`, counts as the mock.
      A mock whose last segment is `Mox` needs at least two segments, so a bare `Mox` is the
      Mox library, not the mock.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#freeze-the-whole-clock-through-one-helper
      """,
      params: [
        clock_mock: "The Mox mock of the clock module.",
        clock_real: "The real implementation `stub_with` resets the mock to.",
        freeze_helper: "The name of the 1-arity function that freezes the clock."
      ]
    ]

  use CredoSnowplow.Helpers.RequiredParams, required: [clock_mock: {:module, Acme.Clock.Mock}]

  alias CredoSnowplow.Helpers.ClockMoxCalls

  @wall_clock [{:DateTime, :utc_now}, {:Date, :utc_today}, {:NaiveDateTime, :utc_now}]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    message = message(params)

    source_file
    |> SourceFile.ast()
    |> ClockMoxCalls.collect(Params.get(params, :clock_mock, __MODULE__))
    |> Enum.filter(&passthrough?/1)
    |> Enum.map(&format_issue(issue_meta, line_no: &1.line, message: message))
  end

  defp passthrough?(%{fun: fun, args: args}) when fun in [:stub, :expect] do
    args
    |> List.last()
    |> wall_clock_fun?()
  end

  defp passthrough?(_call) do
    false
  end

  defp wall_clock_fun?({:&, _, [{:/, _, [call, _arity]}]}) do
    wall_clock_call?(call)
  end

  defp wall_clock_fun?({:fn, _, [{:->, _, [_params, body]}]}) do
    wall_clock_call?(body)
  end

  defp wall_clock_fun?(_node) do
    false
  end

  defp wall_clock_call?({{:., _, [{:__aliases__, _, [module]}, fun]}, _meta, _args}) do
    {module, fun} in @wall_clock
  end

  defp wall_clock_call?(_node) do
    false
  end

  defp message(params) do
    mock = if params[:clock_mock], do: inspect(params[:clock_mock]), else: "clock"

    freeze =
      if params[:freeze_helper] do
        "Use #{params[:freeze_helper]}/1 to freeze time."
      else
        "Freeze all clock functions at the same instant."
      end

    reset =
      if params[:clock_mock] && params[:clock_real] do
        " To reset, use Mox.stub_with(#{mock}, #{inspect(params[:clock_real])})."
      else
        ""
      end

    "This #{mock} stub returns the wall clock and freezes nothing. #{freeze}#{reset}"
  end
end
