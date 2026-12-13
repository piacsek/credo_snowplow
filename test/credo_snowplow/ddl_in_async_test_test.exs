defmodule CredoSnowplow.DdlInAsyncTestTest do
  use Credo.Test.Case, async: true

  alias CredoSnowplow.DdlInAsyncTest

  test "reports ALTER TABLE passed to Repo.query! in an async test" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.DataCase, async: true

               test "fails the audit insert" do
                 Repo.query!(
                   "ALTER TABLE public.audit_events ADD CONSTRAINT c CHECK (false) NOT VALID"
                 )
               end
             end
             """
             |> to_source_file()
             |> run_check(DdlInAsyncTest)

    assert issue.check == DdlInAsyncTest
    assert issue.category == :warning
    assert issue.line_no == 5
  end

  test "reports TRUNCATE passed to a fully aliased Repo.query" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.DataCase, async: true

               test "truncate raises" do
                 MyApp.Repo.query("truncate public.notifications", [])
               end
             end
             """
             |> to_source_file()
             |> run_check(DdlInAsyncTest)

    assert issue.check == DdlInAsyncTest
  end

  test "reports an interpolated TRUNCATE with a literal prefix" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.DataCase, async: true

               test "truncate raises" do
                 Repo.query!("TRUNCATE TABLE reporting.\#{@table} CASCADE")
               end
             end
             """
             |> to_source_file()
             |> run_check(DdlInAsyncTest)

    assert issue.check == DdlInAsyncTest
  end

  test "reports a heredoc LOCK TABLE" do
    assert [issue] =
             ~S'''
             defmodule SomeTest do
               use MyApp.DataCase, async: true

               test "locks" do
                 Repo.query!("""
                   LOCK TABLE public.posts IN ACCESS EXCLUSIVE MODE
                 """)
               end
             end
             '''
             |> to_source_file()
             |> run_check(DdlInAsyncTest)

    assert issue.check == DdlInAsyncTest
  end

  test "reports the SQL argument of Ecto.Adapters.SQL.query!" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.DataCase, async: true

               test "creates a trigger" do
                 Ecto.Adapters.SQL.query!(Repo, "CREATE OR REPLACE TRIGGER t BEFORE INSERT ON x", [])
               end
             end
             """
             |> to_source_file()
             |> run_check(DdlInAsyncTest)

    assert issue.check == DdlInAsyncTest
  end

  test "reports every DDL statement in the file" do
    issues =
      """
      defmodule SomeTest do
        use MyApp.DataCase, async: true

        test "drops and reindexes" do
          Repo.query!("DROP INDEX some_index")
          Repo.query!("REINDEX TABLE some_table")
        end
      end
      """
      |> to_source_file()
      |> run_check(DdlInAsyncTest)

    assert [first, second] = Enum.sort_by(issues, & &1.line_no)
    assert first.line_no == 5
    assert second.line_no == 6
  end

  test "does not report DDL in a sync test" do
    """
    defmodule SomeTest do
      use MyApp.DataCase, async: false

      test "truncate raises" do
        Repo.query!("TRUNCATE public.notifications")
      end
    end
    """
    |> to_source_file()
    |> run_check(DdlInAsyncTest)
    |> refute_issues()
  end

  test "does not report SET LOCAL session_replication_role" do
    """
    defmodule SomeTest do
      use MyApp.DataCase, async: true

      test "replica role" do
        Repo.query!("SET LOCAL session_replication_role = replica")
      end
    end
    """
    |> to_source_file()
    |> run_check(DdlInAsyncTest)
    |> refute_issues()
  end

  test "does not report plain reads and writes" do
    """
    defmodule SomeTest do
      use MyApp.DataCase, async: true

      test "reads the catalog" do
        Repo.query!("SELECT tgname FROM pg_trigger WHERE tgrelid = $1::regclass", ["x"])
        Repo.query!("DELETE FROM reporting.events WHERE id = $1", [1])
      end
    end
    """
    |> to_source_file()
    |> run_check(DdlInAsyncTest)
    |> refute_issues()
  end

  test "does not report DDL text that is not a query argument" do
    """
    defmodule SomeTest do
      use MyApp.DataCase, async: true

      test "rejects injection" do
        name = "x'; DROP TABLE users; --"
        assert Regex.match?(~r/TRUNCATE/, "TRUNCATE")
        Repo.query!("SELECT $1", [name])
      end
    end
    """
    |> to_source_file()
    |> run_check(DdlInAsyncTest)
    |> refute_issues()
  end

  test "does not report DDL that is not at the start of the SQL" do
    """
    defmodule SomeTest do
      use MyApp.DataCase, async: true

      test "finds the text" do
        Repo.query!("SELECT 1 WHERE 'ALTER TABLE' = $1", ["x"])
      end
    end
    """
    |> to_source_file()
    |> run_check(DdlInAsyncTest)
    |> refute_issues()
  end

  test "reports DDL passed to a configured repo with a nested name" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.DataCase, async: true

               alias MyApp.Repo.Primary

               test "truncates" do
                 Primary.query!("TRUNCATE posts")
               end
             end
             """
             |> to_source_file()
             |> run_check(DdlInAsyncTest, repo_modules: [MyApp.Repo.Primary])

    assert issue.line_no == 7
  end

  test "reports DDL passed to a fully written repo with default params" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.DataCase, async: true

               test "truncates" do
                 Acme.Repo.query!("TRUNCATE users")
               end
             end
             """
             |> to_source_file()
             |> run_check(DdlInAsyncTest)

    assert issue.line_no == 5
  end

  test "reports DDL passed to a repo nested under __MODULE__ with default params" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.DataCase, async: true

               test "truncates" do
                 __MODULE__.Repo.query!("TRUNCATE users")
               end
             end
             """
             |> to_source_file()
             |> run_check(DdlInAsyncTest)

    assert issue.line_no == 5
  end

  test "does not report a repo outside the configured repo_modules" do
    """
    defmodule SomeTest do
      use MyApp.DataCase, async: true

      test "truncates" do
        Other.Repo.query!("TRUNCATE users")
      end
    end
    """
    |> to_source_file()
    |> run_check(DdlInAsyncTest, repo_modules: [Acme.Repo])
    |> refute_issues()
  end
end
