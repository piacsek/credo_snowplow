defmodule CredoSnowplow.ArrayAggWithoutOrder do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    explanations: [
      check: """
      Postgres builds `array_agg`, `string_agg`, `json_agg` and `jsonb_agg` results in
      the order the plan feeds rows in. That order changes with the plan, table
      statistics and parallel workers, so the same data can come back as `["5", "2",
      "3", "4"]` on one run and `["2", "3", "4", "5"]` on the next. Users see the
      shuffle and tests that compare lists flake.

      Put an `ORDER BY` inside the aggregate call:

          fragment("array_agg(? ORDER BY ?)", d.value, d.value)
          fragment("string_agg(?, ',' ORDER BY ?)", k.code, k.code)

      When two aggregates must line up (scores and flags from the same rows), order
      both by the same unique key. `DISTINCT` inside the call is accepted because
      Postgres sorts to remove duplicates. An `ORDER BY` after the call (for example
      after `FILTER (...)`) does not count.

      The check reads every string literal, so it covers `fragment/1` and raw SQL.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#order-inside-sql-aggregates
      """
    ]

  @aggregate ~r/\b(?:array|string|json|jsonb)_agg\s*\(/i
  @ordered ~r/\border\s+by\b|\bdistinct\b/i

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)

    source_file
    |> SourceFile.ast()
    |> offending_lines()
    |> Enum.map(&issue(issue_meta, &1))
  end

  defp offending_lines(ast) do
    {_ast, lines} = Macro.prewalk(ast, [], &collect/2)
    Enum.reverse(lines)
  end

  defp collect({_form, meta, args} = node, acc) when is_list(args) do
    lines =
      args
      |> Enum.filter(&is_binary/1)
      |> Enum.flat_map(&unordered_aggregates/1)
      |> Enum.map(fn _aggregate -> meta[:line] end)

    {node, Enum.reverse(lines) ++ acc}
  end

  defp collect(node, acc) do
    {node, acc}
  end

  defp unordered_aggregates(sql) do
    @aggregate
    |> Regex.scan(sql, return: :index)
    |> Enum.map(fn [{start, length}] -> call_body(sql, start + length) end)
    |> Enum.reject(&Regex.match?(@ordered, &1))
  end

  defp call_body(sql, open_paren_end) do
    sql
    |> binary_part(open_paren_end, byte_size(sql) - open_paren_end)
    |> take_until_close(1, [])
  end

  defp take_until_close(<<")", _rest::binary>>, 1, acc) do
    acc |> Enum.reverse() |> IO.iodata_to_binary()
  end

  defp take_until_close(<<")", rest::binary>>, depth, acc) do
    take_until_close(rest, depth - 1, [")" | acc])
  end

  defp take_until_close(<<"(", rest::binary>>, depth, acc) do
    take_until_close(rest, depth + 1, ["(" | acc])
  end

  defp take_until_close(<<char::utf8, rest::binary>>, depth, acc) do
    take_until_close(rest, depth, [<<char::utf8>> | acc])
  end

  defp take_until_close(<<>>, _depth, acc) do
    acc |> Enum.reverse() |> IO.iodata_to_binary()
  end

  defp issue(issue_meta, line_no) do
    format_issue(
      issue_meta,
      line_no: line_no,
      message: "SQL aggregate without ORDER BY returns rows in plan order. Add ORDER BY inside the aggregate call."
    )
  end
end
