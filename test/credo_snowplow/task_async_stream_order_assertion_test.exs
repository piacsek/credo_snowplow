defmodule CredoSnowplow.TaskAsyncStreamOrderAssertionTest do
  use Credo.Test.Case, async: true

  alias CredoSnowplow.TaskAsyncStreamOrderAssertion

  test "reports a fixed order at the assertion consuming a local unordered stream" do
    assert [issue] =
             check("""
             results = Task.async_stream([a, b], &fetch/1, ordered: false)
             assert Enum.to_list(results) == [{:ok, a}, {:ok, b}]
             """)

    assert issue.line_no == 2
    assert issue.message =~ "ordered: false"
  end

  test "recognizes direct, piped and materialized streams and both call forms" do
    issues =
      check("""
      assert Enum.to_list(Task.async_stream(items, &fetch/1, ordered: false)) === [ok: 1, ok: 2]
      assert [ok: 1, ok: 2] == items |> Task.async_stream(&fetch/1, ordered: false) |> Enum.to_list()
      values = items |> Task.async_stream(MyApp, :fetch, [], ordered: false) |> Enum.to_list()
      assert [{:ok, ^first}, {:ok, ^last}] = values
      """)

    assert Enum.map(issues, & &1.line_no) == [1, 2, 4]
  end

  test "resolves standard library aliases and ignores shadowed modules" do
    issues =
      check("""
      alias Task, as: Worker
      alias MyApp.Task
      assert Enum.to_list(Worker.async_stream(items, &fetch/1, ordered: false)) == [ok: 1, ok: 2]
      assert Enum.to_list(Task.async_stream(items, &fetch/1, ordered: false)) == [ok: 1, ok: 2]
      """)

    assert [%{line_no: 3}] = issues
  end

  test "ignores ordered, single-worker and unknown delivery options" do
    """
    assert Enum.to_list(Task.async_stream(items, &fetch/1)) == [ok: 1, ok: 2]
    assert Enum.to_list(Task.async_stream(items, &fetch/1, ordered: true)) == [ok: 1, ok: 2]
    assert Enum.to_list(Task.async_stream(items, &fetch/1, ordered: false, max_concurrency: 1)) == [ok: 1, ok: 2]
    assert Enum.to_list(Task.async_stream(items, &fetch/1, opts)) == [ok: 1, ok: 2]
    assert Enum.to_list(Task.async_stream(items, &fetch/1, ordered: ordered?)) == [ok: 1, ok: 2]
    assert Enum.to_list(Other.async_stream(items, &fetch/1, ordered: false)) == [ok: 1, ok: 2]
    """
    |> check()
    |> refute_issues()
  end

  test "ignores explicit sorting, sets and assertions that accept either order" do
    """
    results = Task.async_stream(items, &fetch/1, ordered: false)
    assert results |> Enum.sort() |> Enum.to_list() == [ok: 1, ok: 2]
    assert results |> Enum.to_list() |> Enum.sort() == [ok: 1, ok: 2]
    assert MapSet.new(results) == MapSet.new([ok: 1, ok: 2])
    assert [{:ok, a}, {:ok, b}] = Enum.to_list(results)
    assert Enum.to_list(results) == []
    assert Enum.to_list(results) == [ok: 1]
    assert Enum.to_list(results) == [ok: 1, ok: 1]
    """
    |> check()
    |> refute_issues()
  end

  test "does not propagate a binding backward, after reassignment, or across scopes" do
    """
    test "one" do
      assert Enum.to_list(results) == [ok: 1, ok: 2]
      results = Task.async_stream(items, &fetch/1, ordered: false)
      Enum.each(cases, fn results -> assert Enum.to_list(results) == [ok: 1, ok: 2] end)
      results = ordered_results()
      assert Enum.to_list(results) == [ok: 1, ok: 2]
      results = Task.async_stream(items, &fetch/1, ordered: false)
    end

    test "another", %{results: results} do
      assert Enum.to_list(results) == [ok: 1, ok: 2]
    end
    """
    |> check()
    |> refute_issues()
  end

  defp check(source), do: source |> to_source_file() |> run_check(TaskAsyncStreamOrderAssertion)
end
