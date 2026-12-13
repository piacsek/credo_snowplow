defmodule CredoSnowplow.MixedFrozenClockTest do
  use Credo.Test.Case

  alias CredoSnowplow.MixedFrozenClock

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
             |> run_check(MixedFrozenClock, @my_app)

    assert issue.check == MixedFrozenClock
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
             |> run_check(MixedFrozenClock, @my_app)

    assert issue.check == MixedFrozenClock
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
             |> run_check(MixedFrozenClock, @my_app)

    assert issue.check == MixedFrozenClock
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
             |> run_check(MixedFrozenClock, @my_app)

    assert issue.check == MixedFrozenClock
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
             |> run_check(MixedFrozenClock, @my_app)

    assert issue.check == MixedFrozenClock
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
      |> run_check(MixedFrozenClock, @my_app)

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
             |> run_check(MixedFrozenClock, @my_app)

    assert issue.check == MixedFrozenClock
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
             |> run_check(MixedFrozenClock, @my_app)

    assert issue.check == MixedFrozenClock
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
    |> run_check(MixedFrozenClock, @my_app)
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
    |> run_check(MixedFrozenClock, @my_app)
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
    |> run_check(MixedFrozenClock, @my_app)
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
    |> run_check(MixedFrozenClock, @my_app)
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
    |> run_check(MixedFrozenClock, @my_app)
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
               |> run_check(MixedFrozenClock, @params)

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
               |> run_check(MixedFrozenClock, @params)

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
      |> run_check(MixedFrozenClock, @params)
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
               |> run_check(MixedFrozenClock, clock_mock: MyApp.ClockMock)

      assert issue.line_no == 6
    end
  end
end
