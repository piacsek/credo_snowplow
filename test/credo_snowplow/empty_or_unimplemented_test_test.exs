defmodule CredoSnowplow.EmptyOrUnimplementedTestTest do
  use Credo.Test.Case

  alias CredoSnowplow.EmptyOrUnimplementedTest

  test "reports a test with an empty do block" do
    assert [issue] =
             """
             defmodule EmptyTest do
               use ExUnit.Case, async: true

               test "does nothing" do
               end
             end
             """
             |> to_source_file()
             |> run_check(EmptyOrUnimplementedTest)

    assert issue.check == EmptyOrUnimplementedTest
    assert issue.category == :warning
    assert issue.line_no == 4
    assert issue.message =~ "has no body"
  end

  test "reports a test with a context argument and an empty do block" do
    assert [issue] =
             """
             defmodule EmptyWithContextTest do
               use ExUnit.Case, async: true

               test "does nothing", %{conn: conn} do
               end
             end
             """
             |> to_source_file()
             |> run_check(EmptyOrUnimplementedTest)

    assert issue.check == EmptyOrUnimplementedTest
    assert issue.line_no == 4
  end

  test "reports a bodiless test" do
    assert [issue] =
             """
             defmodule BodilessTest do
               use ExUnit.Case, async: true

               test "is not implemented"
             end
             """
             |> to_source_file()
             |> run_check(EmptyOrUnimplementedTest)

    assert issue.check == EmptyOrUnimplementedTest
    assert issue.line_no == 4
  end

  test "reports a test whose keyword do is nil" do
    assert [issue] =
             """
             defmodule KeywordEmptyTest do
               use ExUnit.Case, async: true

               test "does nothing", do: nil
             end
             """
             |> to_source_file()
             |> run_check(EmptyOrUnimplementedTest)

    assert issue.check == EmptyOrUnimplementedTest
  end

  test "reports every empty test inside a describe block" do
    issues =
      """
      defmodule DescribeTest do
        use ExUnit.Case, async: true

        describe "group" do
          test "first" do
          end

          test "second" do
          end
        end
      end
      """
      |> to_source_file()
      |> run_check(EmptyOrUnimplementedTest)

    assert [first, second] = Enum.sort_by(issues, & &1.line_no)
    assert first.line_no == 5
    assert second.line_no == 8
  end

  test "does not report a test with a body" do
    """
    defmodule RealTest do
      use ExUnit.Case, async: true

      test "adds", %{value: value} do
        assert value + 1 == 2
      end

      test "subtracts" do
        assert 2 - 1 == 1
      end
    end
    """
    |> to_source_file()
    |> run_check(EmptyOrUnimplementedTest)
    |> refute_issues()
  end

  test "does not report a test macro call outside a test module shape" do
    """
    defmodule Helpers do
      def test(name), do: name

      def run do
        test(1, 2)
      end
    end
    """
    |> to_source_file()
    |> run_check(EmptyOrUnimplementedTest)
    |> refute_issues()
  end
end
