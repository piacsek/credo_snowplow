defmodule CredoSnowplow.TodayHelperUsesClockTest do
  use Credo.Test.Case

  alias CredoSnowplow.TodayHelperUsesClock

  test "reports DateTime.utc_now/0 inside a today/1 helper" do
    assert [issue] =
             """
             defmodule Settings do
               def today(account_id), do: local_date(account_id, DateTime.utc_now())
             end
             """
             |> to_source_file()
             |> run_check(TodayHelperUsesClock)

    assert issue.check == TodayHelperUsesClock
    assert issue.category == :warning
    assert issue.line_no == 2
    assert issue.message == "The today helper today/1 reads the wall clock. Read an injectable clock instead."
  end

  test "reports Date.utc_today/0 inside a private local_today helper with a guard" do
    assert [issue] =
             """
             defmodule Worker do
               defp local_today(%{timezone: zone}) when is_binary(zone) do
                 zone
                 |> then(fn _ -> Date.utc_today() end)
               end
             end
             """
             |> to_source_file()
             |> run_check(TodayHelperUsesClock)

    assert issue.check == TodayHelperUsesClock
    assert issue.line_no == 4
  end

  test "reports a piped DateTime.utc_now/0 inside today_in/1" do
    assert [issue] =
             """
             defmodule Reports do
               defp today_in(zone), do: DateTime.utc_now() |> DateTime.shift_zone!(zone) |> DateTime.to_date()
             end
             """
             |> to_source_file()
             |> run_check(TodayHelperUsesClock)

    assert issue.check == TodayHelperUsesClock
  end

  test "reports DateTime.now!/1 inside a local_date helper" do
    assert [issue] =
             """
             defmodule Dates do
               def local_date(zone), do: DateTime.to_date(DateTime.now!(zone))
             end
             """
             |> to_source_file()
             |> run_check(TodayHelperUsesClock)

    assert issue.check == TodayHelperUsesClock
  end

  test "reports a helper whose name contains today" do
    assert [issue] =
             """
             defmodule Summary do
               defp lisbon_today, do: "Europe/Lisbon" |> DateTime.now!() |> DateTime.to_date()
             end
             """
             |> to_source_file()
             |> run_check(TodayHelperUsesClock)

    assert issue.check == TodayHelperUsesClock
    assert issue.line_no == 2
  end

  test "reports a helper whose name starts with today" do
    assert [issue] =
             """
             defmodule Posts do
               defp today_for(zone) do
                 {:ok, local} = DateTime.shift_zone(DateTime.utc_now(), zone)
                 DateTime.to_date(local)
               end
             end
             """
             |> to_source_file()
             |> run_check(TodayHelperUsesClock)

    assert issue.check == TodayHelperUsesClock
    assert issue.line_no == 3
  end

  test "reports a wall clock default argument in a today helper head" do
    assert [issue] =
             """
             defmodule Billing do
               def account_today(account, now \\\\ DateTime.utc_now()) do
                 local_date(now, account.timezone)
               end
             end
             """
             |> to_source_file()
             |> run_check(TodayHelperUsesClock)

    assert issue.check == TodayHelperUsesClock
    assert issue.line_no == 2
  end

  test "reports a wall clock default argument in a bodyless today helper head" do
    assert [issue] =
             """
             defmodule Settings do
               def today(account_id, now \\\\ DateTime.utc_now())
               def today(nil, now), do: DateTime.to_date(now)
               def today(id, now), do: local_date(id, now)
             end
             """
             |> to_source_file()
             |> run_check(TodayHelperUsesClock)

    assert issue.check == TodayHelperUsesClock
    assert issue.line_no == 2
  end

  test "does not report a bodyless today helper head that defaults to the clock module" do
    """
    defmodule Settings do
      def today(account_id, now \\\\ MyApp.Clock.utc_now())
      def today(nil, now), do: DateTime.to_date(now)
      def today(id, now), do: local_date(id, now)
    end
    """
    |> to_source_file()
    |> run_check(TodayHelperUsesClock)
    |> refute_issues()
  end

  test "does not report a today predicate" do
    """
    defmodule Dates do
      def today?(date), do: date == Date.utc_today()
    end
    """
    |> to_source_file()
    |> run_check(TodayHelperUsesClock)
    |> refute_issues()
  end

  test "reports each wall clock call in a helper" do
    issues =
      """
      defmodule Worker do
        defp today(%{"today" => iso}) when is_binary(iso), do: Date.from_iso8601!(iso)
        defp today(_args), do: Date.utc_today()
        defp today(:now), do: DateTime.to_date(DateTime.utc_now())
      end
      """
      |> to_source_file()
      |> run_check(TodayHelperUsesClock)

    assert [first, second] = Enum.sort_by(issues, & &1.line_no)
    assert first.line_no == 3
    assert second.line_no == 4
  end

  test "does not report a today helper that reads the clock module" do
    """
    defmodule Settings do
      def today(account_id), do: local_date(account_id, MyApp.Clock.utc_now())
      def local_today, do: MyApp.Clock.utc_today()
    end
    """
    |> to_source_file()
    |> run_check(TodayHelperUsesClock)
    |> refute_issues()
  end

  test "does not report wall clock calls outside today helpers" do
    """
    defmodule Audit do
      def stamp(entry), do: Map.put(entry, :at, DateTime.utc_now())
      def current_year, do: Date.utc_today().year
    end
    """
    |> to_source_file()
    |> run_check(TodayHelperUsesClock)
    |> refute_issues()
  end

  test "does not report a local_date helper that converts a given instant" do
    """
    defmodule Dates do
      defp local_date(%DateTime{} = at, zone), do: at |> DateTime.shift_zone!(zone) |> DateTime.to_date()
    end
    """
    |> to_source_file()
    |> run_check(TodayHelperUsesClock)
    |> refute_issues()
  end

  describe "with a configured clock module" do
    test "names the configured clock module in the message" do
      assert [issue] =
               """
               defmodule Settings do
                 def today, do: Date.utc_today()
               end
               """
               |> to_source_file()
               |> run_check(TodayHelperUsesClock, clock_module: Acme.Time)

      assert issue.message == "The today helper today/0 reads the wall clock. Read Acme.Time instead."
    end

    test "no longer names the default clock module" do
      assert [issue] =
               """
               defmodule Settings do
                 def today, do: Date.utc_today()
               end
               """
               |> to_source_file()
               |> run_check(TodayHelperUsesClock, clock_module: Acme.Time)

      refute issue.message =~ "MyApp.Clock"
    end
  end
end
