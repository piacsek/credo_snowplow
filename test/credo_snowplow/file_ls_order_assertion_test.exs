defmodule CredoSnowplow.FileLsOrderAssertionTest do
  use Credo.Test.Case, async: true

  alias CredoSnowplow.FileLsOrderAssertion

  test "reports a direct comparison to a directory listing at the assertion" do
    assert [issue] = check(~s|assert File.ls!(out_dir) == ["a.csv", "b.csv"]|)
    assert issue.line_no == 1
    assert issue.message =~ "Sort"
  end

  test "recognizes the ok tuple, either comparison direction, matches and pipes" do
    issues =
      check("""
      assert {:ok, ["a", "b"]} === File.ls(dir)
      assert {:ok, ["a", "b"]} = File.ls()
      assert File.ls(dir) == {:ok, ["a", "b"]}
      assert ["a", "b"] == dir |> File.ls!()
      assert [^first, ^last] = File.ls!()
      """)

    assert Enum.map(issues, & &1.line_no) == [1, 2, 3, 4, 5]
  end

  test "follows a destructured listing up to a rebinding" do
    issues =
      check("""
      assert {:ok, names} = File.ls(dir)
      assert names == ["a", "b"]
      names = Enum.sort(names)
      assert names == ["a", "b"]
      """)

    assert [%{line_no: 2}] = issues
  end

  test "ignores order-insensitive comparisons and lists with no fixed order" do
    """
    assert Enum.sort(File.ls!(dir)) == ["a", "b"]
    assert MapSet.new(File.ls!(dir)) == MapSet.new(["a", "b"])
    assert File.ls!(dir) == []
    assert File.ls(dir) == {:ok, ["a"]}
    assert [a, b] = File.ls!(dir)
    assert [_, _] = File.ls!(dir)
    assert [first, second | rest] = File.ls!(dir)
    """
    |> check()
    |> refute_issues()
  end

  test "ignores different functions, non-assertions and incompatible return shapes" do
    """
    assert MyFile.ls!(dir) == ["a", "b"]
    assert File.ls(dir) == ["a", "b"]
    assert File.ls!(dir) == {:ok, ["a", "b"]}
    File.ls!(dir) == ["a", "b"]
    alias MyApp.Storage, as: File
    assert File.ls!(dir) == ["a", "b"]
    """
    |> check()
    |> refute_issues()
  end

  defp check(source), do: source |> to_source_file() |> run_check(FileLsOrderAssertion)
end
