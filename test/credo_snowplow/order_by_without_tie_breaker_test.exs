defmodule CredoSnowplow.OrderByWithoutTieBreakerTest do
  use Credo.Test.Case

  alias CredoSnowplow.OrderByWithoutTieBreaker

  test "a custom date field pattern replaces the default and still respects tie-breakers" do
    issues =
      """
      from(row in Row, order_by: row.deadline)
      Row |> order_by(:inserted_at)
      Row |> order_by([:deadline, :id])
      Ecto.Query.last(Row, :deadline)
      """
      |> to_source_file()
      |> run_check(OrderByWithoutTieBreaker, date_field_pattern: ~r/^deadline$/)

    assert [%{line_no: 1, trigger: "deadline"}, %{line_no: 4, trigger: "deadline"}] = issues
  end

  describe "reports a lone timestamp-like order" do
    test "in a from/2 keyword with a direction list" do
      assert [issue] =
               """
               defmodule Sample do
                 def latest(id) do
                   from(r in Row, where: r.owner_id == ^id, order_by: [desc: r.inserted_at], limit: 1)
                 end
               end
               """
               |> to_source_file()
               |> run_check(OrderByWithoutTieBreaker)

      assert issue.check == OrderByWithoutTieBreaker
      assert issue.category == :warning
      assert issue.line_no == 3
      assert issue.message =~ "inserted_at"
    end

    test "on the line of the order in a multi-line from/2" do
      assert [%Credo.Issue{line_no: 5}] =
               """
               from(r in Row,
                 where:
                   r.owner_id == ^id and
                     r.active,
                 order_by: [desc: r.inserted_at]
               )
               """
               |> to_source_file()
               |> run_check(OrderByWithoutTieBreaker)
    end

    test "in a from/2 keyword with a bare binding field" do
      assert [%Credo.Issue{check: OrderByWithoutTieBreaker}] =
               """
               from(r in Row, order_by: r.updated_at)
               """
               |> to_source_file()
               |> run_check(OrderByWithoutTieBreaker)
    end

    test "in a from/2 keyword with a direction tuple" do
      assert [%Credo.Issue{check: OrderByWithoutTieBreaker}] =
               """
               from(r in Row, order_by: {:desc, :sent_on})
               """
               |> to_source_file()
               |> run_check(OrderByWithoutTieBreaker)
    end

    test "in a piped order_by/3 with a binding" do
      assert [issue] =
               """
               Row
               |> where([r], r.active)
               |> order_by([r], desc: r.inserted_at)
               |> limit(1)
               """
               |> to_source_file()
               |> run_check(OrderByWithoutTieBreaker)

      assert issue.check == OrderByWithoutTieBreaker
      assert issue.line_no == 3
    end

    test "in a piped order_by/2 with an atom field" do
      assert [%Credo.Issue{check: OrderByWithoutTieBreaker}] =
               """
               Row |> order_by(desc: :inserted_at) |> first()
               """
               |> to_source_file()
               |> run_check(OrderByWithoutTieBreaker)
    end

    test "in an unpiped order_by/3" do
      assert [%Credo.Issue{check: OrderByWithoutTieBreaker}] =
               """
               order_by(query, [r], asc: r.due_date)
               """
               |> to_source_file()
               |> run_check(OrderByWithoutTieBreaker)
    end

    test "in a remote Ecto.Query.order_by call" do
      assert [%Credo.Issue{check: OrderByWithoutTieBreaker}] =
               """
               Ecto.Query.order_by(Row, :inserted_at)
               """
               |> to_source_file()
               |> run_check(OrderByWithoutTieBreaker)
    end

    test "in a field/2 term" do
      assert [%Credo.Issue{check: OrderByWithoutTieBreaker}] =
               """
               from(r in Row, order_by: [desc: field(r, :report_month)])
               """
               |> to_source_file()
               |> run_check(OrderByWithoutTieBreaker)
    end

    test "in a schema preload_order" do
      assert [%Credo.Issue{check: OrderByWithoutTieBreaker}] =
               """
               defmodule Account do
                 schema "accounts" do
                   has_many :posts, Post, preload_order: [asc: :inserted_at]
                 end
               end
               """
               |> to_source_file()
               |> run_check(OrderByWithoutTieBreaker)
    end

    test "in a pinned preload subquery" do
      assert [%Credo.Issue{check: OrderByWithoutTieBreaker}] =
               """
               from(a in Account, preload: [comments: ^from(c in Comment, order_by: [desc: c.inserted_at])])
               """
               |> to_source_file()
               |> run_check(OrderByWithoutTieBreaker)
    end

    test "with a pinned direction in a direction tuple" do
      assert [issue] =
               """
               Text
               |> order_by([t], [{^order, t.inserted_at}])
               |> limit(1)
               """
               |> to_source_file()
               |> run_check(OrderByWithoutTieBreaker)

      assert issue.check == OrderByWithoutTieBreaker
      assert issue.line_no == 2
    end

    test "with a pinned direction in a from/2 keyword" do
      assert [%Credo.Issue{check: OrderByWithoutTieBreaker}] =
               """
               from(r in Row, order_by: [{^dir, r.updated_at}], limit: 1)
               """
               |> to_source_file()
               |> run_check(OrderByWithoutTieBreaker)
    end

    test "in an aliased Ecto.Query.order_by call" do
      assert [issue] =
               """
               defmodule Sample do
                 alias Ecto.Query

                 def oldest(query) do
                   Query.order_by(query, asc: :inserted_at)
                 end
               end
               """
               |> to_source_file()
               |> run_check(OrderByWithoutTieBreaker)

      assert issue.check == OrderByWithoutTieBreaker
      assert issue.line_no == 5
    end

    test "in a piped last/2 on a timestamp" do
      assert [issue] =
               """
               Row
               |> last(:inserted_at)
               |> Repo.one()
               """
               |> to_source_file()
               |> run_check(OrderByWithoutTieBreaker)

      assert issue.check == OrderByWithoutTieBreaker
      assert issue.line_no == 2
    end

    test "in an unpiped first/2 on a timestamp" do
      assert [%Credo.Issue{check: OrderByWithoutTieBreaker}] =
               """
               Repo.one(first(query, :updated_at))
               """
               |> to_source_file()
               |> run_check(OrderByWithoutTieBreaker)
    end

    test "in a remote Ecto.Query.last/2 on a timestamp" do
      assert [%Credo.Issue{check: OrderByWithoutTieBreaker}] =
               """
               query |> Ecto.Query.last(:inserted_at) |> Repo.one()
               """
               |> to_source_file()
               |> run_check(OrderByWithoutTieBreaker)
    end

    test "in an aliased Query.first/2 on a timestamp" do
      assert [%Credo.Issue{check: OrderByWithoutTieBreaker}] =
               """
               Query.first(query, [desc: :inserted_at])
               """
               |> to_source_file()
               |> run_check(OrderByWithoutTieBreaker)
    end

    test "once per offending order in a file" do
      issues =
        """
        defmodule Sample do
          def a, do: from(r in Row, order_by: [desc: r.inserted_at])
          def b, do: Row |> order_by(asc: :updated_at)
          def c, do: from(r in Row, order_by: [desc: r.inserted_at, desc: r.id])
        end
        """
        |> to_source_file()
        |> run_check(OrderByWithoutTieBreaker)

      assert length(issues) == 2
    end
  end

  describe "does not report" do
    test "an order that ends with a tie-breaker" do
      """
      from(r in Row, order_by: [desc: r.inserted_at, desc: r.id], limit: 1)
      """
      |> to_source_file()
      |> run_check(OrderByWithoutTieBreaker)
      |> refute_issues()
    end

    test "a piped order with a tie-breaker" do
      """
      Row |> order_by([r], asc: r.inserted_at, asc: r.id)
      """
      |> to_source_file()
      |> run_check(OrderByWithoutTieBreaker)
      |> refute_issues()
    end

    test "a piped order whose tie-breaker is in a chained order_by" do
      """
      query
      |> order_by([r], desc: r.inserted_at)
      |> order_by([r], desc: r.id)
      """
      |> to_source_file()
      |> run_check(OrderByWithoutTieBreaker)
      |> refute_issues()
    end

    test "a from/2 order whose tie-breaker is in a repeated order_by keyword" do
      """
      from r in query,
        order_by: [desc: r.inserted_at],
        order_by: [desc: r.id]
      """
      |> to_source_file()
      |> run_check(OrderByWithoutTieBreaker)
      |> refute_issues()
    end

    test "a lone order on a field that is not timestamp-like" do
      """
      from(r in Row, order_by: [asc: r.name])
      """
      |> to_source_file()
      |> run_check(OrderByWithoutTieBreaker)
      |> refute_issues()
    end

    test "a lone order on the id" do
      """
      Row |> order_by(desc: :id)
      """
      |> to_source_file()
      |> run_check(OrderByWithoutTieBreaker)
      |> refute_issues()
    end

    test "a pinned dynamic order" do
      """
      from(r in Row, order_by: ^order)
      """
      |> to_source_file()
      |> run_check(OrderByWithoutTieBreaker)
      |> refute_issues()
    end

    test "a pinned direction followed by a tie-breaker" do
      """
      Text |> order_by([t], [{^order, t.inserted_at}, {^order, t.id}])
      """
      |> to_source_file()
      |> run_check(OrderByWithoutTieBreaker)
      |> refute_issues()
    end

    test "a pinned dynamic term inside a list" do
      """
      Row |> order_by([r], ^[desc: dynamic([r], r.inserted_at)])
      """
      |> to_source_file()
      |> run_check(OrderByWithoutTieBreaker)
      |> refute_issues()
    end

    test "a first/1 or last/1 with no order" do
      """
      Row |> last() |> Repo.one()
      Repo.one(first(query))
      Ecto.Query.last(query)
      """
      |> to_source_file()
      |> run_check(OrderByWithoutTieBreaker)
      |> refute_issues()
    end

    test "a first/2 or last/2 with a tie-breaker" do
      """
      Row |> last([:inserted_at, :id]) |> Repo.one()
      Ecto.Query.first(query, desc: :inserted_at, desc: :id)
      """
      |> to_source_file()
      |> run_check(OrderByWithoutTieBreaker)
      |> refute_issues()
    end

    test "List.first and List.last on a list" do
      """
      List.first([:inserted_at])
      List.last([:updated_at])
      """
      |> to_source_file()
      |> run_check(OrderByWithoutTieBreaker)
      |> refute_issues()
    end

    test "a function definition named last" do
      """
      defmodule Sorting do
        def last(query, :inserted_at) do
          query
        end
      end
      """
      |> to_source_file()
      |> run_check(OrderByWithoutTieBreaker)
      |> refute_issues()
    end

    test "a function definition named order_by" do
      """
      defmodule Sorting do
        def order_by(query, :inserted_at), do: query
      end
      """
      |> to_source_file()
      |> run_check(OrderByWithoutTieBreaker)
      |> refute_issues()
    end
  end
end
