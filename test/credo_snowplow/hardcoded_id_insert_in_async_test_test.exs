defmodule CredoSnowplow.HardcodedIdInsertInAsyncTestTest do
  use Credo.Test.Case, async: true

  alias CredoSnowplow.HardcodedIdInsertInAsyncTest

  test "reports a positive integer id passed to insert in an async file" do
    assert [issue] =
             "insert(:user, id: 123_456)"
             |> async_file()
             |> to_source_file()
             |> run_check(HardcodedIdInsertInAsyncTest)

    assert issue.check == HardcodedIdInsertInAsyncTest
    assert issue.category == :warning
    assert issue.line_no == 5
  end

  test "reports a zero id passed to insert!" do
    assert [_issue] =
             "insert!(:account, id: 0)"
             |> async_file()
             |> to_source_file()
             |> run_check(HardcodedIdInsertInAsyncTest)
  end

  test "reports an id in a map passed to insert_list" do
    assert [_issue] =
             "insert_list(2, :post, %{id: 1})"
             |> async_file()
             |> to_source_file()
             |> run_check(HardcodedIdInsertInAsyncTest)
  end

  test "reports an id in a struct passed to Repo.insert!" do
    assert [_issue] =
             "Repo.insert!(%MyApp.User{id: 789})"
             |> async_file()
             |> to_source_file()
             |> run_check(HardcodedIdInsertInAsyncTest)
  end

  test "reports each insert_all with a literal nonnegative id once" do
    issues =
      """
      Repo.insert_all(User, [%{id: generated}, %{id: 55}, %{id: 56}])
      "users" |> Repo.insert_all([[id: 0]], returning: true)
      """
      |> async_file()
      |> to_source_file()
      |> run_check(HardcodedIdInsertInAsyncTest)

    assert Enum.map(issues, & &1.line_no) == [5, 6]
  end

  test "ignores bulk inserts without fixed nonnegative ids and query sources" do
    """
    Repo.insert_all(User, [%{id: -1}, %{id: next_id()}])
    Repo.insert_all(User, [[name: "Joe"]], on_conflict: [set: [id: 3]])
    Repo.insert_all(User, from(u in User, select: %{id: u.id}))
    """
    |> async_file()
    |> to_source_file()
    |> run_check(HardcodedIdInsertInAsyncTest)
    |> refute_issues()
  end

  test "reports each site" do
    issues =
      """
      insert(:post, id: 1)
      insert(:post, id: 2)
      """
      |> async_file()
      |> to_source_file()
      |> run_check(HardcodedIdInsertInAsyncTest)

    assert [first, second] = Enum.sort_by(issues, & &1.line_no)
    assert first.line_no == 5
    assert second.line_no == 6
  end

  test "does not report a negative id" do
    "insert(:user, id: -1)"
    |> async_file()
    |> to_source_file()
    |> run_check(HardcodedIdInsertInAsyncTest)
    |> refute_issues()
  end

  test "does not report a generated id" do
    "insert(:user, id: System.unique_integer([:positive]))"
    |> async_file()
    |> to_source_file()
    |> run_check(HardcodedIdInsertInAsyncTest)
    |> refute_issues()
  end

  test "does not report an in-memory struct" do
    "user = %MyApp.User{id: 123}"
    |> async_file()
    |> to_source_file()
    |> run_check(HardcodedIdInsertInAsyncTest)
    |> refute_issues()
  end

  test "reports a factory piped into insert" do
    assert [_issue] =
             ":account |> insert(id: 100_000)"
             |> async_file()
             |> to_source_file()
             |> run_check(HardcodedIdInsertInAsyncTest)
  end

  test "reports a build piped into insert" do
    assert [_issue] =
             "build(:account, id: 100_000) |> insert()"
             |> async_file()
             |> to_source_file()
             |> run_check(HardcodedIdInsertInAsyncTest)
  end

  test "reports a struct piped into Repo.insert!" do
    assert [_issue] =
             "%MyApp.User{id: 1} |> Repo.insert!()"
             |> async_file()
             |> to_source_file()
             |> run_check(HardcodedIdInsertInAsyncTest)
  end

  test "does not report a build with a fixed id that is never inserted" do
    "build(:account, id: 100_000)"
    |> async_file()
    |> to_source_file()
    |> run_check(HardcodedIdInsertInAsyncTest)
    |> refute_issues()
  end

  test "does not report a sync file" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      test "x" do
        insert(:user, id: 123_456)
      end
    end
    """
    |> to_source_file()
    |> run_check(HardcodedIdInsertInAsyncTest)
    |> refute_issues()
  end

  defp async_file(body) do
    """
    defmodule SomeTest do
      use ExUnit.Case, async: true

      test "x" do
        #{body}
      end
    end
    """
  end
end
