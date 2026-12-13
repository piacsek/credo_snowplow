defmodule CredoSnowplow.RequireFreezeClockTest do
  use Credo.Test.Case

  alias CredoSnowplow.RequireFreezeClock

  @message "Freeze MyApp.Clock with freeze_clock!/1 from MyApp.ClockHelpers, " <>
             "so utc_now/0, utc_now/1 and utc_today/0 all read one instant."

  @params [
    clock_module: Acme.Time,
    clock_mock: Acme.Time.Fake,
    clock_real: Acme.Time.System,
    freeze_helper: :pin_time!,
    freeze_helper_module: Acme.TimeHelpers
  ]

  test "reports a direct stub on the clock mock" do
    assert [issue] =
             """
             defmodule ClockTest do
               use ExUnit.Case, async: true

               setup do
                 stub(MyApp.Clock.Mox, :utc_now, fn -> ~U[2026-01-01 12:00:00Z] end)
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(RequireFreezeClock)

    assert issue.check == RequireFreezeClock
    assert issue.line_no == 5
    assert issue.message == @message
  end

  test "reports Mox.stub, Mox.expect and expect" do
    issues =
      """
      defmodule ClockTest do
        use ExUnit.Case, async: true

        test "frozen" do
          Mox.stub(MyApp.Clock.Mox, :utc_today, fn -> ~D[2026-01-01] end)
          Mox.expect(MyApp.Clock.Mox, :utc_now, fn -> ~U[2026-01-01 12:00:00Z] end)
          expect(MyApp.Clock.Mox, :utc_now, 2, fn -> ~U[2026-01-01 12:00:00Z] end)
        end
      end
      """
      |> to_source_file()
      |> run_check(RequireFreezeClock)

    assert [first, second, third] = Enum.sort_by(issues, & &1.line_no)
    assert first.line_no == 5
    assert second.line_no == 6
    assert third.line_no == 7
  end

  test "reports the pipe form and an aliased Clock.Mox" do
    issues =
      """
      defmodule ClockTest do
        use ExUnit.Case, async: true

        alias MyApp.Clock

        setup do
          Clock.Mox
          |> stub(:utc_today, fn -> ~D[2026-01-02] end)
          |> stub(:utc_now, fn -> ~U[2026-01-01 12:00:00Z] end)

          :ok
        end
      end
      """
      |> to_source_file()
      |> run_check(RequireFreezeClock)

    assert [first, second] = Enum.sort_by(issues, & &1.line_no)
    assert first.line_no == 8
    assert second.line_no == 9
  end

  test "reports stub_with a module other than the real clock" do
    assert [issue] =
             """
             defmodule ClockTest do
               use ExUnit.Case, async: true

               test "custom" do
                 Mox.stub_with(MyApp.Clock.Mox, MyFakeClock)
               end
             end
             """
             |> to_source_file()
             |> run_check(RequireFreezeClock)

    assert issue.line_no == 5
  end

  test "does not report freeze_clock!/1 or stub_with the real clock" do
    """
    defmodule ClockTest do
      use ExUnit.Case, async: true

      import MyApp.ClockHelpers

      test "frozen" do
        freeze_clock!(~U[2026-01-01 12:00:00Z])
        Mox.stub_with(MyApp.Clock.Mox, MyApp.Clock.Real)
        stub_with(MyApp.Clock.Mox, MyApp.Clock.Real)
      end
    end
    """
    |> to_source_file()
    |> run_check(RequireFreezeClock)
    |> refute_issues()
  end

  test "does not report stubs on other mocks" do
    """
    defmodule ClockTest do
      use ExUnit.Case, async: true

      test "other mocks" do
        stub(MyApp.Mailer.Mox, :deliver, fn _opts -> {:ok, %{}} end)
        Other.Mox |> stub(:utc_now, fn -> ~U[2026-01-01 12:00:00Z] end)
      end
    end
    """
    |> to_source_file()
    |> run_check(RequireFreezeClock)
    |> refute_issues()
  end

  describe "with configured clock modules" do
    test "reports a stub on the configured mock" do
      assert [issue] =
               """
               defmodule ClockTest do
                 test "frozen" do
                   stub(Acme.Time.Fake, :utc_now, fn -> ~U[2026-01-01 12:00:00Z] end)
                 end
               end
               """
               |> to_source_file()
               |> run_check(RequireFreezeClock, @params)

      assert issue.line_no == 3
    end

    test "names the configured modules and helper in the message" do
      assert [issue] =
               """
               defmodule ClockTest do
                 test "frozen" do
                   stub(Acme.Time.Fake, :utc_now, fn -> ~U[2026-01-01 12:00:00Z] end)
                 end
               end
               """
               |> to_source_file()
               |> run_check(RequireFreezeClock, @params)

      assert issue.message ==
               "Freeze Acme.Time with pin_time!/1 from Acme.TimeHelpers, " <>
                 "so utc_now/0, utc_now/1 and utc_today/0 all read one instant."
    end

    test "does not report stub_with the configured real clock" do
      """
      defmodule ClockTest do
        test "reset" do
          Mox.stub_with(Acme.Time.Fake, Acme.Time.System)
        end
      end
      """
      |> to_source_file()
      |> run_check(RequireFreezeClock, @params)
      |> refute_issues()
    end

    test "does not report a stub on the default mock" do
      """
      defmodule ClockTest do
        test "frozen" do
          stub(MyApp.Clock.Mox, :utc_now, fn -> ~U[2026-01-01 12:00:00Z] end)
        end
      end
      """
      |> to_source_file()
      |> run_check(RequireFreezeClock, @params)
      |> refute_issues()
    end

    test "reports a stub on a configured mock written as its bare alias" do
      assert [issue] =
               """
               defmodule ClockTest do
                 alias MyApp.ClockMock

                 test "frozen" do
                   Mox.stub(ClockMock, :utc_now, fn -> ~U[2026-01-01 12:00:00Z] end)
                 end
               end
               """
               |> to_source_file()
               |> run_check(RequireFreezeClock, clock_mock: MyApp.ClockMock)

      assert issue.line_no == 5
    end
  end

  describe "with the default clock mock" do
    test "reports a stub on the default mock written as MyApp.Clock.Mox or Clock.Mox" do
      assert [first, second] =
               """
               defmodule ClockTest do
                 test "frozen" do
                   stub(MyApp.Clock.Mox, :utc_now, fn -> ~U[2026-01-01 12:00:00Z] end)
                   stub(Clock.Mox, :utc_today, fn -> ~D[2026-01-01] end)
                 end
               end
               """
               |> to_source_file()
               |> run_check(RequireFreezeClock)
               |> Enum.sort_by(& &1.line_no)

      assert first.line_no == 3
      assert second.line_no == 4
    end

    test "does not read a bare Mox as the default mock" do
      """
      defmodule ClockTest do
        test "other" do
          stub(Mox, :utc_now, fn -> ~U[2026-01-01 12:00:00Z] end)
          Mox |> stub(:utc_today, fn -> ~D[2026-01-01] end)
        end
      end
      """
      |> to_source_file()
      |> run_check(RequireFreezeClock)
      |> refute_issues()
    end

    test "does not read a longer alias that ends in the mock's segments as the mock" do
      """
      defmodule ClockTest do
        test "other" do
          stub(Other.MyApp.Clock.Mox, :utc_now, fn -> ~U[2026-01-01 12:00:00Z] end)
        end
      end
      """
      |> to_source_file()
      |> run_check(RequireFreezeClock)
      |> refute_issues()
    end
  end
end
