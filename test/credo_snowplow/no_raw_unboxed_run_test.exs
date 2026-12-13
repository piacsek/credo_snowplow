defmodule CredoSnowplow.NoRawUnboxedRunTest do
  use Credo.Test.Case, async: true

  alias CredoSnowplow.NoRawUnboxedRun

  @my_app [commit_helper_module: MyApp.CommitHelpers, commit_helpers: [:committed]]
  @params [commit_helper_module: Acme.DbRace, commit_helpers: [:commit_now]]

  test "reports a raw Sandbox.unboxed_run call" do
    assert [issue] =
             """
             defmodule SomeRaceTest do
               use MyApp.DataCase, async: false

               alias Ecto.Adapters.SQL.Sandbox

               test "commits" do
                 Sandbox.unboxed_run(MyApp.Repo, fn -> :ok end)
               end
             end
             """
             |> to_source_file()
             |> run_check(NoRawUnboxedRun)

    assert issue.check == NoRawUnboxedRun
    assert issue.category == :warning
    assert issue.line_no == 7

    assert issue.message ==
             "Sandbox.unboxed_run can leave committed rows behind. Use a commit helper and arrange cleanup."
  end

  test "reports a fully qualified Ecto.Adapters.SQL.Sandbox.unboxed_run call" do
    assert [issue] =
             """
             defmodule SomeRaceTest do
               use ExUnit.Case, async: false

               test "commits" do
                 Ecto.Adapters.SQL.Sandbox.unboxed_run(MyApp.Repo, fn -> :ok end)
               end
             end
             """
             |> to_source_file()
             |> run_check(NoRawUnboxedRun)

    assert issue.check == NoRawUnboxedRun
    assert issue.line_no == 5
  end

  test "still reports raw commits when helper configuration is incomplete" do
    source = to_source_file("Sandbox.unboxed_run(Repo, fn -> :ok end)")

    for params <- [
          [commit_helpers: []],
          [commit_helper_module: Acme.DB, commit_helpers: []],
          [commit_helper_module: nil, commit_helpers: [:commit]]
        ] do
      assert [issue] = run_check(source, NoRawUnboxedRun, params)
      assert issue.message =~ "Use a commit helper and arrange cleanup."
    end
  end

  test "reports each raw call" do
    issues =
      """
      defmodule SomeRaceTest do
        use ExUnit.Case, async: false

        test "commits twice" do
          Sandbox.unboxed_run(MyApp.Repo, fn -> :ok end)
          Sandbox.unboxed_run(MyApp.Repo, fn -> :ok end)
        end
      end
      """
      |> to_source_file()
      |> run_check(NoRawUnboxedRun)

    assert [first, second] = Enum.sort_by(issues, & &1.line_no)
    assert first.line_no == 5
    assert second.line_no == 6
  end

  test "does not report a sync module that commits through CommitHelpers" do
    """
    defmodule SomeRaceTest do
      use MyApp.DataCase, async: false

      import MyApp.CommitHelpers

      test "commits" do
        committed(fn -> :ok end)
      end
    end
    """
    |> to_source_file()
    |> run_check(NoRawUnboxedRun, @my_app)
    |> refute_issues()
  end

  test "does not report a module without an async option that commits through CommitHelpers" do
    """
    defmodule SomeRaceTest do
      use MyApp.DataCase

      test "commits" do
        MyApp.CommitHelpers.committed(fn -> :ok end)
      end
    end
    """
    |> to_source_file()
    |> run_check(NoRawUnboxedRun, @my_app)
    |> refute_issues()
  end

  test "reports an async module that commits through an imported CommitHelpers" do
    assert [issue] =
             """
             defmodule SomeRaceTest do
               use MyApp.DataCase, async: true

               import MyApp.CommitHelpers

               test "commits" do
                 committed(fn -> :ok end)
               end
             end
             """
             |> to_source_file()
             |> run_check(NoRawUnboxedRun, @my_app)

    assert issue.check == NoRawUnboxedRun
    assert issue.line_no == 7
    assert issue.message == "Modules that commit rows through MyApp.CommitHelpers must not be async: true."
  end

  test "reports an async module that calls CommitHelpers remotely" do
    assert [issue] =
             """
             defmodule SomeRaceTest do
               use MyApp.DataCase, async: true

               alias MyApp.CommitHelpers

               test "commits" do
                 task =
                   CommitHelpers.connection_task(fn -> :ok end)

                 Task.await(task)
               end
             end
             """
             |> to_source_file()
             |> run_check(NoRawUnboxedRun,
               commit_helper_module: MyApp.CommitHelpers,
               commit_helpers: [:committed, :connection_task]
             )

    assert issue.check == NoRawUnboxedRun
    assert issue.line_no == 8
  end

  test "judges async per module, not per file" do
    """
    defmodule SomeAsyncTest do
      use MyApp.DataCase, async: true

      test "reads" do
        assert true
      end
    end

    defmodule SomeRaceTest do
      use MyApp.DataCase, async: false

      import MyApp.CommitHelpers

      test "commits" do
        committed(fn -> :ok end)
      end
    end
    """
    |> to_source_file()
    |> run_check(NoRawUnboxedRun, @my_app)
    |> refute_issues()
  end

  test "does not report a local committed/1 when CommitHelpers is not imported" do
    """
    defmodule SomeTest do
      use ExUnit.Case, async: true

      test "uses its own helper" do
        committed(fn -> :ok end)
      end

      defp committed(fun) do
        fun.()
      end
    end
    """
    |> to_source_file()
    |> run_check(NoRawUnboxedRun, @my_app)
    |> refute_issues()
  end

  describe "with a configured commit helper module" do
    test "reports configured helper calls in an async module" do
      issues =
        """
        defmodule SomeRaceTest do
          use MyApp.DataCase, async: true

          import Acme.DbRace

          test "commits" do
            commit_now(fn -> :ok end)
            Acme.DbRace.commit_now(fn -> :ok end)
          end
        end
        """
        |> to_source_file()
        |> run_check(NoRawUnboxedRun, @params)

      assert [first, second] = Enum.sort_by(issues, & &1.line_no)
      assert first.line_no == 7
      assert second.line_no == 8
      assert first.message == "Modules that commit rows through Acme.DbRace must not be async: true."
    end

    test "names the configured helper in the raw call message" do
      assert [issue] =
               """
               defmodule SomeRaceTest do
                 use ExUnit.Case, async: false

                 test "commits" do
                   Sandbox.unboxed_run(MyApp.Repo, fn -> :ok end)
                 end
               end
               """
               |> to_source_file()
               |> run_check(NoRawUnboxedRun, @params)

      assert issue.message ==
               "Sandbox.unboxed_run can leave committed rows behind. Use Acme.DbRace.commit_now and arrange cleanup."
    end

    test "does not report the MyApp helpers" do
      """
      defmodule SomeRaceTest do
        use MyApp.DataCase, async: true

        import MyApp.CommitHelpers

        test "commits" do
          committed(fn -> :ok end)
          MyApp.CommitHelpers.committed(fn -> :ok end)
          Acme.DbRace.committed(fn -> :ok end)
        end
      end
      """
      |> to_source_file()
      |> run_check(NoRawUnboxedRun, @params)
      |> refute_issues()
    end
  end

  test "reports the committed/1 on a configured module" do
    assert [issue] =
             """
             defmodule SomeRaceTest do
               use MyApp.DataCase, async: true

               test "commits" do
                 MyApp.CommitHelpers.committed(fn -> :ok end)
                 Acme.DbRace.committed(fn -> :ok end)
               end
             end
             """
             |> to_source_file()
             |> run_check(NoRawUnboxedRun, commit_helper_module: Acme.DbRace, commit_helpers: [:committed])

    assert issue.line_no == 6
    assert issue.message == "Modules that commit rows through Acme.DbRace must not be async: true."
  end

  test "resolves aliases within their blocks and rejects unrelated wrappers and sandboxes" do
    issues =
      """
      defmodule Sample do
        use ExUnit.Case, async: true
        alias Acme.DbRace, as: DB
        alias Ecto.Adapters.SQL.Sandbox, as: Box
        def go do
          alias Other.DbRace, as: DB
          DB.commit_now(fun)
        end
        DB.commit_now(fun)
        Other.DbRace.commit_now(fun)
        Other.Sandbox.unboxed_run(Repo, fun)
        Box.unboxed_run(Repo, fun)
      end
      """
      |> to_source_file()
      |> run_check(NoRawUnboxedRun, @params)

    assert Enum.map(issues, & &1.line_no) == [9, 12]
  end

  test "respects import exclusions and nested module boundaries" do
    """
    defmodule Sample do
      use ExUnit.Case, async: true
      import Acme.DbRace, except: [commit_now: 1]
      commit_now(fun)
      defmodule Sync do
        use ExUnit.Case, async: false
        Acme.DbRace.commit_now(fun)
      end
    end
    """
    |> to_source_file()
    |> run_check(NoRawUnboxedRun, @params)
    |> refute_issues()
  end
end
