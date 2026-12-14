defmodule CredoSnowplow.PostgreSQLClockAfterFreezeTest do
  use Credo.Test.Case, async: true
  alias CredoSnowplow.Helpers.RequiredParams
  alias CredoSnowplow.PostgreSQLClockAfterFreeze

  @options [freeze_helper: :freeze_clock!, repo_modules: [Acme.Repo]]
  test "reports the fragment that compares expiry against the database clock" do
    assert [issue] =
             check("""
             frozen = ~U[2026-01-01 00:00:00Z]
             freeze_clock!(frozen)
             token = insert(:token, expires_at: DateTime.add(frozen, 300, :second))
             active = from t in Token, where: t.id == ^token.id and t.expires_at > fragment("now()")
             assert Repo.exists?(active)
             """)

    assert issue.line_no == 4
    assert issue.message =~ "now()"
  end

  test "recognizes aliased helpers, repos, qualified calls and SQL keywords" do
    assert [a, b, c] =
             check(
               """
               alias Acme.{Repo, ClockHelpers}
               ClockHelpers.freeze_clock!(instant)
               Repo.query!("SELECT pg_catalog.NoW /* time */ ()")
               Ecto.Adapters.SQL.query(Repo, "select CURRENT_TIMESTAMP(3)", [])
               Ecto.Query.API.fragment("CURRENT_DATE")
               """,
               [freeze_helper_module: Acme.ClockHelpers] ++ @options
             )

    assert [a.line_no, b.line_no, c.line_no] == [3, 4, 5]
  end

  test "skips quoted SQL, comments, unrelated functions and bound values" do
    assert [] ==
             check(~S"""
             freeze_clock!(instant)
             now = MyApp.Clock.utc_now()
             active = from t in Token, where: t.expires_at > ^now
             fragment("? > ?", t.expires_at, ^now)
             fragment("'now()' /* CURRENT_DATE */ -- CURRENT_TIMESTAMP")
             Acme.Repo.query!("SELECT \"current_date\", $$now()$$, 'current_timestamp'")
             Acme.Repo.query!("SELECT app.now(), t.current_date, nowish()")
             Acme.Repo.query!("EXPLAIN SELECT now()")
             Acme.Repo.query!("SELECT $1", [now])
             Unrelated.fragment("now()")
             Other.Repo.query!("SELECT now()")
             IO.puts("CURRENT_TIMESTAMP")
             """)
  end

  test "requires an earlier freeze in the same block" do
    assert [] ==
             check("""
             test "one" do
               fragment("now()")
               freeze_clock!(instant)
             end
             test "two" do
               Other.freeze_clock!(instant)
               fragment("CURRENT_DATE")
             end
             """)

    assert [] == check("freeze_clock!(now)\nAcme.Repo.query!(\"SELECT now()\")", freeze_helper: :freeze_clock!)
  end

  test "requires a helper with optional explicit repositories" do
    assert [_] = RequiredParams.errors({PostgreSQLClockAfterFreeze, []})
    assert [_] = RequiredParams.errors({PostgreSQLClockAfterFreeze, [freeze_helper: :freeze, repo_modules: []]})
  end

  defp check(code, options \\ @options), do: code |> to_source_file() |> run_check(PostgreSQLClockAfterFreeze, options)
end
