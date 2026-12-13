defmodule CredoSnowplow.WallClockWithFreezeClockTest do
  use Credo.Test.Case

  alias CredoSnowplow.WallClockWithFreezeClock

  @message "This file freezes the clock with freeze_clock!/1 but reads the wall clock here. " <>
             "Read the clock or the frozen value instead."

  @my_app [freeze_helper: :freeze_clock!, freeze_helper_module: MyApp.ClockHelpers]
  @params [clock_module: Acme.Time, freeze_helper: :pin_time!, freeze_helper_module: Acme.TimeHelpers]

  test "reports a wall-clock read in a file that calls freeze_clock!/1" do
    assert [issue] =
             """
             defmodule ClockTest do
               use ExUnit.Case, async: true

               import MyApp.ClockHelpers

               setup do
                 freeze_clock!(~U[2026-06-01 12:00:00Z])
                 begins_at = DateTime.add(DateTime.utc_now(), 1, :day)
                 %{begins_at: begins_at}
               end
             end
             """
             |> to_source_file()
             |> run_check(WallClockWithFreezeClock, @my_app)

    assert issue.check == WallClockWithFreezeClock
    assert issue.line_no == 8
    assert issue.message == @message
  end

  test "reports every wall-clock function" do
    issues =
      """
      defmodule ClockTest do
        use ExUnit.Case, async: true

        test "mixed" do
          MyApp.ClockHelpers.freeze_clock!(~U[2026-06-01 12:00:00Z])
          Date.utc_today()
          DateTime.now("Etc/UTC")
          DateTime.now!("Etc/UTC")
          NaiveDateTime.utc_now()
          NaiveDateTime.local_now()
        end
      end
      """
      |> to_source_file()
      |> run_check(WallClockWithFreezeClock, @my_app)

    assert [first, second, third, fourth, fifth] = Enum.sort_by(issues, & &1.line_no)
    assert first.line_no == 6
    assert second.line_no == 7
    assert third.line_no == 8
    assert fourth.line_no == 9
    assert fifth.line_no == 10
  end

  test "reports a wall-clock read before the freeze and through an aliased helper" do
    assert [issue] =
             """
             defmodule ClockTest do
               use ExUnit.Case, async: true

               alias MyApp.ClockHelpers

               @today Date.utc_today()

               setup do
                 ClockHelpers.freeze_clock!(fn -> ~U[2026-06-01 12:00:00Z] end)
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(WallClockWithFreezeClock, @my_app)

    assert issue.line_no == 6
  end

  test "does not report reads of the clock module or the frozen value" do
    """
    defmodule ClockTest do
      use ExUnit.Case, async: true

      import MyApp.ClockHelpers

      test "frozen" do
        now = freeze_clock!(~U[2026-06-01 12:00:00Z])
        DateTime.add(now, 1, :day)
        MyApp.Clock.utc_now()
        MyApp.Clock.utc_today()
      end
    end
    """
    |> to_source_file()
    |> run_check(WallClockWithFreezeClock, @my_app)
    |> refute_issues()
  end

  test "does not report a file that never calls freeze_clock!/1" do
    """
    defmodule ClockTest do
      use ExUnit.Case, async: true

      test "real clock" do
        DateTime.utc_now()
        Date.utc_today()
      end
    end
    """
    |> to_source_file()
    |> run_check(WallClockWithFreezeClock, @my_app)
    |> refute_issues()
  end

  test "does not report a clock that follows the wall clock" do
    """
    defmodule ClockTest do
      use ExUnit.Case, async: true

      import MyApp.ClockHelpers

      test "moving" do
        freeze_clock!(fn -> DateTime.add(DateTime.utc_now(), 1, :hour) end)
        Date.utc_today()
      end
    end
    """
    |> to_source_file()
    |> run_check(WallClockWithFreezeClock, @my_app)
    |> refute_issues()
  end

  test "does not report the wall-clock read that picks the frozen instant" do
    """
    defmodule ClockTest do
      use ExUnit.Case, async: true

      import MyApp.ClockHelpers

      test "frozen at start" do
        now = freeze_clock!(DateTime.truncate(DateTime.utc_now(), :second))
        DateTime.add(now, 1, :day)
      end
    end
    """
    |> to_source_file()
    |> run_check(WallClockWithFreezeClock, @my_app)
    |> refute_issues()
  end

  describe "with a configured freeze helper" do
    test "reports a wall-clock read in a file that calls the configured helper" do
      assert [issue] =
               """
               defmodule ClockTest do
                 test "frozen" do
                   pin_time!(~U[2026-06-01 12:00:00Z])
                   Date.utc_today()
                 end
               end
               """
               |> to_source_file()
               |> run_check(WallClockWithFreezeClock, @params)

      assert issue.line_no == 4
    end

    test "reports a wall-clock read in a file that calls the configured helper module" do
      assert [issue] =
               """
               defmodule ClockTest do
                 alias Acme.TimeHelpers

                 test "frozen" do
                   TimeHelpers.pin_time!(~U[2026-06-01 12:00:00Z])
                   Date.utc_today()
                 end
               end
               """
               |> to_source_file()
               |> run_check(WallClockWithFreezeClock, @params)

      assert issue.line_no == 6
    end

    test "names the configured clock and helper in the message" do
      assert [issue] =
               """
               defmodule ClockTest do
                 test "frozen" do
                   pin_time!(~U[2026-06-01 12:00:00Z])
                   Date.utc_today()
                 end
               end
               """
               |> to_source_file()
               |> run_check(WallClockWithFreezeClock, @params)

      assert issue.message ==
               "This file freezes Acme.Time with pin_time!/1 but reads the wall clock here. " <>
                 "Read Acme.Time or the frozen value instead."
    end

    test "does not treat the MyApp helper as a freeze" do
      """
      defmodule ClockTest do
        test "frozen" do
          freeze_clock!(~U[2026-06-01 12:00:00Z])
          MyApp.ClockHelpers.freeze_clock!(~U[2026-06-01 12:00:00Z])
          Acme.ClockHelpers.pin_time!(~U[2026-06-01 12:00:00Z])
          Date.utc_today()
        end
      end
      """
      |> to_source_file()
      |> run_check(WallClockWithFreezeClock, @params)
      |> refute_issues()
    end
  end
end
