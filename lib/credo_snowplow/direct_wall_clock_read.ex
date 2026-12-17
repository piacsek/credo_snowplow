defmodule CredoSnowplow.DirectWallClockRead do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [clock_module: nil],
    explanations: [
      check: """
      A direct UTC, local or zoned time read bypasses a frozen clock. In production
      code and factories, inject the instant or read through the project's clock.
      This includes Date, DateTime, NaiveDateTime, Calendar.DateTime, System and
      Timex wall-clock calls and captures, plus `:erlang.system_time` and
      `:os.system_time`. Monotonic counters are allowed.

      Inline `~H` expressions are checked automatically. For standalone templates,
      enable CredoSnowplow.Plugin and add a separate glob like `lib/**/*.heex`
      to the top-level `files.included` list.

      Scope the check with `files:` and exclude the real clock implementation.
      Use separate entries with disjoint file scopes for different clocks.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#read-time-through-one-clock-module
      """,
      params: [clock_module: "The clock to recommend for this file scope."]
    ]

  alias CredoSnowplow.Helpers.HEEx
  alias CredoSnowplow.Helpers.WallClock

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    clock = if params[:clock_module], do: inspect(params[:clock_module]), else: "an injectable clock"

    ast =
      if String.ends_with?(source_file.filename, ".heex") do
        HEEx.expressions(SourceFile.source(source_file))
      else
        source_file |> SourceFile.ast() |> HEEx.expand_sigils()
      end

    for {line, trigger} <- WallClock.reads(ast) do
      format_issue(issue_meta,
        message: "#{trigger} reads the wall clock. Read the time through #{clock}.",
        trigger: trigger,
        line_no: line
      )
    end
  end
end
