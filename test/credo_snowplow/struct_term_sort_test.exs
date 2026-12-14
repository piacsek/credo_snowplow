defmodule CredoSnowplow.StructTermSortTest do
  use Credo.Test.Case, async: true

  alias CredoSnowplow.StructTermSort

  test "a custom date field pattern replaces the default for mappers, destructuring and comparators" do
    issues =
      """
      Enum.sort_by(rows, & &1.deadline)
      Enum.sort_by(rows, fn %{deadline: d} -> {d, 0} end)
      Enum.sort(rows, &(&1.deadline < &2.deadline))
      rows |> Enum.map(& &1.deadline) |> Enum.max()
      Enum.sort_by(rows, & &1.inserted_at)
      Enum.sort_by(rows, & &1.deadline, Date)
      """
      |> to_source_file()
      |> run_check(StructTermSort, date_field_pattern: ~r/^deadline$/)

    assert Enum.map(issues, & &1.line_no) == [1, 2, 3, 4]
  end

  test "explicit date transformations still identify dates when a field name is excluded" do
    issues =
      """
      rows |> Enum.map(& &1.inserted_at) |> Enum.map(&DateTime.to_date/1) |> Enum.sort()
      rows |> Enum.map(& &1.inserted_at) |> Enum.map(&DateTime.to_date/1) |> Enum.sort(Date)
      rows |> Enum.map(& &1.inserted_at) |> Enum.map(&DateTime.to_unix/1) |> Enum.sort()
      """
      |> to_source_file()
      |> run_check(StructTermSort, date_field_pattern: ~r/^deadline$/)

    assert [%{line_no: 1}] = issues
  end

  test "reports sort_by on a date field with no sorter" do
    assert [issue] =
             """
             defmodule Sorts do
               def run(posts) do
                 Enum.sort_by(posts, & &1.inserted_at)
               end
             end
             """
             |> to_source_file()
             |> run_check(StructTermSort)

    assert issue.check == StructTermSort
    assert issue.category == :warning
    assert issue.line_no == 3
  end

  test "reports a piped sort_by on a date field" do
    assert [%Credo.Issue{line_no: 4}] =
             """
             defmodule Sorts do
               def run(posts) do
                 posts
                 |> Enum.sort_by(& &1.inserted_at)
               end
             end
             """
             |> to_source_file()
             |> run_check(StructTermSort)
  end

  test "reports a bare :desc sorter" do
    assert [_issue] =
             """
             defmodule Sorts do
               def run(orders) do
                 Enum.sort_by(orders, fn i -> i.paid_at end, :desc)
               end
             end
             """
             |> to_source_file()
             |> run_check(StructTermSort)
  end

  test "reports a tuple key holding a date field" do
    assert [_issue] =
             """
             defmodule Sorts do
               def run(rows) do
                 rows |> Enum.sort_by(&{&1.job_date, &1.job_id})
               end
             end
             """
             |> to_source_file()
             |> run_check(StructTermSort)
  end

  test "reports a fn head that destructures a date field" do
    assert [_issue] =
             """
             defmodule Sorts do
               def run(orders) do
                 Enum.sort_by(orders, fn %{inserted_at: at} -> at end, :desc)
               end
             end
             """
             |> to_source_file()
             |> run_check(StructTermSort)
  end

  test "reports a fn head that destructures a date field from a struct" do
    assert [_issue] =
             """
             defmodule Sorts do
               def run(posts) do
                 Enum.sort_by(posts, fn %Post{id: id, begins_on: on} -> {on, id} end)
               end
             end
             """
             |> to_source_file()
             |> run_check(StructTermSort)
  end

  test "reports max_by with only an empty fallback" do
    assert [_issue] =
             """
             defmodule Sorts do
               def run(leads) do
                 Enum.max_by(leads, & &1.inserted_at, fn -> nil end)
               end
             end
             """
             |> to_source_file()
             |> run_check(StructTermSort)
  end

  test "reports min_by on a date field" do
    assert [_issue] =
             """
             defmodule Sorts do
               def run(shifts) do
                 Enum.min_by(shifts, & &1.starts_on)
               end
             end
             """
             |> to_source_file()
             |> run_check(StructTermSort)
  end

  test "reports Enum.sort with a < comparator on a date field" do
    assert [_issue] =
             """
             defmodule Sorts do
               def run(account) do
                 Enum.sort(account.schedules, &(&1.begins_on < &2.begins_on))
               end
             end
             """
             |> to_source_file()
             |> run_check(StructTermSort)
  end

  test "reports Enum.sort with a fn comparator on a date field" do
    assert [_issue] =
             """
             defmodule Sorts do
               def run(rows) do
                 Enum.sort(rows, fn a, b -> a.ends_at >= b.ends_at end)
               end
             end
             """
             |> to_source_file()
             |> run_check(StructTermSort)
  end

  test "reports every offending call in a file" do
    assert [_first, _second] =
             """
             defmodule Sorts do
               def run(posts) do
                 first = Enum.sort_by(posts, & &1.inserted_at)
                 second = Enum.max_by(posts, & &1.updated_at)
                 {first, second}
               end
             end
             """
             |> to_source_file()
             |> run_check(StructTermSort)
  end

  test "accepts a module sorter" do
    """
    defmodule Sorts do
      def run(posts) do
        posts
        |> Enum.sort_by(& &1.inserted_at, DateTime)
        |> Enum.max_by(& &1.inserted_at, NaiveDateTime)
      end
    end
    """
    |> to_source_file()
    |> run_check(StructTermSort)
    |> refute_issues()
  end

  test "accepts a direction and module tuple" do
    """
    defmodule Sorts do
      def run(posts) do
        Enum.sort_by(posts, & &1.inserted_at, {:desc, DateTime})
      end
    end
    """
    |> to_source_file()
    |> run_check(StructTermSort)
    |> refute_issues()
  end

  test "accepts min_by with a module and an empty fallback" do
    """
    defmodule Sorts do
      def run(leads) do
        Enum.min_by(leads, & &1.starts_on, Date, fn -> nil end)
      end
    end
    """
    |> to_source_file()
    |> run_check(StructTermSort)
    |> refute_issues()
  end

  test "accepts a custom sorter function" do
    """
    defmodule Sorts do
      def run(rows) do
        Enum.sort_by(rows, & &1.inserted_at, &datetime_sorter/2)
      end
    end
    """
    |> to_source_file()
    |> run_check(StructTermSort)
    |> refute_issues()
  end

  test "accepts a fn head that destructures a field that is not date-like" do
    """
    defmodule Sorts do
      def run(orders) do
        Enum.sort_by(orders, fn %{paid_at: _paid_at, amount: amount} -> amount end, :desc)
      end
    end
    """
    |> to_source_file()
    |> run_check(StructTermSort)
    |> refute_issues()
  end

  test "reports a fn sorter that compares its arguments with an operator" do
    assert [issue] =
             """
             defmodule Sorts do
               def run(posts) do
                 Enum.sort_by(posts, & &1.inserted_at, fn a, b -> a >= b end)
               end
             end
             """
             |> to_source_file()
             |> run_check(StructTermSort)

    assert issue.check == StructTermSort
    assert issue.line_no == 3
  end

  test "reports a fn sorter that compares its arguments in reverse" do
    assert [issue] =
             """
             defmodule Sorts do
               def run(posts) do
                 Enum.max_by(posts, fn c -> c.starts_on end, fn a, b -> b < a end)
               end
             end
             """
             |> to_source_file()
             |> run_check(StructTermSort)

    assert issue.check == StructTermSort
    assert issue.line_no == 3
  end

  test "reports a capture sorter that compares its arguments with an operator" do
    assert [issue] =
             """
             defmodule Sorts do
               def run(posts) do
                 Enum.sort_by(posts, & &1.inserted_at, &(&1 >= &2))
               end
             end
             """
             |> to_source_file()
             |> run_check(StructTermSort)

    assert issue.check == StructTermSort
    assert issue.line_no == 3
  end

  test "reports a fn sorter that negates an operator comparison" do
    assert [issue] =
             """
             defmodule Sorts do
               def run(posts) do
                 Enum.sort_by(posts, & &1.inserted_at, fn a, b -> not (a < b) end)
               end
             end
             """
             |> to_source_file()
             |> run_check(StructTermSort)

    assert issue.check == StructTermSort
    assert issue.line_no == 3
  end

  test "reports a mapped date field sorted with a capture operator" do
    assert [issue] =
             """
             defmodule Sorts do
               def run(rows) do
                 rows |> Enum.map(& &1.begins_at) |> Enum.sort(&(&1 <= &2))
               end
             end
             """
             |> to_source_file()
             |> run_check(StructTermSort)

    assert issue.check == StructTermSort
    assert issue.line_no == 3
  end

  test "accepts a capture sorter that calls the module compare" do
    """
    defmodule Sorts do
      def run(posts) do
        Enum.sort_by(posts, & &1.inserted_at, &(DateTime.compare(&1, &2) == :gt))
      end
    end
    """
    |> to_source_file()
    |> run_check(StructTermSort)
    |> refute_issues()
  end

  test "accepts a fn sorter that calls before?" do
    """
    defmodule Sorts do
      def run(posts) do
        Enum.sort_by(posts, & &1.starts_on, fn a, b -> not Date.before?(b, a) end)
      end
    end
    """
    |> to_source_file()
    |> run_check(StructTermSort)
    |> refute_issues()
  end

  test "accepts a fn sorter that calls the module compare" do
    """
    defmodule Sorts do
      def run(posts) do
        Enum.sort_by(posts, & &1.inserted_at, fn a, b -> DateTime.compare(a, b) != :lt end)
      end
    end
    """
    |> to_source_file()
    |> run_check(StructTermSort)
    |> refute_issues()
  end

  test "accepts a fn sorter that calls Time.compare" do
    """
    defmodule Sorts do
      def run(slots) do
        Enum.sort_by(slots, & &1.opening_time, fn a, b -> Time.compare(a, b) != :gt end)
      end
    end
    """
    |> to_source_file()
    |> run_check(StructTermSort)
    |> refute_issues()
  end

  test "reports a pipeline that maps a time field through Time.add and sorts it with no sorter" do
    assert [issue] =
             """
             defmodule Sorts do
               def run(slots) do
                 slots
                 |> Enum.map(& &1.opening_time)
                 |> Enum.map(&Time.add(&1, 60))
                 |> Enum.sort()
               end
             end
             """
             |> to_source_file()
             |> run_check(StructTermSort)

    assert issue.line_no == 6
  end

  test "names Time among the modules to pass as the sorter" do
    assert [issue] =
             """
             defmodule Sorts do
               def run(posts) do
                 Enum.sort_by(posts, & &1.inserted_at)
               end
             end
             """
             |> to_source_file()
             |> run_check(StructTermSort)

    assert issue.message ==
             "Sorting a date-like field by term order misorders Date, DateTime, NaiveDateTime and Time structs. " <>
               "Pass the module (Date, DateTime, NaiveDateTime, Time) as the sorter."
  end

  test "accepts a mapper that converts the date to a scalar" do
    """
    defmodule Sorts do
      def run(rows) do
        Enum.sort_by(rows, &DateTime.to_unix(&1.inserted_at))
      end
    end
    """
    |> to_source_file()
    |> run_check(StructTermSort)
    |> refute_issues()
  end

  test "accepts sort_by on a field that is not date-like" do
    """
    defmodule Sorts do
      def run(rows) do
        Enum.sort_by(rows, &{&1.rank, &1.name}, :desc)
      end
    end
    """
    |> to_source_file()
    |> run_check(StructTermSort)
    |> refute_issues()
  end

  test "reports a pipeline that maps a date field and then sorts it with no sorter" do
    assert [%Credo.Issue{line_no: 6}] =
             """
             defmodule Sorts do
               def run(availabilities, timezone) do
                 availabilities
                 |> Enum.map(& &1.begins_at)
                 |> Enum.map(&DateTime.shift_zone!(&1, timezone))
                 |> Enum.sort()
               end
             end
             """
             |> to_source_file()
             |> run_check(StructTermSort)
  end

  test "reports a mapped date field sorted with a bare direction" do
    assert [%Credo.Issue{line_no: 3}] =
             """
             defmodule Sorts do
               def run(rows) do
                 rows |> Enum.map(fn r -> r.starts_on end) |> Enum.sort(:desc)
               end
             end
             """
             |> to_source_file()
             |> run_check(StructTermSort)
  end

  test "reports max of a mapped date field with no sorter" do
    assert [%Credo.Issue{line_no: 3}] =
             """
             defmodule Sorts do
               def run(rows) do
                 Enum.map(rows, & &1.paid_at) |> Enum.max()
               end
             end
             """
             |> to_source_file()
             |> run_check(StructTermSort)
  end

  test "reports min of a mapped date field with only an empty fallback" do
    assert [%Credo.Issue{line_no: 3}] =
             """
             defmodule Sorts do
               def run(rows) do
                 rows |> Enum.map(& &1.paid_at) |> Enum.min(fn -> nil end)
               end
             end
             """
             |> to_source_file()
             |> run_check(StructTermSort)
  end

  test "reports a nested sort of a mapped date field" do
    assert [%Credo.Issue{line_no: 3}] =
             """
             defmodule Sorts do
               def run(rows) do
                 Enum.sort(Enum.map(rows, & &1.inserted_at))
               end
             end
             """
             |> to_source_file()
             |> run_check(StructTermSort)
  end

  test "accepts a mapped date field sorted with its module" do
    """
    defmodule Sorts do
      def run(rows) do
        rows
        |> Enum.map(& &1.begins_at)
        |> Enum.sort(DateTime)
      end
    end
    """
    |> to_source_file()
    |> run_check(StructTermSort)
    |> refute_issues()
  end

  test "accepts max of a mapped date field with its module" do
    """
    defmodule Sorts do
      def run(rows) do
        rows |> Enum.map(& &1.paid_at) |> Enum.max({:desc, Date}, fn -> nil end)
      end
    end
    """
    |> to_source_file()
    |> run_check(StructTermSort)
    |> refute_issues()
  end

  test "accepts a sort of mapped values that are not date-like" do
    """
    defmodule Sorts do
      def run(rows) do
        rows |> Enum.map(& &1.name) |> Enum.sort()
      end
    end
    """
    |> to_source_file()
    |> run_check(StructTermSort)
    |> refute_issues()
  end

  test "accepts a sort after a stage that turns dates into scalars" do
    """
    defmodule Sorts do
      def run(rows) do
        rows
        |> Enum.map(& &1.inserted_at)
        |> Enum.map(&DateTime.to_unix/1)
        |> Enum.sort()
      end
    end
    """
    |> to_source_file()
    |> run_check(StructTermSort)
    |> refute_issues()
  end

  test "accepts Enum.sort with a compare function" do
    """
    defmodule Sorts do
      def run(rows) do
        Enum.sort(rows, &(Date.compare(&1.begins_on, &2.begins_on) != :gt))
      end
    end
    """
    |> to_source_file()
    |> run_check(StructTermSort)
    |> refute_issues()
  end
end
