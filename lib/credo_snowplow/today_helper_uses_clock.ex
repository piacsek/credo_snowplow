defmodule CredoSnowplow.TodayHelperUsesClock do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [clock_module: MyApp.Clock],
    explanations: [
      check: """
      A function whose name contains `today` (other than a `?` predicate), or a function
      named `local_date`, decides what "today" is for a user or an account in its time zone.
      It must read the time through the clock module (by default `MyApp.Clock.utc_now/0` or
      `MyApp.Clock.utc_today/0`), never through `DateTime.utc_now`, `Date.utc_today` or
      `DateTime.now`, in its body or in a default argument.

      Tests freeze the clock module's Mox mock at an instant that is mid-day in every time
      zone the app serves. A helper that reads the wall clock ignores the frozen instant, so
      the test and the app disagree on the date between 00:00Z and local midnight, and on the
      1st of a month.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#make-every-today-helper-read-the-clock
      """,
      params: [
        clock_module: "The clock module today helpers read the time through."
      ]
    ]

  @wall_clock [{:DateTime, :utc_now}, {:Date, :utc_today}, {:DateTime, :now}, {:DateTime, :now!}]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    clock = if params[:clock_module], do: inspect(params[:clock_module]), else: "an injectable clock"

    source_file
    |> SourceFile.ast()
    |> Macro.prewalk([], &collect_helper/2)
    |> elem(1)
    |> Enum.reverse()
    |> Enum.map(fn {name, arity, line} -> issue(issue_meta, clock, name, arity, line) end)
  end

  defp collect_helper({kind, _meta, [head | _rest] = parts} = node, acc)
       when kind in [:def, :defp] and length(parts) <= 2 do
    case helper_name(head) do
      {name, arity} ->
        if today_helper?(name) do
          {node, wall_clock_calls(parts, name, arity) ++ acc}
        else
          {node, acc}
        end

      nil ->
        {node, acc}
    end
  end

  defp collect_helper(node, acc) do
    {node, acc}
  end

  defp today_helper?(:local_date) do
    true
  end

  defp today_helper?(name) do
    name = Atom.to_string(name)
    String.contains?(name, "today") and not String.ends_with?(name, "?")
  end

  defp helper_name({:when, _meta, [head | _guards]}) do
    helper_name(head)
  end

  defp helper_name({name, _meta, args}) when is_atom(name) and is_list(args) do
    {name, length(args)}
  end

  defp helper_name({name, _meta, context}) when is_atom(name) and is_atom(context) do
    {name, 0}
  end

  defp helper_name(_head) do
    nil
  end

  defp wall_clock_calls(body, name, arity) do
    body
    |> Macro.prewalk([], fn
      {{:., _, [{:__aliases__, _, [module]}, fun]}, meta, _args} = node, acc ->
        if {module, fun} in @wall_clock do
          {node, [{name, arity, meta[:line]} | acc]}
        else
          {node, acc}
        end

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  defp issue(issue_meta, clock, name, arity, line) do
    format_issue(
      issue_meta,
      line_no: line,
      message: "The today helper #{name}/#{arity} reads the wall clock. Read #{clock} instead."
    )
  end
end
