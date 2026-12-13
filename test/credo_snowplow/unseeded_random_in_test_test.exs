defmodule CredoSnowplow.UnseededRandomInTestTest do
  use Credo.Test.Case

  alias CredoSnowplow.UnseededRandomInTest

  test "reports Enum.random in a test body" do
    assert [issue] =
             """
             defmodule MyTest do
               use ExUnit.Case, async: true

               test "drops an unknown key" do
                 key = Enum.random([:admin, :email])
                 assert key
               end
             end
             """
             |> to_source_file()
             |> run_check(UnseededRandomInTest)

    assert issue.check == UnseededRandomInTest
    assert issue.category == :warning
    assert issue.line_no == 5
    assert issue.trigger == "Enum.random"

    assert issue.message ==
             "Enum.random in a test without a pinned seed. Enumerate the cases, use System.unique_integer/1, " <>
               "or call :rand.seed/2 in the same test or fn."
  end

  test "reports a random value interpolated into an id" do
    assert [issue] =
             """
             defmodule MyTest do
               use ExUnit.Case, async: true

               test "converts" do
                 insert(:account, external_id: "\#{:rand.uniform(99_999)}")
               end
             end
             """
             |> to_source_file()
             |> run_check(UnseededRandomInTest)

    assert issue.trigger == ":rand.uniform"
  end

  test "reports random calls in a module attribute and in a private helper" do
    issues =
      """
      defmodule MyTest do
        use ExUnit.Case, async: true

        @email "alice@example." <> Enum.random(["com", "org"])

        defp message_id, do: :rand.uniform(999)
      end
      """
      |> to_source_file()
      |> run_check(UnseededRandomInTest)

    assert [first, second] = Enum.sort_by(issues, & &1.line_no)
    assert first.line_no == 4
    assert second.line_no == 6
  end

  test "reports the piped form of Enum.shuffle" do
    assert [issue] =
             """
             defmodule MyTest do
               use ExUnit.Case, async: true

               test "sorts" do
                 0..9 |> Enum.shuffle() |> Enum.each(&insert(:post, position: &1))
               end
             end
             """
             |> to_source_file()
             |> run_check(UnseededRandomInTest)

    assert issue.trigger == "Enum.shuffle"
  end

  test "reports a call when the seed is set in a different test" do
    assert [issue] =
             """
             defmodule MyTest do
               use ExUnit.Case, async: true

               test "seeds" do
                 :rand.seed(:exsss, {1, 2, 3})
               end

               test "draws" do
                 Enum.random([1, 2])
               end
             end
             """
             |> to_source_file()
             |> run_check(UnseededRandomInTest)

    assert issue.line_no == 9
  end

  test "does not report calls inside a fn that seeds :rand" do
    """
    defmodule MyTest do
      use ExUnit.Case, async: true

      test "replays the same operations" do
        ops = fn seed ->
          :rand.seed(:exsss, {seed, seed * 3, seed * 11})
          Enum.map(1..10, fn _ -> Enum.random([:add, :remove]) end)
        end

        assert ops.(1) == ops.(1)
      end
    end
    """
    |> to_source_file()
    |> run_check(UnseededRandomInTest)
    |> refute_issues()
  end

  test "does not report calls inside a test that seeds :rand" do
    """
    defmodule MyTest do
      use ExUnit.Case, async: true

      test "fuzzes with a pinned seed" do
        :rand.seed(:exsss, {1, 2, 3})
        values = Enum.take_random(1..100, 5)
        assert length(values) == 5
      end
    end
    """
    |> to_source_file()
    |> run_check(UnseededRandomInTest)
    |> refute_issues()
  end

  test "does not count a one-argument :rand.seed, which seeds from the clock" do
    assert [issue] =
             """
             defmodule MyTest do
               use ExUnit.Case, async: true

               test "draws" do
                 :rand.seed(:exsss)
                 Enum.random([1, 2])
               end
             end
             """
             |> to_source_file()
             |> run_check(UnseededRandomInTest)

    assert issue.trigger == "Enum.random"
  end

  test "does not report unique integers or enumerated cases" do
    """
    defmodule MyTest do
      use ExUnit.Case, async: true

      test "uses unique ids" do
        id = "ID\#{System.unique_integer([:positive])}"

        for tld <- ["com", "org"] do
          assert String.ends_with?("alice@example." <> tld, tld)
        end

        assert id
      end
    end
    """
    |> to_source_file()
    |> run_check(UnseededRandomInTest)
    |> refute_issues()
  end
end
