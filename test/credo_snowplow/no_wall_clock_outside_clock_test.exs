defmodule CredoSnowplow.NoWallClockOutsideClockTest do
  use Credo.Test.Case

  alias CredoSnowplow.NoWallClockOutsideClock

  test "it should report DateTime.now!/1 with a time zone" do
    assert [issue] =
             """
             defmodule Sample do
               def today(tz) do
                 DateTime.to_date(DateTime.now!(tz))
               end
             end
             """
             |> to_source_file()
             |> run_check(NoWallClockOutsideClock)

    assert issue.check == NoWallClockOutsideClock
    assert issue.category == :warning
    assert issue.line_no == 3
    assert issue.trigger == "DateTime.now!"
  end

  test "it should name the default clock module in the message" do
    assert [issue] =
             """
             defmodule Sample do
               def now(tz), do: DateTime.now!(tz)
             end
             """
             |> to_source_file()
             |> run_check(NoWallClockOutsideClock)

    assert issue.message ==
             "Read the zoned wall clock with MyApp.Clock.now!/1 or MyApp.Clock.today/1, not DateTime.now!."
  end

  test "it should name the configured clock module in the message" do
    assert [issue] =
             """
             defmodule Sample do
               def now(tz), do: DateTime.now!(tz)
             end
             """
             |> to_source_file()
             |> run_check(NoWallClockOutsideClock, clock_module: Acme.Time)

    assert issue.message == "Read the zoned wall clock with Acme.Time.now!/1 or Acme.Time.today/1, not DateTime.now!."
  end

  test "it should report DateTime.now/2 with a time zone database" do
    assert [%Credo.Issue{trigger: "DateTime.now"}] =
             """
             defmodule Sample do
               def now(tz) do
                 DateTime.now(tz, Tzdata.TimeZoneDatabase)
               end
             end
             """
             |> to_source_file()
             |> run_check(NoWallClockOutsideClock)
  end

  test "it should report a piped DateTime.now! call" do
    assert [%Credo.Issue{trigger: "DateTime.now!"}] =
             """
             defmodule Sample do
               def today(tz) do
                 tz |> DateTime.now!() |> DateTime.to_date()
               end
             end
             """
             |> to_source_file()
             |> run_check(NoWallClockOutsideClock)
  end

  test "it should report Calendar.DateTime.now!" do
    assert [%Credo.Issue{trigger: "Calendar.DateTime.now!"}] =
             """
             defmodule Sample do
               def now(tz) do
                 tz |> Calendar.DateTime.now!()
               end
             end
             """
             |> to_source_file()
             |> run_check(NoWallClockOutsideClock)
  end

  test "it should report Timex.now with and without a time zone" do
    assert [first, second] =
             """
             defmodule Sample do
               def now(tz) do
                 {Timex.now(), Timex.now(tz)}
               end
             end
             """
             |> to_source_file()
             |> run_check(NoWallClockOutsideClock)

    assert first.trigger == "Timex.now"
    assert second.trigger == "Timex.now"
  end

  test "it should report Timex.today" do
    assert [%Credo.Issue{trigger: "Timex.today"}] =
             """
             defmodule Sample do
               def today do
                 Timex.today()
               end
             end
             """
             |> to_source_file()
             |> run_check(NoWallClockOutsideClock)
  end

  test "it should report a captured DateTime.now!/1" do
    assert [%Credo.Issue{trigger: "DateTime.now!"}] =
             """
             defmodule Sample do
               def nows(zones) do
                 Enum.map(zones, &DateTime.now!/1)
               end
             end
             """
             |> to_source_file()
             |> run_check(NoWallClockOutsideClock)
  end

  test "it should NOT report clock module calls" do
    """
    defmodule Sample do
      def today(tz) do
        {MyApp.Clock.now!(tz), MyApp.Clock.today(tz), MyApp.Clock.utc_now()}
      end
    end
    """
    |> to_source_file()
    |> run_check(NoWallClockOutsideClock)
    |> refute_issues()
  end

  test "it should NOT report DateTime functions that do not read the clock" do
    """
    defmodule Sample do
      def local(dt, tz) do
        dt |> DateTime.shift_zone!(tz) |> DateTime.to_date()
      end
    end
    """
    |> to_source_file()
    |> run_check(NoWallClockOutsideClock)
    |> refute_issues()
  end

  test "it should NOT report a local function named now" do
    """
    defmodule Sample do
      def run do
        now("Etc/UTC")
      end

      defp now(tz) do
        tz
      end
    end
    """
    |> to_source_file()
    |> run_check(NoWallClockOutsideClock)
    |> refute_issues()
  end
end
