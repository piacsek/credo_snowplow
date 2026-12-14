defmodule CredoSnowplow.PassthroughClockStubTest do
  use Credo.Test.Case

  alias CredoSnowplow.PassthroughClockStub

  @message "This MyApp.Clock.Mox stub returns the wall clock and freezes nothing. " <>
             "Freeze all clock functions at the same instant."

  @my_app [clock_mock: MyApp.Clock.Mox]
  @params [clock_mock: Acme.Time.Fake, clock_real: Acme.Time.System, freeze_helper: :pin_time!]

  test "reports Erlang system time passthroughs" do
    issues =
      """
      Mox.stub(MyApp.Clock.Mox, :instant, &:erlang.system_time/0)
      Mox.expect(MyApp.Clock.Mox, :instant, &:os.system_time/1)
      Mox.stub(MyApp.Clock.Mox, :instant, fn -> :os.system_time(:second) end)
      Mox.stub(MyApp.Clock.Mox, :instant, &:erlang.system_time(&1))
      Mox.stub(MyApp.Clock.Mox, :instant, fn unit -> unit |> :os.system_time() end)
      """
      |> to_source_file()
      |> run_check(PassthroughClockStub, @my_app)

    assert Enum.map(issues, & &1.line_no) == [1, 2, 3, 4, 5]
  end

  test "allows monotonic time and fixed values" do
    """
    Mox.stub(MyApp.Clock.Mox, :instant, &:erlang.monotonic_time/1)
    Mox.stub(MyApp.Clock.Mox, :instant, fn -> 0 end)
    """
    |> to_source_file()
    |> run_check(PassthroughClockStub, @my_app)
    |> refute_issues()
  end

  test "reports a captured DateTime.utc_now/0" do
    assert [issue] =
             """
             defmodule ClockTest do
               use ExUnit.Case, async: true

               setup do
                 stub(MyApp.Clock.Mox, :utc_now, &DateTime.utc_now/0)
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(PassthroughClockStub, @my_app)

    assert issue.check == PassthroughClockStub
    assert issue.line_no == 5
    assert issue.message == @message
  end

  test "reports Mox.stub and Mox.expect with captured Date.utc_today/0 and NaiveDateTime.utc_now/0" do
    issues =
      """
      defmodule ClockTest do
        use ExUnit.Case, async: true

        test "passthrough" do
          Mox.stub(MyApp.Clock.Mox, :utc_today, &Date.utc_today/0)
          Mox.expect(MyApp.Clock.Mox, :utc_now, &NaiveDateTime.utc_now/0)
        end
      end
      """
      |> to_source_file()
      |> run_check(PassthroughClockStub, @my_app)

    assert [first, second] = Enum.sort_by(issues, & &1.line_no)
    assert first.line_no == 5
    assert second.line_no == 6
  end

  test "reports a fn that only calls the wall clock" do
    issues =
      """
      defmodule ClockTest do
        use ExUnit.Case, async: true

        test "passthrough" do
          stub(MyApp.Clock.Mox, :utc_today, fn -> Date.utc_today() end)
          stub(MyApp.Clock.Mox, :utc_now, fn unit -> DateTime.utc_now(unit) end)
        end
      end
      """
      |> to_source_file()
      |> run_check(PassthroughClockStub, @my_app)

    assert [first, second] = Enum.sort_by(issues, & &1.line_no)
    assert first.line_no == 5
    assert second.line_no == 6
  end

  test "reports the pipe form and an aliased Clock.Mox" do
    issues =
      """
      defmodule ClockTest do
        use ExUnit.Case, async: true

        alias MyApp.Clock

        test "passthrough" do
          Clock.Mox
          |> stub(:utc_today, &Date.utc_today/0)
          |> stub(:utc_now, &DateTime.utc_now/0)
        end
      end
      """
      |> to_source_file()
      |> run_check(PassthroughClockStub, @my_app)

    assert [first, second] = Enum.sort_by(issues, & &1.line_no)
    assert first.line_no == 8
    assert second.line_no == 9
  end

  test "does not report a stub that freezes a fixed instant" do
    """
    defmodule ClockTest do
      use ExUnit.Case, async: true

      test "frozen" do
        now = DateTime.utc_now()
        stub(MyApp.Clock.Mox, :utc_now, fn -> now end)
        stub(MyApp.Clock.Mox, :utc_today, fn -> ~D[2026-01-02] end)
        stub(MyApp.Clock.Mox, :utc_now, fn -> DateTime.add(DateTime.utc_now(), 1, :day) end)
      end
    end
    """
    |> to_source_file()
    |> run_check(PassthroughClockStub, @my_app)
    |> refute_issues()
  end

  test "does not report stub_with the real clock or a passthrough on another mock" do
    """
    defmodule ClockTest do
      use ExUnit.Case, async: true

      test "reset" do
        Mox.stub_with(MyApp.Clock.Mox, MyApp.Clock.Real)
        stub(Other.Mox, :utc_now, &DateTime.utc_now/0)
      end
    end
    """
    |> to_source_file()
    |> run_check(PassthroughClockStub, @my_app)
    |> refute_issues()
  end

  describe "with configured clock modules" do
    test "reports a passthrough on the configured mock" do
      assert [issue] =
               """
               defmodule ClockTest do
                 test "passthrough" do
                   stub(Acme.Time.Fake, :utc_now, &DateTime.utc_now/0)
                 end
               end
               """
               |> to_source_file()
               |> run_check(PassthroughClockStub, @params)

      assert issue.line_no == 3
    end

    test "names the configured modules and helper in the message" do
      assert [issue] =
               """
               defmodule ClockTest do
                 test "passthrough" do
                   stub(Acme.Time.Fake, :utc_now, &DateTime.utc_now/0)
                 end
               end
               """
               |> to_source_file()
               |> run_check(PassthroughClockStub, @params)

      assert issue.message ==
               "This Acme.Time.Fake stub returns the wall clock and freezes nothing. " <>
                 "Use pin_time!/1 to freeze time. To reset, use Mox.stub_with(Acme.Time.Fake, Acme.Time.System)."
    end

    test "does not report a passthrough on the MyApp mock" do
      """
      defmodule ClockTest do
        test "passthrough" do
          stub(MyApp.Clock.Mox, :utc_now, &DateTime.utc_now/0)
        end
      end
      """
      |> to_source_file()
      |> run_check(PassthroughClockStub, @params)
      |> refute_issues()
    end

    test "reports a passthrough on a configured mock written as its bare alias" do
      assert [issue] =
               """
               defmodule ClockTest do
                 alias MyApp.ClockMock

                 test "passthrough" do
                   Mox.stub(ClockMock, :utc_now, &DateTime.utc_now/0)
                 end
               end
               """
               |> to_source_file()
               |> run_check(PassthroughClockStub, clock_mock: MyApp.ClockMock)

      assert issue.line_no == 5
    end
  end
end
