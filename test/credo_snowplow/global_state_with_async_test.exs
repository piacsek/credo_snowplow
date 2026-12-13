defmodule CredoSnowplow.GlobalStateWithAsyncTest do
  use Credo.Test.Case, async: true

  alias CredoSnowplow.GlobalStateWithAsync

  @sync_only [sync_only: [{MyApp.FeatureTestHelpers, :enable_feature!, 0}]]
  @setup_sync_only [
    sync_only: [
      {MyApp.MixShellHelpers, :use_process, 1},
      {MyApp.MoxModeHelpers, :set_global, 1},
      {MyApp.ReqTestModeHelpers, :set_shared, 1}
    ]
  ]

  test "reports System.put_env/2 in an async file" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               test "sets env" do
                 System.put_env("FOO", "bar")
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync)

    assert issue.line_no == 5
  end

  test "reports Application.delete_env/2 in an async file" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               test "deletes env" do
                 Application.delete_env(:my_app, :key)
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync)

    assert issue.line_no == 5
  end

  test "reports :persistent_term.put/2 in an async file" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               test "puts a term" do
                 :persistent_term.put(:key, 1)
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync)

    assert issue.line_no == 5
  end

  test "reports :application.set_env/3 in an async file" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               test "sets env" do
                 :application.set_env(:my_app, :key, 1)
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync)

    assert issue.line_no == 5
  end

  test "reports Calendar.put_time_zone_database/1 in an async file" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               setup do
                 Calendar.put_time_zone_database(Tz.TimeZoneDatabase)
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync)

    assert issue.line_no == 5
  end

  test "reports an imported sync-only helper in an async file" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               import MyApp.FeatureTestHelpers

               test "turns the feature on" do
                 enable_feature!()
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync, @sync_only)

    assert issue.line_no == 7
  end

  test "reports an aliased sync-only helper in an async file" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               alias MyApp.FeatureTestHelpers, as: Helpers

               test "turns the feature on" do
                 Helpers.enable_feature!()
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync, @sync_only)

    assert issue.line_no == 7
  end

  test "reports a fully qualified sync-only helper in an async file" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               test "turns the feature on" do
                 MyApp.FeatureTestHelpers.enable_feature!()
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync, @sync_only)

    assert issue.line_no == 5
  end

  test "reports a sync-only helper passed to setup as a module and function tuple" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               setup {MyApp.MixShellHelpers, :use_process}

               test "runs the task" do
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync, @setup_sync_only)

    assert issue.line_no == 4
  end

  test "reports an aliased sync-only helper inside a setup list" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               alias MyApp.MoxModeHelpers

               setup [:build_user, {MoxModeHelpers, :set_global}]

               test "stubs" do
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync, @setup_sync_only)

    assert issue.line_no == 6
  end

  test "reports a sync-only helper passed to setup_all" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               setup_all {MyApp.ReqTestModeHelpers, :set_shared}

               test "requests" do
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync, @setup_sync_only)

    assert issue.line_no == 4
  end

  test "reports an imported sync-only helper passed to setup as an atom" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               import MyApp.MixShellHelpers

               setup :use_process

               test "runs the task" do
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync, @setup_sync_only)

    assert issue.line_no == 6
  end

  test "reports an imported sync-only helper inside a setup atom list" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               import MyApp.MixShellHelpers

               setup [:build_user, :use_process]

               test "runs the task" do
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync, @setup_sync_only)

    assert issue.line_no == 6
  end

  test "reports an imported sync-only helper passed to setup_all as an atom" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               import MyApp.ReqTestModeHelpers

               setup_all :set_shared

               test "requests" do
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync, @setup_sync_only)

    assert issue.line_no == 6
  end

  test "does not report a setup atom that is not imported from a sync-only module" do
    """
    defmodule SomeTest do
      use ExUnit.Case, async: true

      setup :use_process

      test "runs the task" do
        :ok
      end
    end
    """
    |> to_source_file()
    |> run_check(GlobalStateWithAsync, @setup_sync_only)
    |> refute_issues()
  end

  test "does not report a setup tuple whose helper is not sync-only" do
    """
    defmodule SomeTest do
      use ExUnit.Case, async: true

      setup {MyApp.MixShellHelpers, :other}

      test "runs the task" do
        :ok
      end
    end
    """
    |> to_source_file()
    |> run_check(GlobalStateWithAsync, @setup_sync_only)
    |> refute_issues()
  end

  test "names the call in its message" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               test "sets env" do
                 System.put_env("FOO", "bar")
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync)

    assert issue.message ==
             "System.put_env changes global state that concurrent async tests share. Move the test to a sync module or pass the value in explicitly."
  end

  test "does not report a helper with the same name from another module" do
    """
    defmodule SomeTest do
      use ExUnit.Case, async: true

      import Other.Helpers

      test "turns the feature on" do
        enable_feature!()
      end
    end
    """
    |> to_source_file()
    |> run_check(GlobalStateWithAsync, @sync_only)
    |> refute_issues()
  end

  test "does not report a sync-only helper with a different arity" do
    """
    defmodule SomeTest do
      use ExUnit.Case, async: true

      import MyApp.FeatureTestHelpers

      test "turns the feature on" do
        enable_feature!(:other)
      end
    end
    """
    |> to_source_file()
    |> run_check(GlobalStateWithAsync, @sync_only)
    |> refute_issues()
  end

  test "does not report global setters in a sync file" do
    """
    defmodule SomeTest do
      use ExUnit.Case, async: false

      import MyApp.FeatureTestHelpers

      test "sets env" do
        System.put_env("FOO", "bar")
        enable_feature!()
      end
    end
    """
    |> to_source_file()
    |> run_check(GlobalStateWithAsync, @sync_only)
    |> refute_issues()
  end

  test "does not report reads in an async file" do
    """
    defmodule SomeTest do
      use ExUnit.Case, async: true

      test "reads env" do
        System.get_env("FOO")
        :persistent_term.get(:key, nil)
      end
    end
    """
    |> to_source_file()
    |> run_check(GlobalStateWithAsync)
    |> refute_issues()
  end

  test "does not report a helper while sync_only is left at its empty default" do
    """
    defmodule SomeTest do
      use ExUnit.Case, async: true

      import MyApp.FeatureTestHelpers

      test "turns the feature on" do
        enable_feature!()
      end
    end
    """
    |> to_source_file()
    |> run_check(GlobalStateWithAsync)
    |> refute_issues()
  end
end
