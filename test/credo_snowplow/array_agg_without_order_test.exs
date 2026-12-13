defmodule CredoSnowplow.ArrayAggWithoutOrderTest do
  use Credo.Test.Case

  alias CredoSnowplow.ArrayAggWithoutOrder

  test "reports array_agg in a fragment with no ORDER BY" do
    assert [issue] =
             """
             defmodule Query do
               def run(query) do
                 select(query, [d], %{
                   values: fragment("array_agg(?)", d.value)
                 })
               end
             end
             """
             |> to_source_file()
             |> run_check(ArrayAggWithoutOrder)

    assert issue.check == ArrayAggWithoutOrder
    assert issue.category == :warning
    assert issue.line_no == 4
  end

  test "reports string_agg with a separator but no ORDER BY" do
    assert [_issue] =
             """
             defmodule Query do
               def run(query) do
                 select(query, [k], fragment("string_agg(?, ',')", k.code))
               end
             end
             """
             |> to_source_file()
             |> run_check(ArrayAggWithoutOrder)
  end

  test "reports jsonb_agg whose ORDER BY sits outside the call" do
    assert [_issue] =
             """
             defmodule Query do
               def run(query) do
                 select(query, [g], fragment("coalesce(jsonb_agg(?) FILTER (WHERE ? IS NOT NULL), '[]')", g, g))
               end
             end
             """
             |> to_source_file()
             |> run_check(ArrayAggWithoutOrder)
  end

  test "reports each aggregate in a raw SQL heredoc" do
    assert [_first, _second] =
             """
             defmodule Query do
               @query \"""
               SELECT
                 (SELECT jsonb_agg(jsonb_build_object('id', v.id)) FROM violations v) AS violations,
                 (SELECT json_agg(c.id) FROM caps c) AS caps
               \"""

               def query, do: @query
             end
             """
             |> to_source_file()
             |> run_check(ArrayAggWithoutOrder)
  end

  test "accepts an aggregate with ORDER BY inside the call" do
    """
    defmodule Query do
      def run(query) do
        select(query, [g], %{
          slugs: fragment("array_agg(? ORDER BY ?)", g.slug, g.slug),
          objects: fragment("jsonb_agg(jsonb_build_object('id', ?) order by ?)", g.id, g.id)
        })
      end
    end
    """
    |> to_source_file()
    |> run_check(ArrayAggWithoutOrder)
    |> refute_issues()
  end

  test "accepts an aggregate over DISTINCT values" do
    """
    defmodule Query do
      def run(query) do
        select(query, [g], fragment("array_agg(DISTINCT ?)", g.slug))
      end
    end
    """
    |> to_source_file()
    |> run_check(ArrayAggWithoutOrder)
    |> refute_issues()
  end

  test "accepts SQL with no aggregate" do
    """
    defmodule Query do
      def run(query) do
        select(query, [g], fragment("coalesce(?, 0)", g.count))
      end
    end
    """
    |> to_source_file()
    |> run_check(ArrayAggWithoutOrder)
    |> refute_issues()
  end
end
