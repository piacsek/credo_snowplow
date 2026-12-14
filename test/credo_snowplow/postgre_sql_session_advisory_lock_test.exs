defmodule CredoSnowplow.PostgreSQLSessionAdvisoryLockTest do
  use Credo.Test.Case, async: true

  alias CredoSnowplow.PostgreSQLSessionAdvisoryLock

  test "reports each session lock variant, including parameterized keys" do
    for name <- ~w(pg_advisory_lock pg_try_advisory_lock pg_advisory_lock_shared pg_try_advisory_lock_shared) do
      assert [issue] =
               check("""
               defmodule BillingTest do
                 use Acme.DataCase, async: true
                 alias Acme.Repo
                 test "acquire" do
                   Repo.query!("SELECT pg_catalog.#{name}($1)", [key])
                 end
               end
               """)

      assert issue.line_no == 5
      assert issue.message =~ name
      assert issue.message =~ "acquiring session"
    end
  end

  test "reports a lock in a synchronous test because the connection can be reused" do
    assert [issue] =
             check("""
             defmodule BillingTest do
               use Acme.DataCase, async: false
               test "acquire", do: Acme.Repo.query("SELECT PG_ADVISORY_LOCK (42)")
             end
             """)

    assert issue.line_no == 3
  end

  test "excludes transaction locks, release calls and unrelated names" do
    check("""
    Acme.Repo.query!("SELECT pg_advisory_xact_lock(1), pg_try_advisory_xact_lock_shared(2)")
    Acme.Repo.query!("SELECT pg_advisory_unlock(1), pg_advisory_unlock_all()")
    Acme.Repo.query!("SELECT my_pg_advisory_lock(1), pg_advisory_lock_count(1)")
    Acme.Repo.query!("SELECT 'pg_advisory_lock(1)'")
    """)
    |> refute_issues()
  end

  test "matches configured repo aliases and the Ecto adapter at each call site" do
    assert [first, second] =
             check("""
             alias Ecto.Adapters.SQL, as: DB
             alias Acme.Repo, as: Store
             DB.query!(Store, "SELECT pg_advisory_lock(1)")
             Store |> DB.query("SELECT pg_try_advisory_lock(2)")
             alias Other.Repo, as: Store
             DB.query!(Store, "SELECT pg_advisory_lock(1)")
             Store.query!("SELECT pg_advisory_lock(1)")
             """)

    assert [first.line_no, second.line_no] == [3, 4]
  end

  defp check(source) do
    source |> to_source_file() |> run_check(PostgreSQLSessionAdvisoryLock, repo_modules: [Acme.Repo])
  end
end
