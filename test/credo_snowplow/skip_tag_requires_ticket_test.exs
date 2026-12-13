defmodule CredoSnowplow.SkipTagRequiresTicketTest do
  use Credo.Test.Case

  alias CredoSnowplow.SkipTagRequiresTicket

  @params [
    ticket_pattern: "JIRA-\\d+",
    ticket_example: "JIRA-7",
    quarantine_tag: :parked
  ]

  test "reports a bare @tag :skip" do
    assert [issue] =
             """
             defmodule SkippedTest do
               use ExUnit.Case, async: true

               @tag :skip
               test "never runs" do
                 assert true
               end
             end
             """
             |> to_source_file()
             |> run_check(SkipTagRequiresTicket)

    assert issue.check == SkipTagRequiresTicket
    assert issue.category == :warning
    assert issue.line_no == 4

    assert issue.message ==
             "Do not skip tests. Fix the cause, or quarantine with `@tag quarantine: \"TICKET-123\"`."
  end

  test "reports a skip with a reason" do
    assert [issue] =
             """
             defmodule SkippedTest do
               use ExUnit.Case, async: true

               @tag skip: "flaky test"
               test "never runs" do
                 assert true
               end
             end
             """
             |> to_source_file()
             |> run_check(SkipTagRequiresTicket)

    assert issue.check == SkipTagRequiresTicket
    assert issue.line_no == 4
  end

  test "reports a skip whose reason names a ticket" do
    assert [issue] =
             """
             defmodule SkippedTest do
               use ExUnit.Case, async: true

               @tag skip: "TICKET-123"
               test "never runs" do
                 assert true
               end
             end
             """
             |> to_source_file()
             |> run_check(SkipTagRequiresTicket)

    assert issue.check == SkipTagRequiresTicket
  end

  test "reports a skip next to other tags" do
    assert [issue] =
             """
             defmodule SkippedTest do
               use ExUnit.Case, async: true

               @tag capture_log: true, skip: true
               test "never runs" do
                 assert true
               end
             end
             """
             |> to_source_file()
             |> run_check(SkipTagRequiresTicket)

    assert issue.check == SkipTagRequiresTicket
  end

  test "reports a @moduletag skip" do
    assert [issue] =
             """
             defmodule SkippedTest do
               use ExUnit.Case, async: true
               @moduletag :skip

               test "never runs" do
                 assert true
               end
             end
             """
             |> to_source_file()
             |> run_check(SkipTagRequiresTicket)

    assert issue.check == SkipTagRequiresTicket
    assert issue.line_no == 3
  end

  test "reports a @describetag skip written over two lines" do
    assert [issue] =
             """
             defmodule SkippedTest do
               use ExUnit.Case, async: true

               describe "dropped feature" do
                 @describetag skip:
                                "the feature was dropped"

                 test "never runs" do
                   assert true
                 end
               end
             end
             """
             |> to_source_file()
             |> run_check(SkipTagRequiresTicket)

    assert issue.check == SkipTagRequiresTicket
    assert issue.line_no == 5
  end

  test "reports a skip given as a map" do
    assert [issue] =
             """
             defmodule SkippedTest do
               use ExUnit.Case, async: true

               @tag %{skip: "later"}
               test "never runs" do
                 assert true
               end
             end
             """
             |> to_source_file()
             |> run_check(SkipTagRequiresTicket)

    assert issue.check == SkipTagRequiresTicket
  end

  test "reports every skip in a file" do
    issues =
      """
      defmodule SkippedTest do
        use ExUnit.Case, async: true

        @tag :skip
        test "first" do
          assert true
        end

        @tag skip: "flaky"
        test "second" do
          assert true
        end
      end
      """
      |> to_source_file()
      |> run_check(SkipTagRequiresTicket)

    assert [first, second] = Enum.sort_by(issues, & &1.line_no)
    assert first.line_no == 4
    assert second.line_no == 9
  end

  test "accepts a quarantine tag whose value is a ticket key" do
    """
    defmodule QuarantinedTest do
      use ExUnit.Case, async: true

      @tag quarantine: "TICKET-123"
      test "runs nightly" do
        assert true
      end
    end
    """
    |> to_source_file()
    |> run_check(SkipTagRequiresTicket)
    |> refute_issues()
  end

  test "accepts a quarantine @describetag whose value is a ticket key" do
    """
    defmodule QuarantinedTest do
      use ExUnit.Case, async: true

      describe "racy" do
        @describetag quarantine: "TEAM5-12"

        test "runs nightly" do
          assert true
        end
      end
    end
    """
    |> to_source_file()
    |> run_check(SkipTagRequiresTicket)
    |> refute_issues()
  end

  test "reports a quarantine value with text around the key" do
    assert [issue] =
             """
             defmodule QuarantinedTest do
               use ExUnit.Case, async: true

               @tag quarantine: "TICKET-123 flaky on CI"
               test "runs nightly" do
                 assert true
               end
             end
             """
             |> to_source_file()
             |> run_check(SkipTagRequiresTicket)

    assert issue.check == SkipTagRequiresTicket

    assert issue.message ==
             "A quarantine value must be a ticket key and nothing else, like `@tag quarantine: \"TICKET-123\"`."
  end

  test "reports a quarantine value that only looks like a key" do
    assert [issue] =
             """
             defmodule QuarantinedTest do
               use ExUnit.Case, async: true

               @tag quarantine: "flaky"
               test "runs nightly" do
                 assert true
               end
             end
             """
             |> to_source_file()
             |> run_check(SkipTagRequiresTicket)

    assert issue.check == SkipTagRequiresTicket
  end

  test "reports a bare quarantine tag" do
    assert [issue] =
             """
             defmodule QuarantinedTest do
               use ExUnit.Case, async: true

               @tag :quarantine
               test "runs nightly" do
                 assert true
               end
             end
             """
             |> to_source_file()
             |> run_check(SkipTagRequiresTicket)

    assert issue.check == SkipTagRequiresTicket
  end

  test "reports a quarantine value that is not a string literal" do
    assert [issue] =
             """
             defmodule QuarantinedTest do
               use ExUnit.Case, async: true

               @ticket "TICKET-123"

               @tag quarantine: @ticket
               test "runs nightly" do
                 assert true
               end
             end
             """
             |> to_source_file()
             |> run_check(SkipTagRequiresTicket)

    assert issue.check == SkipTagRequiresTicket
  end

  test "ignores other tags" do
    """
    defmodule TaggedTest do
      use ExUnit.Case, async: true

      @moduletag :external
      @tag capture_log: true
      @describetag timeout: 1_000
      test "runs" do
        assert true
      end
    end
    """
    |> to_source_file()
    |> run_check(SkipTagRequiresTicket)
    |> refute_issues()
  end

  describe "with a configured ticket pattern and quarantine tag" do
    test "accepts the configured tag with a key matching the configured pattern" do
      """
      defmodule QuarantinedTest do
        use ExUnit.Case, async: true

        @tag parked: "JIRA-7"
        test "runs nightly" do
          assert true
        end
      end
      """
      |> to_source_file()
      |> run_check(SkipTagRequiresTicket, @params)
      |> refute_issues()
    end

    test "reports a key that matches only the default pattern" do
      assert [issue] =
               """
               defmodule QuarantinedTest do
                 use ExUnit.Case, async: true

                 @tag parked: "TICKET-123"
                 test "runs nightly" do
                   assert true
                 end
               end
               """
               |> to_source_file()
               |> run_check(SkipTagRequiresTicket, @params)

      assert issue.line_no == 4

      assert issue.message ==
               "A quarantine value must be a ticket key and nothing else, like `@tag parked: \"JIRA-7\"`."
    end

    test "reports a bare configured tag" do
      assert [issue] =
               """
               defmodule QuarantinedTest do
                 use ExUnit.Case, async: true

                 @tag :parked
                 test "runs nightly" do
                   assert true
                 end
               end
               """
               |> to_source_file()
               |> run_check(SkipTagRequiresTicket, @params)

      assert issue.line_no == 4
    end

    test "names the configured tag and example in the skip message" do
      assert [issue] =
               """
               defmodule SkippedTest do
                 use ExUnit.Case, async: true

                 @tag :skip
                 test "never runs" do
                   assert true
                 end
               end
               """
               |> to_source_file()
               |> run_check(SkipTagRequiresTicket, @params)

      assert issue.message ==
               "Do not skip tests. Fix the cause, or quarantine with `@tag parked: \"JIRA-7\"`."
    end

    test "ignores the default quarantine tag" do
      """
      defmodule QuarantinedTest do
        use ExUnit.Case, async: true

        @tag quarantine: "flaky"
        test "runs nightly" do
          assert true
        end

        @tag :quarantine
        test "runs too" do
          assert true
        end
      end
      """
      |> to_source_file()
      |> run_check(SkipTagRequiresTicket, @params)
      |> refute_issues()
    end
  end
end
