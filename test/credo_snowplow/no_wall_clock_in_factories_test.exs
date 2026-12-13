defmodule CredoSnowplow.NoWallClockInFactoriesTest do
  use Credo.Test.Case

  alias CredoSnowplow.NoWallClockInFactories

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
             |> run_check(NoWallClockInFactories)

    assert issue.check == NoWallClockInFactories
    assert issue.category == :warning
    assert issue.line_no == 3
    assert issue.trigger == "DateTime.utc_now"
    assert issue.message == "DateTime.utc_now in a factory. Read the time through an injectable clock."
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
      |> run_check(NoWallClockInFactories)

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
             |> run_check(NoWallClockInFactories)

    assert issue.trigger == "DateTime.utc_now"
  end

  test "leaves DateTime.now! and Timex to NoWallClockOutsideClock" do
    """
    defmodule MyApp.Factory do
      def post_factory do
        %Post{published_at: DateTime.now!("Europe/Lisbon"), on: Timex.today()}
      end
    end
    """
    |> to_source_file()
    |> run_check(NoWallClockInFactories)
    |> refute_issues()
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
    |> run_check(NoWallClockInFactories)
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
               |> run_check(NoWallClockInFactories, clock_module: Acme.Time)

      assert issue.message == "DateTime.utc_now in a factory. Read the time through Acme.Time."
    end

    test "no longer names the default clock module" do
      assert [issue] =
               """
               defmodule MyApp.Factory do
                 def post_factory, do: %Post{published_at: DateTime.utc_now()}
               end
               """
               |> to_source_file()
               |> run_check(NoWallClockInFactories, clock_module: Acme.Time)

      refute issue.message =~ "MyApp.Clock"
    end
  end
end
