defmodule CredoSnowplow.SeedsInAsyncTestTest do
  use Credo.Test.Case

  alias CredoSnowplow.SeedsInAsyncTest

  @my_app [seeds_module: MyApp.Seeds, seed_function: :seed!]
  @params [seeds_module: Acme.Fixtures, seed_function: :load!]

  test "reports MyApp.Seeds.seed! in an async: true file" do
    assert [issue] =
             """
             defmodule SeedsSmokeTest do
               use MyApp.DataCase, async: true

               test "seeds" do
                 MyApp.Seeds.seed!()
               end
             end
             """
             |> to_source_file()
             |> run_check(SeedsInAsyncTest, @my_app)

    assert issue.check == SeedsInAsyncTest
    assert issue.category == :warning
    assert issue.line_no == 5
    assert issue.message =~ "Seed runs can write shared data"
  end

  test "reports MyApp.Seeds.seed! called with options" do
    assert [issue] =
             """
             defmodule SeedsSmokeTest do
               use MyApp.DataCase, async: true

               test "seeds" do
                 MyApp.Seeds.seed!(verbose: false)
               end
             end
             """
             |> to_source_file()
             |> run_check(SeedsInAsyncTest, @my_app)

    assert issue.check == SeedsInAsyncTest
  end

  test "reports seed! through an alias" do
    assert [issue] =
             """
             defmodule SeedsSmokeTest do
               use MyApp.DataCase, async: true

               alias MyApp.Seeds

               test "seeds" do
                 Seeds.seed!()
               end
             end
             """
             |> to_source_file()
             |> run_check(SeedsInAsyncTest, @my_app)

    assert issue.check == SeedsInAsyncTest
  end

  test "reports seed! through an alias with as:" do
    assert [issue] =
             """
             defmodule SeedsSmokeTest do
               use MyApp.DataCase, async: true

               alias MyApp.Seeds, as: AllSeeds

               test "seeds" do
                 AllSeeds.seed!()
               end
             end
             """
             |> to_source_file()
             |> run_check(SeedsInAsyncTest, @my_app)

    assert issue.check == SeedsInAsyncTest
  end

  test "reports seed! through a multi-alias" do
    assert [issue] =
             """
             defmodule SeedsSmokeTest do
               use MyApp.DataCase, async: true

               alias MyApp.{Repo, Seeds}

               test "seeds" do
                 Seeds.seed!()
               end
             end
             """
             |> to_source_file()
             |> run_check(SeedsInAsyncTest, @my_app)

    assert issue.check == SeedsInAsyncTest
  end

  test "reports Code.eval_file of a priv seeds script" do
    assert [issue] =
             """
             defmodule BillingSeedsSmokeTest do
               use MyApp.BillingCase, async: true

               test "billing seeds" do
                 Code.eval_file("priv/repo_billing/seeds.exs")
               end
             end
             """
             |> to_source_file()
             |> run_check(SeedsInAsyncTest)

    assert issue.check == SeedsInAsyncTest
    assert issue.line_no == 5
  end

  test "does not report a single seed module's seed!" do
    """
    defmodule SettingsSeedTest do
      use MyApp.DataCase, async: true

      test "seeds one module" do
        MyApp.Seeds.Settings.seed!()
      end
    end
    """
    |> to_source_file()
    |> run_check(SeedsInAsyncTest, @my_app)
    |> refute_issues()
  end

  test "does not report Code.eval_file of another script" do
    """
    defmodule DemoSeedTest do
      use MyApp.DataCase, async: true

      test "evaluates" do
        Code.eval_file("docker/preview/seed.exs")
      end
    end
    """
    |> to_source_file()
    |> run_check(SeedsInAsyncTest, @my_app)
    |> refute_issues()
  end

  test "does not report seeds in an implicitly synchronous file" do
    """
    defmodule SeedsSmokeTest do
      use MyApp.DataCase

      test "seeds" do
        MyApp.Seeds.seed!()
        Code.eval_file("priv/repo_billing/seeds.exs")
      end
    end
    """
    |> to_source_file()
    |> run_check(SeedsInAsyncTest, @my_app)
    |> refute_issues()
  end

  test "does not report seeds in an explicitly async: false file" do
    """
    defmodule SeedsSmokeTest do
      use MyApp.DataCase, async: false

      test "seeds" do
        MyApp.Seeds.seed!()
      end
    end
    """
    |> to_source_file()
    |> run_check(SeedsInAsyncTest, @my_app)
    |> refute_issues()
  end

  describe "with a configured seeds module and function" do
    test "reports the configured call" do
      assert [issue] =
               """
               defmodule SeedsSmokeTest do
                 use MyApp.DataCase, async: true

                 test "seeds" do
                   Acme.Fixtures.load!()
                 end
               end
               """
               |> to_source_file()
               |> run_check(SeedsInAsyncTest, @params)

      assert issue.line_no == 5
    end

    test "reports the configured call through a multi-alias" do
      assert [issue] =
               """
               defmodule SeedsSmokeTest do
                 use MyApp.DataCase, async: true

                 alias Acme.{Fixtures, Repo}

                 test "seeds" do
                   Fixtures.load!()
                 end
               end
               """
               |> to_source_file()
               |> run_check(SeedsInAsyncTest, @params)

      assert issue.line_no == 7
    end

    test "does not report the MyApp seeds call" do
      """
      defmodule SeedsSmokeTest do
        use MyApp.DataCase, async: true

        test "seeds" do
          MyApp.Seeds.seed!()
          Acme.Fixtures.seed!()
        end
      end
      """
      |> to_source_file()
      |> run_check(SeedsInAsyncTest, @params)
      |> refute_issues()
    end
  end
end
