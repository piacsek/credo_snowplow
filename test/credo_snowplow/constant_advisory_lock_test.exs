defmodule CredoSnowplow.ConstantAdvisoryLockTest do
  use Credo.Test.Case, async: true

  alias CredoSnowplow.ConstantAdvisoryLock

  test "reports a literal integer key" do
    assert [issue] =
             """
             defmodule SomeContext do
               def sync do
                 Repo.transaction(fn ->
                   Repo.query!("SELECT pg_advisory_xact_lock($1)", [4_815_162])
                 end)
               end
             end
             """
             |> to_source_file()
             |> run_check(ConstantAdvisoryLock)

    assert issue.check == ConstantAdvisoryLock
    assert issue.category == :warning
    assert issue.line_no == 4
  end

  test "reports a literal string key hashed in SQL" do
    assert [issue] =
             """
             defmodule SomeContext do
               def approve do
                 Repo.query!("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", [
                   "global_limit"
                 ])
               end
             end
             """
             |> to_source_file()
             |> run_check(ConstantAdvisoryLock)

    assert issue.check == ConstantAdvisoryLock
  end

  test "reports an inline hashtextextended literal with no params" do
    assert [issue] =
             """
             defmodule SomeContext do
               def stage do
                 Repo.query!("SELECT pg_advisory_xact_lock(hashtextextended('some.rollout', 0))")
               end
             end
             """
             |> to_source_file()
             |> run_check(ConstantAdvisoryLock)

    assert issue.check == ConstantAdvisoryLock
  end

  test "reports a constant key through a repo variable" do
    assert [issue] =
             """
             defmodule SomeContext do
               def publish(repo) do
                 repo.query!("SELECT pg_advisory_xact_lock(42)")
               end
             end
             """
             |> to_source_file()
             |> run_check(ConstantAdvisoryLock)

    assert issue.check == ConstantAdvisoryLock
  end

  test "does not report a key derived from the entity" do
    """
    defmodule SomeContext do
      def publish(repo, account_id) do
        repo.query!("SELECT pg_advisory_xact_lock(hashtext($1))", ["account_posts:" <> account_id])
        Repo.query!("SELECT pg_advisory_xact_lock($1)", [account_id])
      end
    end
    """
    |> to_source_file()
    |> run_check(ConstantAdvisoryLock)
    |> refute_issues()
  end

  test "does not report an inline namespace paired with an entity param" do
    """
    defmodule SomeContext do
      def link_all(user_id) do
        Repo.query!("SELECT pg_advisory_xact_lock(hashtext('user_links'), $1::int)", [user_id])
      end
    end
    """
    |> to_source_file()
    |> run_check(ConstantAdvisoryLock)
    |> refute_issues()
  end

  test "does not report a query without an advisory lock" do
    """
    defmodule SomeContext do
      def count do
        Repo.query!("SELECT count(*) FROM posts WHERE id = $1", [1])
      end
    end
    """
    |> to_source_file()
    |> run_check(ConstantAdvisoryLock)
    |> refute_issues()
  end

  test "reports a constant key passed to a configured repo aliased with as:" do
    assert [issue] =
             """
             defmodule SomeContext do
               alias MyApp.Repo.Primary, as: DB

               def sync do
                 DB.query!("SELECT pg_advisory_xact_lock(42)")
               end
             end
             """
             |> to_source_file()
             |> run_check(ConstantAdvisoryLock, repo_modules: [MyApp.Repo.Primary])

    assert issue.line_no == 5
  end

  test "reports a constant key passed to a fully written repo with default params" do
    assert [issue] =
             """
             defmodule SomeContext do
               def sync do
                 Acme.Repo.query!("SELECT pg_advisory_xact_lock(1)")
               end
             end
             """
             |> to_source_file()
             |> run_check(ConstantAdvisoryLock)

    assert issue.line_no == 3
  end
end
