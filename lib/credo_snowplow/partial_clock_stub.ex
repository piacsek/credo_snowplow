defmodule CredoSnowplow.PartialClockStub do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [clock_mock: nil, clock_callbacks: []],
    explanations: [
      check: """
      Stubbing only part of a clock can leave another callback returning real time.
      Supply the callbacks and arities of the project's clock. A test, setup block or
      helper that stubs a subset gets one finding listing the missing callbacks.
      This is a local check. It does not combine callbacks across different bodies
      or follow calls to other helpers.

      Whole-module replacements and direct wall-clock pass-throughs are outside
      this check. See `CredoSnowplow.PassthroughClockStub` for the latter.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#freeze-the-whole-clock-through-one-helper
      """,
      params: [
        clock_mock: "The clock mock used with Mox.",
        clock_callbacks: "All time callbacks, for example [utc_now: 0, utc_now: 1, utc_today: 0]."
      ]
    ]

  use CredoSnowplow.Helpers.RequiredParams,
    required: [clock_mock: {:module, Acme.Clock.Mock}, clock_callbacks: {:callbacks, [instant: 0, day: 0]}]

  alias CredoSnowplow.Helpers.ClockMoxCalls

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)

    source_file
    |> SourceFile.ast()
    |> scopes()
    |> Enum.flat_map(&issues(&1, params, issue_meta))
  end

  defp scopes(ast) do
    {outer, bodies} =
      Macro.prewalk(ast, [], fn
        {name, _, args} = body, acc when name in [:test, :setup, :setup_all, :def, :defp] and is_list(args) ->
          {nil, [body | acc]}

        node, acc ->
          {node, acc}
      end)

    [outer | Enum.reverse(bodies)]
  end

  defp issues(body, params, issue_meta) do
    {_rest, calls} = ClockMoxCalls.extract(body, params)
    stubs = Enum.reject(calls, &(&1.kind == :passthrough))
    missing = Enum.uniq(params[:clock_callbacks] || []) -- Enum.map(calls, & &1.callback)

    if stubs != [] and missing != [] do
      names = Enum.map_join(missing, ", ", fn {name, arity} -> "#{name}/#{arity}" end)
      message = "This clock stub leaves #{names} unset. Freeze all clock callbacks at the same instant."
      [format_issue(issue_meta, line_no: hd(stubs).line, message: message)]
    else
      []
    end
  end
end
