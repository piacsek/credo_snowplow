defmodule CredoSnowplow.PartialClockStubTest do
  use Credo.Test.Case

  alias CredoSnowplow.PartialClockStub
  alias CredoSnowplow.PassthroughClockStub

  @params [clock_mock: Acme.Clock.Mox, clock_callbacks: [instant: 0, instant: 1, day: 0]]

  test "reports one issue listing only missing callbacks for a test body" do
    assert [issue] =
             """
             test "partial" do
               Clock.Mox
               |> Mox.stub(:instant, fn -> @now end)
               |> expect(:day, 2, fn -> @today end)
             end
             """
             |> to_source_file()
             |> run_check(PartialClockStub, @params)

    assert issue.line_no == 3
    assert issue.message =~ "instant/1"
    refute issue.message =~ "instant/0"
    refute issue.message =~ "day/0"
  end

  test "accepts complete clocks, including UTC-only clocks with a single callback" do
    """
    setup do
      Mox.stub(Acme.Clock.Mox, :instant, fn -> @now end)
      stub(Clock.Mox, :instant, fn unit -> convert(@now, unit) end)
      expect(Clock.Mox, :day, &TestTime.day/0)
    end
    """
    |> to_source_file()
    |> run_check(PartialClockStub, @params)
    |> refute_issues()

    "stub(Clock.Mox, :utc_now, fn -> @now end)"
    |> to_source_file()
    |> run_check(PartialClockStub, clock_mock: Acme.Clock.Mox, clock_callbacks: [utc_now: 0])
    |> refute_issues()
  end

  test "stubs from different tests never complete one another" do
    issues =
      """
      test "first" do
        stub(Clock.Mox, :day, fn -> @today end)
      end
      test "second" do
        stub(Clock.Mox, :instant, fn -> @now end)
        stub(Clock.Mox, :instant, fn _ -> @now end)
      end
      """
      |> to_source_file()
      |> run_check(PartialClockStub, @params)

    assert Enum.sort(Enum.map(issues, & &1.line_no)) == [2, 5]
  end

  test "leaves pass-through callbacks to PassthroughClockStub" do
    source = to_source_file("Clock.Mox |> stub(:instant, &DateTime.utc_now/0)")
    refute_issues(run_check(source, PartialClockStub, @params))
    assert [_] = run_check(source, PassthroughClockStub, @params)
  end

  test "does not call a pass-through unset when all callbacks have implementations" do
    source =
      to_source_file("""
      stub(Clock.Mox, :instant, fn -> @now end)
      stub(Clock.Mox, :instant, &DateTime.utc_now(&1))
      stub(Clock.Mox, :day, fn -> @day end)
      """)

    refute_issues(run_check(source, PartialClockStub, @params))
    assert [%{line_no: 2}] = run_check(source, PassthroughClockStub, @params)
  end

  test "ignores other mocks, resets and unrelated callbacks" do
    """
    Mox.stub_with(Clock.Mox, Acme.Real)
    stub(Other.Mox, :instant, fn -> @now end)
    stub(Clock.Mox, :other, fn -> @now end)
    """
    |> to_source_file()
    |> run_check(PartialClockStub, @params)
    |> refute_issues()
  end

  @clock [clock_mock: MyApp.Clock.Mox, clock_callbacks: [utc_now: 0, utc_now: 1, utc_today: 0]]
  @custom [clock_mock: Acme.Time.Fake, clock_callbacks: [utc_now: 0, utc_today: 0]]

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
    |> run_check(PartialClockStub, @clock)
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
    |> run_check(PartialClockStub, @clock)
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
               |> run_check(PartialClockStub, @custom)

      assert issue.line_no == 3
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
      |> run_check(PartialClockStub, @custom)
      |> refute_issues()
    end

    test "does not report a stub on the MyApp mock" do
      """
      defmodule ClockTest do
        test "frozen" do
          stub(MyApp.Clock.Mox, :utc_now, fn -> ~U[2026-01-01 12:00:00Z] end)
        end
      end
      """
      |> to_source_file()
      |> run_check(PartialClockStub, @custom)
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
               |> run_check(PartialClockStub, clock_mock: MyApp.ClockMock, clock_callbacks: [utc_now: 0, utc_today: 0])

      assert issue.line_no == 5
    end
  end

  describe "with the MyApp clock mock" do
    test "does not read a bare Mox as the MyApp mock" do
      """
      defmodule ClockTest do
        test "other" do
          stub(Mox, :utc_now, fn -> ~U[2026-01-01 12:00:00Z] end)
          Mox |> stub(:utc_today, fn -> ~D[2026-01-01] end)
        end
      end
      """
      |> to_source_file()
      |> run_check(PartialClockStub, @clock)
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
      |> run_check(PartialClockStub, @clock)
      |> refute_issues()
    end
  end
end
