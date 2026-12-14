defmodule CredoSnowplow.StructTermSort do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [date_field_pattern: ~r/(^date$|^date_|_at$|_on$|_date$|_time$)/],
    explanations: [
      check: """
      `Enum.sort_by/2`, `Enum.min_by/2` and `Enum.max_by/2` compare keys by Erlang term
      order. A `Date`, `DateTime`, `NaiveDateTime` or `Time` is a map, and maps compare key by
      key in alphabetical order: `day` before `month` before `year`, and `microsecond`
      before `minute`. So January 31 sorts after February 1, and the result changes with
      the calendar and with microsecond jitter in timestamps. A bare `:asc` or `:desc`
      has the same problem, and so does `Enum.sort/2` with `<`, `>`, `<=` or `>=`.

      Pass the module so Elixir calls its `compare/2`:

          Enum.sort_by(posts, & &1.inserted_at, DateTime)
          Enum.sort_by(orders, & &1.paid_at, {:desc, DateTime})
          Enum.max_by(rows, & &1.starts_on, Date, fn -> nil end)

      For a composite key, sort twice (Elixir sorts are stable), secondary key first:

          rows |> Enum.sort_by(& &1.job_id) |> Enum.sort_by(& &1.job_date, Date)

      By default, the check flags calls whose key is a field named like a date (`*_at`, `*_on`,
      `*_date`, `*_time`, exactly `date`, or `date_*`), written as `& &1.field`, `fn x -> x.field end`, or
      a tuple that holds one, or bound in the fn head as `fn %{inserted_at: at} -> at end`,
      and that pass no sorter, `:asc`, `:desc`, an operator capture, only an empty
      fallback, or a `fn` or `&(...)` sorter whose body does not call `compare`,
      `before?`, `after?` or `diff` on `Date`, `DateTime`, `NaiveDateTime` or `Time`.

      Set `date_field_pattern` to replace the field name heuristic. A mapper such as
      `&DateTime.to_date/1` still returns a date regardless of the field name.
      When a matching field holds an integer or string, disable the check on that line with `# credo:disable-for-next-line CredoSnowplow.StructTermSort`.

      It also flags `Enum.sort`, `Enum.min` and `Enum.max` with no module when their
      input is a pipeline that maps such a field, for example
      `rows |> Enum.map(& &1.begins_at) |> Enum.sort()`. Write
      `Enum.sort(DateTime)` or `Enum.max(Date, fn -> nil end)` instead.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#sort-dates-with-their-module
      """,
      params: [
        date_field_pattern: "Regular expression replacing the default date field name pattern."
      ]
    ]

  use CredoSnowplow.Helpers.RequiredParams, optional: [date_field_pattern: {:regex, ~r/(_at|deadline)$/}]

  @sort_by_family [:sort_by, :min_by, :max_by]
  @value_sort_family [:sort, :min, :max]
  @order_preserving_stages [:filter, :reject, :uniq, :dedup, :reverse, :take, :drop, :concat]
  @date_modules [:Date, :DateTime, :NaiveDateTime, :Time]
  @date_returning_functions [
    :add,
    :beginning_of_day,
    :convert!,
    :end_of_day,
    :from_naive!,
    :shift,
    :shift_zone,
    :shift_zone!,
    :to_date,
    :to_naive,
    :truncate
  ]
  @comparison_operators [:<, :>, :<=, :>=]
  @date_compare_functions [:compare, :before?, :after?, :diff]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    pattern = Params.get(params, :date_field_pattern, __MODULE__)

    source_file
    |> SourceFile.ast()
    |> offending_lines(pattern)
    |> Enum.map(&issue(issue_meta, &1))
  end

  defp offending_lines(ast, pattern) do
    {_ast, lines} = Macro.prewalk(ast, [], &collect(&1, &2, pattern))
    lines |> Enum.reverse() |> Enum.uniq()
  end

  defp collect({:|>, meta, [lhs, {{:., _, [{:__aliases__, _, [:Enum]}, fun]}, call_meta, args}]}, acc, pattern)
       when is_list(args) do
    acc =
      if offending?(fun, args, pattern) or sorts_dates?(fun, args, lhs, pattern),
        do: [call_meta[:line] | acc],
        else: acc

    {{:|>, meta, [lhs, {:__piped_enum__, call_meta, args}]}, acc}
  end

  defp collect({{:., _, [{:__aliases__, _, [:Enum]}, fun]}, meta, [enumerable | args]} = node, acc, pattern) do
    acc =
      if offending?(fun, args, pattern) or sorts_dates?(fun, args, enumerable, pattern),
        do: [meta[:line] | acc],
        else: acc

    {node, acc}
  end

  defp collect(node, acc, _pattern) do
    {node, acc}
  end

  defp offending?(fun, [mapper | sorter], pattern) when fun in @sort_by_family do
    date_key?(mapper, pattern) and not safe_sorter?(sorter)
  end

  defp offending?(:sort, [comparator], pattern) do
    date_comparator?(comparator, pattern)
  end

  defp offending?(_fun, _args, _pattern) do
    false
  end

  defp sorts_dates?(fun, args, enumerable, pattern) when fun in @value_sort_family do
    not safe_sorter?(args) and date_list?(enumerable, pattern)
  end

  defp sorts_dates?(_fun, _args, _enumerable, _pattern) do
    false
  end

  defp date_list?({:|>, _, [_inner, {{:., _, [{:__aliases__, _, [:Enum]}, :map]}, _, [mapper]}]}, pattern) do
    date_key?(mapper, pattern)
  end

  defp date_list?({:|>, _, [inner, {{:., _, [{:__aliases__, _, [:Enum]}, fun]}, _, _args}]}, pattern)
       when fun in @order_preserving_stages do
    date_list?(inner, pattern)
  end

  defp date_list?({{:., _, [{:__aliases__, _, [:Enum]}, :map]}, _, [_inner, mapper]}, pattern) do
    date_key?(mapper, pattern)
  end

  defp date_list?({{:., _, [{:__aliases__, _, [:Enum]}, fun]}, _, [inner | _args]}, pattern)
       when fun in @order_preserving_stages do
    date_list?(inner, pattern)
  end

  defp date_list?(_enumerable, _pattern) do
    false
  end

  defp date_module_call?({{:., _, [{:__aliases__, _, [module]}, name]}, _, _args}) do
    module in @date_modules and name in @date_returning_functions
  end

  defp date_module_call?(_call) do
    false
  end

  defp date_key?({:&, _, [{:/, _, [call, _arity]}]}, _pattern) do
    date_module_call?(call)
  end

  defp date_key?({:&, _, [body]}, pattern) do
    date_term?(body, pattern)
  end

  defp date_key?({:fn, _, [{:->, _, [[arg], body]}]}, pattern) do
    date_term?(body, pattern) or Enum.any?(date_bound_vars(arg, pattern), &uses_var?(body, &1))
  end

  defp date_key?(_mapper, _pattern) do
    false
  end

  defp date_bound_vars({:=, _, patterns}, pattern) do
    Enum.flat_map(patterns, &date_bound_vars(&1, pattern))
  end

  defp date_bound_vars({:%, _, [_struct, map]}, pattern) do
    date_bound_vars(map, pattern)
  end

  defp date_bound_vars({:%{}, _, pairs}, pattern) do
    Enum.flat_map(pairs, &date_pair_vars(&1, pattern))
  end

  defp date_bound_vars(_binding, _pattern) do
    []
  end

  defp date_pair_vars({key, {name, _, context}}, pattern) when is_atom(key) and is_atom(name) and is_atom(context) do
    if Regex.match?(pattern, Atom.to_string(key)), do: [name], else: []
  end

  defp date_pair_vars({_key, value}, pattern) do
    date_bound_vars(value, pattern)
  end

  defp uses_var?({name, _, context}, name) when is_atom(context) do
    true
  end

  defp uses_var?({:{}, _, elements}, name) do
    Enum.any?(elements, &uses_var?(&1, name))
  end

  defp uses_var?({left, right}, name) do
    uses_var?(left, name) or uses_var?(right, name)
  end

  defp uses_var?(_term, _name) do
    false
  end

  defp date_term?({:{}, _, elements}, pattern) do
    Enum.any?(elements, &date_field?(&1, pattern))
  end

  defp date_term?({left, right}, pattern) do
    date_field?(left, pattern) or date_field?(right, pattern)
  end

  defp date_term?(term, pattern) do
    date_field?(term, pattern) or date_module_call?(term)
  end

  defp date_field?({{:., _, [{:__aliases__, _, _}, _name]}, _meta, []}, _pattern) do
    false
  end

  defp date_field?({{:., _, [_receiver, name]}, meta, []}, pattern) when is_atom(name) do
    Keyword.get(meta, :no_parens, false) and Regex.match?(pattern, Atom.to_string(name))
  end

  defp date_field?(_term, _pattern) do
    false
  end

  defp safe_sorter?([]) do
    false
  end

  defp safe_sorter?([direction | _rest]) when direction in [:asc, :desc] do
    false
  end

  defp safe_sorter?([{:&, _, [{:/, _, [{operator, _, _}, 2]}]} | _rest])
       when operator in @comparison_operators do
    false
  end

  defp safe_sorter?([{:fn, _, _clauses} = sorter | _rest]) do
    calls_date_compare?(sorter)
  end

  defp safe_sorter?([{:&, _, [{:/, _, [_function, 2]}]} | _rest]) do
    true
  end

  defp safe_sorter?([{:&, _, [body]} | _rest]) do
    calls_date_compare?(body)
  end

  defp safe_sorter?([_sorter | _rest]) do
    true
  end

  defp calls_date_compare?(ast) do
    {_ast, found?} =
      Macro.prewalk(ast, false, fn
        {{:., _, [{:__aliases__, _, [module]}, name]}, _, _args} = node, _found?
        when module in @date_modules and name in @date_compare_functions ->
          {node, true}

        node, found? ->
          {node, found?}
      end)

    found?
  end

  defp date_comparator?({:&, _, [{operator, _, [left, right]}]}, pattern) when operator in @comparison_operators do
    date_field?(left, pattern) or date_field?(right, pattern)
  end

  defp date_comparator?({:fn, _, [{:->, _, [[_a, _b], {operator, _, [left, right]}]}]}, pattern)
       when operator in @comparison_operators do
    date_field?(left, pattern) or date_field?(right, pattern)
  end

  defp date_comparator?(_comparator, _pattern) do
    false
  end

  defp issue(issue_meta, line_no) do
    format_issue(
      issue_meta,
      line_no: line_no,
      message:
        "Sorting a date-like field by term order misorders Date, DateTime, NaiveDateTime and Time structs. " <>
          "Pass the module (Date, DateTime, NaiveDateTime, Time) as the sorter."
    )
  end
end
