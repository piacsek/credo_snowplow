defmodule CredoSnowplow.RemOfUniqueIntegerTest do
  use Credo.Test.Case

  alias CredoSnowplow.RemOfUniqueInteger

  test "reports rem of a System.unique_integer call" do
    assert [issue] =
             """
             defmodule SomeTest do
               defp unique_code do
                 "9" <> String.pad_leading(Integer.to_string(rem(System.unique_integer([:positive]), 10_000)), 4, "0")
               end
             end
             """
             |> to_source_file()
             |> run_check(RemOfUniqueInteger)

    assert issue.check == RemOfUniqueInteger
    assert issue.category == :warning
    assert issue.line_no == 3
    assert issue.message =~ "rem"
  end

  test "reports the piped form" do
    assert [issue] =
             """
             defmodule SomeTest do
               defp code do
                 "P" <> (System.unique_integer([:positive]) |> rem(1_679_616) |> Integer.to_string())
               end
             end
             """
             |> to_source_file()
             |> run_check(RemOfUniqueInteger)

    assert issue.check == RemOfUniqueInteger
  end

  test "reports rem of a variable bound from System.unique_integer in the same function" do
    assert [issue] =
             """
             defmodule SomeTest do
               defp region! do
                 seq = System.unique_integer([:positive])
                 insert(:region, code: "54\#{rem(seq, 1000)}")
               end
             end
             """
             |> to_source_file()
             |> run_check(RemOfUniqueInteger)

    assert issue.check == RemOfUniqueInteger
    assert issue.line_no == 4
  end

  test "reports a piped rem of a bound variable inside a test" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               test "phone" do
                 suffix = System.unique_integer([:positive])
                 number = "+1555" <> (suffix |> rem(10_000_000) |> Integer.to_string())
               end
             end
             """
             |> to_source_file()
             |> run_check(RemOfUniqueInteger)

    assert issue.check == RemOfUniqueInteger
  end

  test "reports base-36 of a bound unique integer" do
    assert [issue] =
             """
             defmodule SomeTest do
               defp region! do
                 n = System.unique_integer([:positive])
                 insert(:region, code: "T" <> String.pad_leading(Integer.to_string(n, 36), 4, "0"))
               end
             end
             """
             |> to_source_file()
             |> run_check(RemOfUniqueInteger)

    assert issue.check == RemOfUniqueInteger
    assert issue.line_no == 4
    assert issue.message =~ "base-36"
  end

  test "reports base-36 of a System.unique_integer call" do
    assert [issue] =
             """
             defmodule SomeTest do
               defp code do
                 System.unique_integer([:positive]) |> Integer.to_string(36)
               end
             end
             """
             |> to_source_file()
             |> run_check(RemOfUniqueInteger)

    assert issue.check == RemOfUniqueInteger
  end

  test "does not report a unique integer used whole" do
    """
    defmodule SomeTest do
      defp email do
        n = System.unique_integer([:positive])
        "user-\#{n}@example.com" <> Integer.to_string(n)
      end
    end
    """
    |> to_source_file()
    |> run_check(RemOfUniqueInteger)
    |> refute_issues()
  end

  test "does not report rem of an unrelated variable" do
    """
    defmodule SomeTest do
      defp other(n) do
        seq = System.unique_integer([:positive])
        {seq, rem(n, 10)}
      end

      defp elsewhere(seq) do
        rem(seq, 10)
      end
    end
    """
    |> to_source_file()
    |> run_check(RemOfUniqueInteger)
    |> refute_issues()
  end
end
