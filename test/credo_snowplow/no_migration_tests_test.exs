defmodule CredoSnowplow.NoMigrationTestsTest do
  use Credo.Test.Case

  alias CredoSnowplow.NoMigrationTests

  @params [repo_modules: [MyApp.ArchiveRepo], migration_paths: ["repo_archive/migrations"]]

  test "it reports a test that runs a migration through Ecto.Migrator" do
    assert [issue] =
             """
             defmodule MyMigrationTest do
               use MyApp.DataCase, async: false

               test "up" do
                 Ecto.Migrator.up(Repo, 1, Migration, log: false)
               end
             end
             """
             |> to_source_file()
             |> run_check(NoMigrationTests)

    assert issue.check == NoMigrationTests
    assert issue.category == :warning
    assert issue.line_no == 5
    assert issue.message =~ "Do not test migrations"
  end

  test "it reports a test that runs a migration through Ecto.Migration.Runner" do
    assert [%Credo.Issue{check: NoMigrationTests}] =
             """
             defmodule MyMigrationTest do
               use MyApp.DataCase, async: false

               test "up" do
                 Ecto.Migration.Runner.run(Repo, [], 1, Migration, :forward, :up, :up, log: false)
               end
             end
             """
             |> to_source_file()
             |> run_check(NoMigrationTests)
  end

  test "it reports a reference to a migration module" do
    assert [issue] =
             """
             defmodule MyMigrationTest do
               alias MyApp.Repo.Migrations.AddThing, as: Migration
             end
             """
             |> to_source_file()
             |> run_check(NoMigrationTests)

    assert issue.check == NoMigrationTests
    assert issue.line_no == 2
  end

  test "it reports a reference to a migration module of a custom repo" do
    assert [%Credo.Issue{check: NoMigrationTests}] =
             """
             defmodule MyMigrationTest do
               test "sql" do
                 MyApp.ArchiveRepo.Migrations.AddThing.up()
               end
             end
             """
             |> to_source_file()
             |> run_check(NoMigrationTests, @params)
  end

  test "it does not report a migration module of the default repo when custom repos are given" do
    """
    defmodule MyMigrationTest do
      test "sql" do
        MyApp.Repo.Migrations.AddThing.up()
      end
    end
    """
    |> to_source_file()
    |> run_check(NoMigrationTests, @params)
    |> refute_issues()
  end

  test "it reports a migration module reached through an aliased Repo" do
    assert [%Credo.Issue{check: NoMigrationTests}] =
             """
             defmodule MyMigrationTest do
               alias MyApp.Repo

               test "sql" do
                 Repo.query!(Repo.Migrations.AddThing.sql())
               end
             end
             """
             |> to_source_file()
             |> run_check(NoMigrationTests)
  end

  test "it reports a test that loads a file from priv/repo/migrations" do
    assert [issue] =
             """
             Code.require_file(
               "../../priv/repo/migrations/20260101000000_add_thing.exs",
               __DIR__
             )
             """
             |> to_source_file()
             |> run_check(NoMigrationTests)

    assert issue.check == NoMigrationTests
    assert issue.line_no == 2
  end

  test "it reports a test that reads a file from a custom migrations path" do
    assert [%Credo.Issue{check: NoMigrationTests}] =
             """
             defmodule MyMigrationTest do
               @path Application.app_dir(:my_app, "priv/repo_archive/migrations/1_add_thing.exs")
             end
             """
             |> to_source_file()
             |> run_check(NoMigrationTests, @params)
  end

  test "it does not report the default migrations path when custom paths are given" do
    """
    defmodule MyMigrationTest do
      @path Application.app_dir(:my_app, "priv/repo/migrations/1_add_thing.exs")
    end
    """
    |> to_source_file()
    |> run_check(NoMigrationTests, @params)
    |> refute_issues()
  end

  test "it reports a migrations path built from parts" do
    assert [%Credo.Issue{check: NoMigrationTests}] =
             """
             defmodule MyMigrationTest do
               @path Path.join(["priv", "repo", "migrations", "1_add_thing.exs"])
             end
             """
             |> to_source_file()
             |> run_check(NoMigrationTests)
  end

  test "it reports a migrations path inside an interpolated string" do
    assert [issue] =
             ~S"""
             defmodule MyMigrationTest do
               @path "#{File.cwd!()}/priv/repo/migrations/1_add_thing.exs"
             end
             """
             |> to_source_file()
             |> run_check(NoMigrationTests)

    assert issue.check == NoMigrationTests
    assert issue.line_no == 2
  end

  test "it reports a migrations path inside a string sigil" do
    assert [issue] =
             """
             defmodule MyMigrationTest do
               @path ~s(priv/repo/migrations/1_add_thing.exs)
             end
             """
             |> to_source_file()
             |> run_check(NoMigrationTests)

    assert issue.check == NoMigrationTests
    assert issue.line_no == 2
  end

  test "it reports a migrations path inside a charlist sigil" do
    assert [issue] =
             """
             defmodule MyMigrationTest do
               @path ~c"priv/repo/migrations/1_add_thing.exs"
             end
             """
             |> to_source_file()
             |> run_check(NoMigrationTests)

    assert issue.check == NoMigrationTests
    assert issue.line_no == 2
  end

  test "it reports a migration module aliased through a multi-alias" do
    assert [issue] =
             """
             defmodule MyMigrationTest do
               alias MyApp.Repo.{Migrations}
             end
             """
             |> to_source_file()
             |> run_check(NoMigrationTests)

    assert issue.check == NoMigrationTests
    assert issue.line_no == 2
  end

  test "it does not report a multi-alias of unrelated Repo modules" do
    """
    defmodule MyTest do
      alias MyApp.Repo.{Helpers, Queries}
    end
    """
    |> to_source_file()
    |> run_check(NoMigrationTests)
    |> refute_issues()
  end

  test "it reports a test file in a migrations folder even when it only checks the schema" do
    assert [issue] =
             """
             defmodule MyApp.Migrations.AddAppendOnlyTriggerTest do
               use MyApp.DataCase, async: true

               test "rejects updates" do
                 assert_raise Postgrex.Error, fn -> Repo.query!("UPDATE audit SET a = 1") end
               end
             end
             """
             |> to_source_file("test/my_app/migrations/add_append_only_trigger_test.exs")
             |> run_check(NoMigrationTests)

    assert issue.check == NoMigrationTests
    assert issue.line_no == 1
    assert issue.message =~ "Do not test migrations"
  end

  test "it does not report a file whose folder only contains the word" do
    """
    defmodule MyApp.Users.ImportMigrationTest do
      test "fields" do
        assert true
      end
    end
    """
    |> to_source_file("test/my_app/services/import_migrations_helpers/import_migration_test.exs")
    |> run_check(NoMigrationTests)
    |> refute_issues()
  end

  test "it reports each reference" do
    issues =
      """
      Code.require_file("../../priv/repo/migrations/1_add_thing.exs", __DIR__)

      defmodule MyMigrationTest do
        test "up" do
          Ecto.Migrator.up(Repo, 1, MyApp.Repo.Migrations.AddThing, log: false)
        end
      end
      """
      |> to_source_file()
      |> run_check(NoMigrationTests)

    assert length(issues) == 3
  end

  test "it does not report a test of the behavior a migration enables" do
    """
    defmodule SearchTriggersTest do
      use MyApp.DataCase, async: true

      describe "MyApp.Repo.Migrations.AddTriggers triggers queue jobs" do
        test "inserting a post enqueues a job" do
          assert Repo.insert!(%Post{})
        end
      end
    end
    """
    |> to_source_file()
    |> run_check(NoMigrationTests)
    |> refute_issues()
  end

  test "it does not report a Repo or a module that only shares the word" do
    """
    defmodule MyApp.Legacy.DataMigrationSummaryTest do
      alias MyApp.Repo
      alias MyApp.Legacy.DataMigrationSummary
      alias MyApp.Users.ImportMigration

      test "fields" do
        assert Repo.all(DataMigrationSummary)
        assert Path.join(["priv", "repo", "data", "data.csv"])
      end
    end
    """
    |> to_source_file()
    |> run_check(NoMigrationTests)
    |> refute_issues()
  end

  test "it reports a migration module of a repo aliased with as:" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.DataCase

               alias MyApp.Repo, as: DB

               test "up" do
                 DB.Migrations.AddThing.up()
               end
             end
             """
             |> to_source_file()
             |> run_check(NoMigrationTests)

    assert issue.line_no == 7
  end

  test "it reports a migration module of a fully written repo with default params" do
    assert [issue] =
             """
             defmodule SomeTest do
               test "up" do
                 Acme.Repo.Migrations.AddThing.up()
               end
             end
             """
             |> to_source_file()
             |> run_check(NoMigrationTests)

    assert issue.line_no == 3
  end

  test "it reports an alias of a migration module of a fully written repo with default params" do
    assert [issue] =
             """
             defmodule SomeTest do
               alias Acme.Repo.Migrations.AddThing
             end
             """
             |> to_source_file()
             |> run_check(NoMigrationTests)

    assert issue.line_no == 2
  end

  test "it reports a multi-alias of a migration module of a fully written repo with default params" do
    issues =
      """
      defmodule SomeTest do
        alias Acme.Repo.Migrations.{AddThing}
      end
      """
      |> to_source_file()
      |> run_check(NoMigrationTests)

    assert [first, second] = issues
    assert first.line_no == 2
    assert second.line_no == 2
  end

  test "it reports a repo migration module nested under another Migrations segment" do
    assert [issue] =
             """
             defmodule SomeTest do
               test "up" do
                 Acme.Migrations.Repo.Migrations.AddThing.up()
               end
             end
             """
             |> to_source_file()
             |> run_check(NoMigrationTests)

    assert issue.line_no == 3
  end
end
