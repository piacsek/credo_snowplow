defmodule CredoSnowplow.NoSleepInTestsTest do
  use Credo.Test.Case

  alias CredoSnowplow.NoSleepInTests

  test "it should report Process.sleep with a number of milliseconds" do
    assert [issue] =
             """
             defmodule SleepyTest do
               use ExUnit.Case, async: true

               test "waits" do
                 Process.sleep(100)
               end
             end
             """
             |> to_source_file()
             |> run_check(NoSleepInTests)

    assert issue.check == NoSleepInTests
    assert issue.category == :warning
    assert issue.line_no == 5
    assert issue.message =~ "Process.sleep"
  end

  test "it should report :timer.sleep" do
    assert [issue] =
             """
             defmodule SleepyTest do
               test "waits" do
                 :timer.sleep(50)
               end
             end
             """
             |> to_source_file()
             |> run_check(NoSleepInTests)

    assert issue.check == NoSleepInTests
    assert issue.line_no == 3
  end

  test "it should report a sleep whose duration is a variable" do
    assert [%Credo.Issue{check: NoSleepInTests}] =
             """
             defmodule SleepyTest do
               @delay 300

               test "waits" do
                 Process.sleep(@delay)
               end
             end
             """
             |> to_source_file()
             |> run_check(NoSleepInTests)
  end

  test "it should report a sleep inside a stub" do
    assert [%Credo.Issue{check: NoSleepInTests}] =
             """
             defmodule SleepyTest do
               test "slow client" do
                 stub(Client.Mox, :get, fn _ -> Process.sleep(400) && :ok end)
               end
             end
             """
             |> to_source_file()
             |> run_check(NoSleepInTests)
  end

  test "it should report a captured Process.sleep" do
    assert [%Credo.Issue{check: NoSleepInTests}] =
             """
             defmodule SleepyTest do
               test "waits" do
                 Enum.each([10, 20], &Process.sleep/1)
               end
             end
             """
             |> to_source_file()
             |> run_check(NoSleepInTests)
  end

  test "it should report a receive whose only clause is an after with a timeout" do
    assert [issue] =
             """
             defmodule SleepyTest do
               test "waits" do
                 receive do
                 after
                   250 -> :ok
                 end
               end
             end
             """
             |> to_source_file()
             |> run_check(NoSleepInTests)

    assert issue.check == NoSleepInTests
    assert issue.line_no == 3
    assert issue.message =~ "receive"
  end

  test "it should report every sleep in a file" do
    issues =
      """
      defmodule SleepyTest do
        test "waits twice" do
          Process.sleep(3)
          Process.sleep(3)
        end
      end
      """
      |> to_source_file()
      |> run_check(NoSleepInTests)

    assert length(issues) == 2
  end

  test "it should NOT report Process.sleep(:infinity)" do
    """
    defmodule HangingStubTest do
      test "never answers" do
        stub(Client.Mox, :get, fn _ -> Process.sleep(:infinity) end)
      end
    end
    """
    |> to_source_file()
    |> run_check(NoSleepInTests)
    |> refute_issues()
  end

  test "it should NOT report a receive that matches a message" do
    """
    defmodule GateTest do
      test "waits for the gate" do
        receive do
          :go -> :ok
        after
          5_000 -> flunk("no go")
        end
      end
    end
    """
    |> to_source_file()
    |> run_check(NoSleepInTests)
    |> refute_issues()
  end

  test "it should NOT report a receive with an after of zero" do
    """
    defmodule DrainTest do
      test "drains the mailbox" do
        receive do
        after
          0 -> :empty
        end
      end
    end
    """
    |> to_source_file()
    |> run_check(NoSleepInTests)
    |> refute_issues()
  end

  test "it should NOT report a function named sleep on another module" do
    """
    defmodule OtherSleepTest do
      test "calls a domain sleep" do
        MyApp.Worker.sleep(8)
      end
    end
    """
    |> to_source_file()
    |> run_check(NoSleepInTests)
    |> refute_issues()
  end
end
