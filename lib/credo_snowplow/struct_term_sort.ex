defmodule CredoSnowplow.StructTermSort do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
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

      The check flags calls whose key is a field named like a date (`*_at`, `*_on`,
      `*_date`, `*_time`, exactly `date`, or `date_*`), written as `& &1.field`, `fn x -> x.field end`, or
      a tuple that holds one, or bound in the fn head as `fn %{inserted_at: at} -> at end`,
      and that pass no sorter, `:asc`, `:desc`, an operator capture, only an empty
      fallback, or a `fn` or `&(...)` sorter whose body does not call `compare`,
      `before?`, `after?` or `diff` on `Date`, `DateTime`, `NaiveDateTime` or `Time`.

      When a field named like a date holds an integer or a string, disable the check on
      that line with `# credo:disable-for-next-line CredoSnowplow.StructTermSort`.

      It also flags `Enum.sort`, `Enum.min` and `Enum.max` with no module when their
      input is a pipeline that maps such a field, for example
      `rows |> Enum.map(& &1.begins_at) |> Enum.sort()`. Write
      `Enum.sort(DateTime)` or `Enum.max(Date, fn -> nil end)` instead.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#sort-dates-with-their-module
      """
    ]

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
  @date_field ~r/(^date$|^date_|_at$|_on$|_date$|_time$)/

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)

    source_file
    |> SourceFile.ast()
    |> offending_lines()
    |> Enum.map(&issue(issue_meta, &1))
  end

  defp offending_lines(ast) do
    {_ast, lines} = Macro.prewalk(ast, [], &collect/2)
    lines |> Enum.reverse() |> Enum.uniq()
  end

  defp collect({:|>, meta, [lhs, {{:., _, [{:__aliases__, _, [:Enum]}, fun]}, call_meta, args}]}, acc)
       when is_list(args) do
    acc = if offending?(fun, args) or sorts_dates?(fun, args, lhs), do: [call_meta[:line] | acc], else: acc
    {{:|>, meta, [lhs, {:__piped_enum__, call_meta, args}]}, acc}
  end

  defp collect({{:., _, [{:__aliases__, _, [:Enum]}, fun]}, meta, [enumerable | args]} = node, acc) do
    acc = if offending?(fun, args) or sorts_dates?(fun, args, enumerable), do: [meta[:line] | acc], else: acc
    {node, acc}
  end

  defp collect(node, acc) do
    {node, acc}
  end

  defp offending?(fun, [mapper | sorter]) when fun in @sort_by_family do
    date_key?(mapper) and not safe_sorter?(sorter)
  end

  defp offending?(:sort, [comparator]) do
    date_comparator?(comparator)
  end

  defp offending?(_fun, _args) do
    false
  end

  defp sorts_dates?(fun, args, enumerable) when fun in @value_sort_family do
    not safe_sorter?(args) and date_list?(enumerable)
  end

  defp sorts_dates?(_fun, _args, _enumerable) do
    false
  end

  defp date_list?({:|>, _, [inner, {{:., _, [{:__aliases__, _, [:Enum]}, :map]}, _, [mapper]}]}) do
    date_key?(mapper) or (date_preserving?(mapper) and date_list?(inner))
  end

  defp date_list?({:|>, _, [inner, {{:., _, [{:__aliases__, _, [:Enum]}, fun]}, _, _args}]})
       when fun in @order_preserving_stages do
    date_list?(inner)
  end

  defp date_list?({{:., _, [{:__aliases__, _, [:Enum]}, :map]}, _, [inner, mapper]}) do
    date_key?(mapper) or (date_preserving?(mapper) and date_list?(inner))
  end

  defp date_list?({{:., _, [{:__aliases__, _, [:Enum]}, fun]}, _, [inner | _args]})
       when fun in @order_preserving_stages do
    date_list?(inner)
  end

  defp date_list?(_enumerable) do
    false
  end

  defp date_preserving?({:&, _, [{:/, _, [call, _arity]}]}) do
    date_module_call?(call)
  end

  defp date_preserving?({:&, _, [call]}) do
    date_module_call?(call)
  end

  defp date_preserving?({:fn, _, [{:->, _, [[_arg], call]}]}) do
    date_module_call?(call)
  end

  defp date_preserving?(_mapper) do
    false
  end

  defp date_module_call?({{:., _, [{:__aliases__, _, [module]}, name]}, _, _args}) do
    module in @date_modules and name in @date_returning_functions
  end

  defp date_module_call?(_call) do
    false
  end

  defp date_key?({:&, _, [body]}) do
    date_term?(body)
  end

  defp date_key?({:fn, _, [{:->, _, [[arg], body]}]}) do
    date_term?(body) or Enum.any?(date_bound_vars(arg), &uses_var?(body, &1))
  end

  defp date_key?(_mapper) do
    false
  end

  defp date_bound_vars({:=, _, patterns}) do
    Enum.flat_map(patterns, &date_bound_vars/1)
  end

  defp date_bound_vars({:%, _, [_struct, map]}) do
    date_bound_vars(map)
  end

  defp date_bound_vars({:%{}, _, pairs}) do
    Enum.flat_map(pairs, &date_pair_vars/1)
  end

  defp date_bound_vars(_pattern) do
    []
  end

  defp date_pair_vars({key, {name, _, context}}) when is_atom(key) and is_atom(name) and is_atom(context) do
    if Regex.match?(@date_field, Atom.to_string(key)), do: [name], else: []
  end

  defp date_pair_vars({_key, value}) do
    date_bound_vars(value)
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

  defp date_term?({:{}, _, elements}) do
    Enum.any?(elements, &date_field?/1)
  end

  defp date_term?({left, right}) do
    date_field?(left) or date_field?(right)
  end

  defp date_term?(term) do
    date_field?(term)
  end

  defp date_field?({{:., _, [{:__aliases__, _, _}, _name]}, _meta, []}) do
    false
  end

  defp date_field?({{:., _, [_receiver, name]}, meta, []}) when is_atom(name) do
    Keyword.get(meta, :no_parens, false) and Regex.match?(@date_field, Atom.to_string(name))
  end

  defp date_field?(_term) do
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

  defp date_comparator?({:&, _, [{operator, _, [left, right]}]}) when operator in @comparison_operators do
    date_field?(left) or date_field?(right)
  end

  defp date_comparator?({:fn, _, [{:->, _, [[_a, _b], {operator, _, [left, right]}]}]})
       when operator in @comparison_operators do
    date_field?(left) or date_field?(right)
  end

  defp date_comparator?(_comparator) do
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
