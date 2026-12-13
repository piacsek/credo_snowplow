defmodule CredoSnowplow.OrderByWithoutTieBreaker do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [date_field_pattern: ~r/(_at|_on|date|month)$/],
    explanations: [
      check: """
      An Ecto order whose only key is a timestamp-like field (`*_at`, `*_on`, `*date`,
      `*month`) has no defined order for rows that share that value. Many tables keep
      whole seconds (`timestamp(0)` columns, Ecto `:utc_datetime`, plain `timestamps()`
      without a microsecond type), so rows written in the same second tie. A "latest row" query (`limit: 1`, `first/1`, `Repo.one`) then returns a
      random row, and a rendered list comes back in random order. Tests that insert two
      rows in quick succession flake on it.

      End the order with a unique key:

          from(r in Row, order_by: [desc: r.inserted_at, desc: r.id], limit: 1)

      On a bigint id this is insertion order. On a UUID id it is deterministic but not
      insertion order, so a test that asserts order there must give its fixtures
      distinct timestamps.

      Credo sees one file at a time and cannot tell a microsecond column from a
      second-precision one, so this check asks for a deterministic order everywhere.

      Covered shapes: the `order_by:` keyword of `from/2` (including pinned preload
      subqueries), `order_by/2,3` calls piped or not, remote `order_by/2,3` calls on any
      alias (`Ecto.Query.order_by`, `Query.order_by`), `first/2` and `last/2` with an
      order (local, `Ecto.Query.` or an alias ending in `Query`), and the
      `preload_order:` option of an association. A pinned direction
      (`{^dir, r.inserted_at}`) is still checked. A fully pinned order (`^order`) is
      skipped. Chained `order_by` calls in one pipe and repeated `order_by:` keys in
      one `from/2` add up to one order, so a tie-breaker in a later one counts.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#break-ties-when-ordering-by-a-timestamp
      """,
      params: [
        date_field_pattern: "Regular expression replacing the default date field name pattern."
      ]
    ]

  use CredoSnowplow.Helpers.RequiredParams, optional: [date_field_pattern: {:regex, ~r/(_at|deadline)$/}]

  @directions [
    :asc,
    :desc,
    :asc_nulls_first,
    :asc_nulls_last,
    :desc_nulls_first,
    :desc_nulls_last
  ]
  @order_calls [:order_by, :first, :last]
  @order_keys [:order_by, :preload_order]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    pattern = Params.get(params, :date_field_pattern, __MODULE__)

    source_file
    |> SourceFile.ast()
    |> Macro.prewalk({[], 1}, &collect/2)
    |> elem(1)
    |> elem(0)
    |> Enum.filter(fn {field, _line} -> Regex.match?(pattern, Atom.to_string(field)) end)
    |> Enum.reverse()
    |> Enum.map(fn {field, line} -> issue(issue_meta, field, line) end)
  end

  defp collect({definer, _meta, [{name, _, _} | body]}, acc)
       when definer in [:def, :defp] and name in @order_calls do
    {body, acc}
  end

  defp collect({:|>, meta, _args} = node, {issues, line}) do
    line = Keyword.get(meta, :line, line)

    if node |> pipe_segments() |> Enum.count(&order_by_call?/1) > 1 do
      {drop_order_bys(node), {issues, line}}
    else
      {node, {issues, line}}
    end
  end

  defp collect([_ | _] = list, acc) do
    if Keyword.keyword?(list) and length(Keyword.get_values(list, :order_by)) > 1 do
      {Keyword.delete(list, :order_by), acc}
    else
      {list, acc}
    end
  end

  defp collect({key, order} = node, {issues, line}) when key in @order_keys do
    {node, {add_lone_field(order, issues, first_line(order) || line), line}}
  end

  defp collect({name, meta, args} = node, {issues, line})
       when name in @order_calls and is_list(args) and args != [] do
    line = Keyword.get(meta, :line, line)
    {node, {add_lone_field(List.last(args), issues, line), line}}
  end

  defp collect({{:., _, [{:__aliases__, _, aliases}, :order_by]}, meta, args} = node, {issues, line})
       when is_list(aliases) and is_list(args) and args != [] do
    line = Keyword.get(meta, :line, line)
    {node, {add_lone_field(List.last(args), issues, line), line}}
  end

  defp collect({{:., _, [{:__aliases__, _, aliases}, name]}, meta, [_query, order]} = node, {issues, line})
       when name in [:first, :last] and is_list(aliases) do
    line = Keyword.get(meta, :line, line)
    {node, {add_query_order(aliases, order, issues, line), line}}
  end

  defp collect({{:., _, [{:__aliases__, _, aliases}, name]}, meta, [order]} = node, {issues, line})
       when name in [:first, :last] and is_list(aliases) do
    line = Keyword.get(meta, :line, line)
    {node, {add_query_order(aliases, order, issues, line), line}}
  end

  defp collect({_name, meta, _args} = node, {issues, line}) when is_list(meta) do
    {node, {issues, Keyword.get(meta, :line, line)}}
  end

  defp collect(node, acc) do
    {node, acc}
  end

  defp pipe_segments({:|>, _, [left, right]}), do: pipe_segments(left) ++ [right]
  defp pipe_segments(head), do: [head]

  defp drop_order_bys({:|>, meta, [left, right]}), do: {:|>, meta, [drop_order_bys(left), drop_order_bys(right)]}
  defp drop_order_bys(segment), do: if(order_by_call?(segment), do: nil, else: segment)

  defp order_by_call?({:order_by, _, [_ | _]}), do: true
  defp order_by_call?({{:., _, [{:__aliases__, _, _}, :order_by]}, _, [_ | _]}), do: true
  defp order_by_call?(_segment), do: false

  defp add_query_order(aliases, order, issues, line) do
    if List.last(aliases) == :Query do
      add_lone_field(order, issues, line)
    else
      issues
    end
  end

  defp add_lone_field(order, issues, line) do
    case lone_field(order) do
      {:ok, field} -> [{field, line} | issues]
      :error -> issues
    end
  end

  defp lone_field([term]) do
    lone_field(term)
  end

  defp lone_field({direction, term}) when direction in @directions do
    field_name(term)
  end

  defp lone_field({{:^, _, [_direction]}, term}) do
    field_name(term)
  end

  defp lone_field({:{}, _, [direction, term]}) when direction in @directions do
    field_name(term)
  end

  defp lone_field(term) do
    field_name(term)
  end

  defp field_name(field) when is_atom(field) and field not in [nil, true, false] do
    {:ok, field}
  end

  defp field_name({{:., _, [{binding, _, context}, field]}, _, []})
       when is_atom(binding) and is_atom(context) and is_atom(field) do
    {:ok, field}
  end

  defp field_name({:field, _, [{binding, _, context}, field]})
       when is_atom(binding) and is_atom(context) and is_atom(field) do
    {:ok, field}
  end

  defp field_name(_other) do
    :error
  end

  defp first_line(ast) do
    ast
    |> Macro.prewalk(nil, fn
      {_name, meta, _args} = node, nil when is_list(meta) -> {node, Keyword.get(meta, :line)}
      node, line -> {node, line}
    end)
    |> elem(1)
  end

  defp issue(issue_meta, field, line) do
    format_issue(
      issue_meta,
      line_no: line,
      trigger: Atom.to_string(field),
      message:
        "Order by #{field} alone does not order rows that share that value. Add a unique tie-breaker such as the id."
    )
  end
end
