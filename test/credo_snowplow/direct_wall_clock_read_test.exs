defmodule CredoSnowplow.DirectWallClockReadTest do
  use Credo.Test.Case

  alias CredoSnowplow.DirectWallClockRead

  test "checks inline HEEx expressions at their original lines" do
    issues =
      ~S'''
      def today(assigns) do
        ~H"""
        <time datetime={DateTime.to_iso8601(DateTime.utc_now())}>
          {Date.to_iso8601(Date.utc_today())}
          <%= if Timex.today() do %>
            <%= :os.system_time() %>
          <% end %>
        </time>
        """
      end
      def now(assigns), do: ~H"{System.system_time()}"
      '''
      |> to_source_file()
      |> run_check(DirectWallClockRead, clock_module: MyApp.Clock)

    assert Enum.map(issues, &{&1.line_no, &1.trigger}) == [
             {3, "DateTime.utc_now"},
             {4, "Date.utc_today"},
             {5, "Timex.today"},
             {6, ":os.system_time"},
             {11, "System.system_time"}
           ]

    assert Enum.all?(issues, &String.contains?(&1.message, "MyApp.Clock"))
  end

  test "ignores HEEx text, comments, strings and the application clock" do
    ~S'''
    ~H"""
    <code title="{Timex.now()}">Date.utc_today()</code>
    <pre phx-no-curly-interpolation>{DateTime.utc_now()}</pre>
    <script>if (ok) {Date.utc_today()}</script>
    <style>.example {Timex.today()}</style>
    <!-- {System.os_time()} -->
    <%!-- {DateTime.utc_now()} <%= Timex.today() %> --%>
    {"Date.utc_today()"} <%= "DateTime.utc_now()" %>
    {MyApp.Clock.utc_now()}
    """
    '''
    |> to_source_file()
    |> run_check(DirectWallClockRead, clock_module: MyApp.Clock)
    |> refute_issues()
  end

  test "keeps nested expressions and multiple reads on one line in a standalone file" do
    source =
      Credo.SourceFile.parse(
        """
        <.card data={%{
          label: "}", clock: &Date.utc_today/0
        }}>
          {DateTime.utc_now()} {DateTime.utc_now()}
        </.card>
        """,
        "lib/card.html.heex"
      )

    issues = DirectWallClockRead.run(source)

    assert Enum.map(issues, &{&1.line_no, &1.trigger}) == [
             {2, "Date.utc_today"},
             {4, "DateTime.utc_now"},
             {4, "DateTime.utc_now"}
           ]

    assert Enum.all?(issues, &(&1.filename == "lib/card.html.heex"))
  end

  test "reports Erlang system time calls and captures with their module names" do
    issues =
      """
      :erlang.system_time()
      :erlang.system_time(:second)
      :os.system_time()
      :millisecond |> :os.system_time()
      &:erlang.system_time/1
      &:os.system_time/0
      """
      |> to_source_file()
      |> run_check(DirectWallClockRead)

    assert Enum.map(issues, &{&1.line_no, &1.trigger}) == [
             {1, ":erlang.system_time"},
             {2, ":erlang.system_time"},
             {3, ":os.system_time"},
             {4, ":os.system_time"},
             {5, ":erlang.system_time"},
             {6, ":os.system_time"}
           ]
  end

  test "allows elapsed-time measurements and unrelated system_time functions" do
    """
    :erlang.monotonic_time(:millisecond)
    &:erlang.monotonic_time/0
    System.monotonic_time()
    :other.system_time()
    MyApp.Clock.system_time(:second)
    """
    |> to_source_file()
    |> run_check(DirectWallClockRead)
    |> refute_issues()
  end

  test "covers UTC, local and zoned reads independently of helper names" do
    issues =
      ~S"""
      def business_date(at \\ Date.utc_today()), do: at
      def today?(), do: DateTime.utc_now()
      def local_date(zone), do: DateTime.now!(zone)
      def factory(), do: NaiveDateTime.local_now()
      """
      |> to_source_file()
      |> run_check(DirectWallClockRead)

    assert Enum.sort(Enum.map(issues, & &1.line_no)) == [1, 2, 3, 4]
  end

  test "reports DateTime.utc_now in a factory" do
    assert [issue] =
             """
             defmodule MyApp.Factory do
               def post_factory do
                 %Post{published_at: DateTime.utc_now()}
               end
             end
             """
             |> to_source_file()
             |> run_check(DirectWallClockRead)

    assert issue.check == DirectWallClockRead
    assert issue.category == :warning
    assert issue.line_no == 3
    assert issue.trigger == "DateTime.utc_now"
    assert issue.message == "DateTime.utc_now reads the wall clock. Read the time through an injectable clock."
  end

  test "reports every wall-clock read it knows" do
    issues =
      """
      defmodule MyApp.Factory do
        def a_factory, do: %A{on: Date.utc_today()}
        def b_factory, do: %B{at: NaiveDateTime.utc_now()}
        def c_factory, do: %C{at: System.system_time(:second)}
        def d_factory, do: %D{at: System.os_time()}
      end
      """
      |> to_source_file()
      |> run_check(DirectWallClockRead)

    assert [first, second, third, fourth] = Enum.sort_by(issues, & &1.line_no)
    assert first.trigger == "Date.utc_today"
    assert second.trigger == "NaiveDateTime.utc_now"
    assert third.trigger == "System.system_time"
    assert fourth.trigger == "System.os_time"
  end

  test "reports the piped form" do
    assert [issue] =
             """
             defmodule MyApp.Factory do
               def post_factory do
                 %Post{published_at: :microsecond |> DateTime.utc_now()}
               end
             end
             """
             |> to_source_file()
             |> run_check(DirectWallClockRead)

    assert issue.trigger == "DateTime.utc_now"
  end

  test "does not report reads through the clock module or fixed instants" do
    """
    defmodule MyApp.Factory do
      def post_factory do
        %Post{published_at: MyApp.Clock.utc_now(), created_at: ~U[2026-01-01 00:00:00Z]}
      end
    end
    """
    |> to_source_file()
    |> run_check(DirectWallClockRead)
    |> refute_issues()
  end

  describe "with a configured clock module" do
    test "names the configured clock module in the message" do
      assert [issue] =
               """
               defmodule MyApp.Factory do
                 def post_factory, do: %Post{published_at: DateTime.utc_now()}
               end
               """
               |> to_source_file()
               |> run_check(DirectWallClockRead, clock_module: Acme.Time)

      assert issue.message == "DateTime.utc_now reads the wall clock. Read the time through Acme.Time."
    end

    test "no longer names the default clock module" do
      assert [issue] =
               """
               defmodule MyApp.Factory do
                 def post_factory, do: %Post{published_at: DateTime.utc_now()}
               end
               """
               |> to_source_file()
               |> run_check(DirectWallClockRead, clock_module: Acme.Time)

      refute issue.message =~ "MyApp.Clock"
    end
  end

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
             |> run_check(DirectWallClockRead)

    assert issue.check == DirectWallClockRead
    assert issue.category == :warning
    assert issue.line_no == 3
    assert issue.trigger == "DateTime.now!"
  end

  test "it should suggest an injectable clock when none is configured" do
    assert [issue] =
             """
             defmodule Sample do
               def now(tz), do: DateTime.now!(tz)
             end
             """
             |> to_source_file()
             |> run_check(DirectWallClockRead)

    assert issue.message ==
             "DateTime.now! reads the wall clock. Read the time through an injectable clock."
  end

  test "it should support a UTC-only clock without assuming zoned functions" do
    assert [issue] =
             """
             defmodule Sample do
               def now(tz), do: DateTime.now!(tz)
             end
             """
             |> to_source_file()
             |> run_check(DirectWallClockRead, clock_module: Acme.Time)

    assert issue.message == "DateTime.now! reads the wall clock. Read the time through Acme.Time."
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
             |> run_check(DirectWallClockRead)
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
             |> run_check(DirectWallClockRead)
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
             |> run_check(DirectWallClockRead)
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
             |> run_check(DirectWallClockRead)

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
             |> run_check(DirectWallClockRead)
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
             |> run_check(DirectWallClockRead)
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
    |> run_check(DirectWallClockRead)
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
    |> run_check(DirectWallClockRead)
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
    |> run_check(DirectWallClockRead)
    |> refute_issues()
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
             |> run_check(DirectWallClockRead)

    assert issue.check == DirectWallClockRead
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
             |> run_check(DirectWallClockRead)

    assert issue.check == DirectWallClockRead
  end

  test "reports DateTime.now!/1 inside a local_date helper" do
    assert [issue] =
             """
             defmodule Dates do
               def local_date(zone), do: DateTime.to_date(DateTime.now!(zone))
             end
             """
             |> to_source_file()
             |> run_check(DirectWallClockRead)

    assert issue.check == DirectWallClockRead
  end

  test "reports a helper whose name contains today" do
    assert [issue] =
             """
             defmodule Summary do
               defp lisbon_today, do: "Europe/Lisbon" |> DateTime.now!() |> DateTime.to_date()
             end
             """
             |> to_source_file()
             |> run_check(DirectWallClockRead)

    assert issue.check == DirectWallClockRead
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
             |> run_check(DirectWallClockRead)

    assert issue.check == DirectWallClockRead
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
             |> run_check(DirectWallClockRead)

    assert issue.check == DirectWallClockRead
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
             |> run_check(DirectWallClockRead)

    assert issue.check == DirectWallClockRead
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
    |> run_check(DirectWallClockRead)
    |> refute_issues()
  end
end
