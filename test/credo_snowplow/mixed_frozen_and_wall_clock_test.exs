defmodule CredoSnowplow.MixedFrozenAndWallClockTest do
  use Credo.Test.Case

  alias CredoSnowplow.MixedFrozenAndWallClock

  test "reports Erlang system time reads alongside a freeze helper and allows monotonic time" do
    issues =
      """
      freeze_clock!(~U[2026-01-01 00:00:00Z])
      now = :erlang.system_time(:second)
      read = &:os.system_time/0
      :erlang.monotonic_time()
      """
      |> to_source_file()
      |> run_check(MixedFrozenAndWallClock, freeze_helper: :freeze_clock!)

    assert Enum.map(issues, & &1.line_no) == [2, 3]
  end

  test "only reports each external read once with a freeze helper and custom callback" do
    assert [issue] =
             """
             pin!(DateTime.utc_now())
             Clock.Mox |> stub(:instant, fn -> @instant end)
             Mox.expect(Clock.Mox, :instant, &DateTime.utc_now/0)
             System.system_time(:second)
             """
             |> to_source_file()
             |> run_check(MixedFrozenAndWallClock,
               freeze_helper: :pin!,
               clock_mock: Acme.Clock.Mox,
               clock_callbacks: [instant: 0]
             )

    assert issue.line_no == 4
  end

  test "recognizes only configured callback arities" do
    params = [clock_mock: Acme.Clock.Mox, clock_callbacks: [instant: 1]]

    assert [_] =
             run_check(
               to_source_file("stub(Clock.Mox, :instant, fn _ -> @now end); Timex.today()"),
               MixedFrozenAndWallClock,
               params
             )

    refute_issues(
      run_check(
        to_source_file("stub(Clock.Mox, :instant, fn -> @now end); Timex.today()"),
        MixedFrozenAndWallClock,
        params
      )
    )
  end

  @my_app [clock_mock: MyApp.Clock.Mox]
  @params [clock_module: Acme.Time, clock_mock: Acme.Time.Fake]

  test "reports DateTime.utc_now/0 in a file that stubs the clock mock with a ~U literal" do
    assert [issue] =
             """
             defmodule FrozenTest do
               use ExUnit.Case, async: true
               import Mox

               test "publish" do
                 stub(MyApp.Clock.Mox, :utc_now, fn -> ~U[2026-12-01 00:30:00Z] end)
                 insert(:post, published_at: DateTime.utc_now())
               end
             end
             """
             |> to_source_file()
             |> run_check(MixedFrozenAndWallClock, @my_app)

    assert issue.check == MixedFrozenAndWallClock
    assert issue.category == :warning
    assert issue.line_no == 7

    assert issue.message ==
             "This file freezes MyApp.Clock.Mox but reads the wall clock here. Read the frozen clock instead."
  end

  test "reports Date.utc_today/0 when the clock is frozen through expect and a module attribute" do
    assert [issue] =
             """
             defmodule FrozenTest do
               use ExUnit.Case, async: true

               @today ~D[2026-11-18]

               setup do
                 Mox.expect(MyApp.Clock.Mox, :utc_today, fn -> @today end)
                 month = Date.beginning_of_month(Date.utc_today())
                 %{month: month}
               end
             end
             """
             |> to_source_file()
             |> run_check(MixedFrozenAndWallClock, @my_app)

    assert issue.check == MixedFrozenAndWallClock
    assert issue.line_no == 8
  end

  test "reports NaiveDateTime.utc_now/1 used to stamp rows in a frozen file" do
    assert [issue] =
             """
             defmodule FrozenTest do
               use ExUnit.Case, async: true

               test "bulk rows" do
                 Mox.stub(MyApp.Clock.Mox, :utc_now, fn -> ~U[2026-09-15 18:00:00Z] end)
                 now = NaiveDateTime.utc_now(:second)
                 Repo.insert_all(Comment, [%{inserted_at: now, updated_at: now}])
               end
             end
             """
             |> to_source_file()
             |> run_check(MixedFrozenAndWallClock, @my_app)

    assert issue.check == MixedFrozenAndWallClock
    assert issue.line_no == 6
  end

  test "reports NaiveDateTime.local_now/0 in a frozen file" do
    assert [issue] =
             """
             defmodule FrozenTest do
               use ExUnit.Case, async: true

               test "local" do
                 Mox.stub(MyApp.Clock.Mox, :utc_now, fn -> ~U[2026-09-15 18:00:00Z] end)
                 assert NaiveDateTime.local_now()
               end
             end
             """
             |> to_source_file()
             |> run_check(MixedFrozenAndWallClock, @my_app)

    assert issue.check == MixedFrozenAndWallClock
    assert issue.line_no == 6
  end

  test "reports a wall clock call when the mock is aliased as Clock.Mox" do
    assert [issue] =
             """
             defmodule FrozenTest do
               use ExUnit.Case, async: true
               alias MyApp.Clock

               test "frozen" do
                 stub(Clock.Mox, :utc_now, fn -> ~U[2026-11-18 18:00:00Z] end)
                 assert DateTime.utc_now()
               end
             end
             """
             |> to_source_file()
             |> run_check(MixedFrozenAndWallClock, @my_app)

    assert issue.check == MixedFrozenAndWallClock
  end

  test "reports every wall clock call in the file" do
    issues =
      """
      defmodule FrozenTest do
        use ExUnit.Case, async: true

        test "frozen" do
          stub(MyApp.Clock.Mox, :utc_now, fn -> ~U[2026-11-18 18:00:00Z] end)
          DateTime.utc_now()
        end

        test "real" do
          Date.utc_today()
        end
      end
      """
      |> to_source_file()
      |> run_check(MixedFrozenAndWallClock, @my_app)

    assert [first, second] = Enum.sort_by(issues, & &1.line_no)
    assert first.line_no == 6
    assert second.line_no == 10
  end

  test "reports a wall clock call when the clock is frozen through a pipe" do
    assert [issue] =
             """
             defmodule FrozenTest do
               use ExUnit.Case, async: true

               test "frozen" do
                 MyApp.Clock.Mox |> stub(:utc_today, fn -> ~D[2026-01-02] end)
                 Date.utc_today()
               end
             end
             """
             |> to_source_file()
             |> run_check(MixedFrozenAndWallClock, @my_app)

    assert issue.check == MixedFrozenAndWallClock
    assert issue.line_no == 6
  end

  test "reports a wall clock call when the clock is frozen through a chained pipe" do
    assert [issue] =
             """
             defmodule FrozenTest do
               use ExUnit.Case, async: true

               setup do
                 MyApp.Clock.Mox
                 |> Mox.stub(:utc_today, fn -> ~D[2026-01-02] end)
                 |> stub(:utc_now, fn -> ~U[2026-01-01 12:00:00Z] end)

                 insert(:post, published_at: DateTime.utc_now())
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(MixedFrozenAndWallClock, @my_app)

    assert issue.check == MixedFrozenAndWallClock
    assert issue.line_no == 9
  end

  test "does not report a piped stub that delegates to the real clock" do
    """
    defmodule ShiftedClockTest do
      use ExUnit.Case, async: true

      test "an hour ahead" do
        MyApp.Clock.Mox
        |> stub(:utc_now, fn -> DateTime.add(DateTime.utc_now(), 3600) end)

        assert Date.utc_today()
      end
    end
    """
    |> to_source_file()
    |> run_check(MixedFrozenAndWallClock, @my_app)
    |> refute_issues()
  end

  test "does not report a file that freezes the clock and reads only the clock module" do
    """
    defmodule FrozenTest do
      use ExUnit.Case, async: true

      test "frozen" do
        stub(MyApp.Clock.Mox, :utc_now, fn -> ~U[2026-11-18 18:00:00Z] end)
        requested_at = DateTime.add(MyApp.Clock.utc_now(), -60, :second)
        assert requested_at
      end
    end
    """
    |> to_source_file()
    |> run_check(MixedFrozenAndWallClock, @my_app)
    |> refute_issues()
  end

  test "does not report wall clock calls in a file that never freezes the clock" do
    """
    defmodule RealClockTest do
      use ExUnit.Case, async: true

      test "real" do
        assert DateTime.utc_now()
        assert Date.utc_today()
      end
    end
    """
    |> to_source_file()
    |> run_check(MixedFrozenAndWallClock, @my_app)
    |> refute_issues()
  end

  test "does not report a stub that delegates to the real clock" do
    """
    defmodule ShiftedClockTest do
      use ExUnit.Case, async: true

      test "an hour ahead" do
        stub(MyApp.Clock.Mox, :utc_now, fn -> DateTime.add(DateTime.utc_now(), 3600) end)
        assert Date.utc_today()
      end
    end
    """
    |> to_source_file()
    |> run_check(MixedFrozenAndWallClock, @my_app)
    |> refute_issues()
  end

  test "does not count wall clock calls inside the frozen stub itself" do
    """
    defmodule FrozenTest do
      use ExUnit.Case, async: true

      test "frozen" do
        stub(MyApp.Clock.Mox, :utc_today, fn -> ~D[2026-11-18] end)
        stub(MyApp.Clock.Mox, :utc_now, fn -> DateTime.new!(~D[2026-11-18], ~T[18:00:00]) end)
      end
    end
    """
    |> to_source_file()
    |> run_check(MixedFrozenAndWallClock, @my_app)
    |> refute_issues()
  end

  describe "with configured clock modules" do
    test "reports a wall clock call in a file that freezes the configured mock" do
      assert [issue] =
               """
               defmodule FrozenTest do
                 test "frozen" do
                   stub(Acme.Time.Fake, :utc_now, fn -> ~U[2026-11-18 18:00:00Z] end)
                   DateTime.utc_now()
                 end
               end
               """
               |> to_source_file()
               |> run_check(MixedFrozenAndWallClock, @params)

      assert issue.line_no == 4
    end

    test "names the configured modules in the message" do
      assert [issue] =
               """
               defmodule FrozenTest do
                 test "frozen" do
                   Acme.Time.Fake |> stub(:utc_now, fn -> ~U[2026-11-18 18:00:00Z] end)
                   DateTime.utc_now()
                 end
               end
               """
               |> to_source_file()
               |> run_check(MixedFrozenAndWallClock, @params)

      assert issue.message ==
               "This file freezes Acme.Time.Fake but reads the wall clock here. Read Acme.Time instead."
    end

    test "does not treat a stub on the MyApp mock as a freeze" do
      """
      defmodule FrozenTest do
        test "frozen" do
          stub(MyApp.Clock.Mox, :utc_now, fn -> ~U[2026-11-18 18:00:00Z] end)
          DateTime.utc_now()
        end
      end
      """
      |> to_source_file()
      |> run_check(MixedFrozenAndWallClock, @params)
      |> refute_issues()
    end

    test "reports a wall clock call in a file that freezes a configured mock written as its bare alias" do
      assert [issue] =
               """
               defmodule FrozenTest do
                 alias MyApp.ClockMock

                 test "frozen" do
                   Mox.stub(ClockMock, :utc_now, fn -> ~U[2026-11-18 18:00:00Z] end)
                   DateTime.utc_now()
                 end
               end
               """
               |> to_source_file()
               |> run_check(MixedFrozenAndWallClock, clock_mock: MyApp.ClockMock)

      assert issue.line_no == 6
    end
  end

  @message "This file freezes the clock with freeze_clock!/1 but reads the wall clock here. " <>
             "Read the clock or the frozen value instead."

  @helper_app [freeze_helper: :freeze_clock!, freeze_helper_module: MyApp.ClockHelpers]
  @helper_params [clock_module: Acme.Time, freeze_helper: :pin_time!, freeze_helper_module: Acme.TimeHelpers]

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
             |> run_check(MixedFrozenAndWallClock, @helper_app)

    assert issue.check == MixedFrozenAndWallClock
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
      |> run_check(MixedFrozenAndWallClock, @helper_app)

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
             |> run_check(MixedFrozenAndWallClock, @helper_app)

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
    |> run_check(MixedFrozenAndWallClock, @helper_app)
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
    |> run_check(MixedFrozenAndWallClock, @helper_app)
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
    |> run_check(MixedFrozenAndWallClock, @helper_app)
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
    |> run_check(MixedFrozenAndWallClock, @helper_app)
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
               |> run_check(MixedFrozenAndWallClock, @helper_params)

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
               |> run_check(MixedFrozenAndWallClock, @helper_params)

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
               |> run_check(MixedFrozenAndWallClock, @helper_params)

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
      |> run_check(MixedFrozenAndWallClock, @helper_params)
      |> refute_issues()
    end
  end
end
