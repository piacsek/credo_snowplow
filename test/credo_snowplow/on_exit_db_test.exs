defmodule CredoSnowplow.OnExitDbTest do
  use Credo.Test.Case, async: true

  alias CredoSnowplow.OnExitDb

  test "reports a Repo call inside on_exit in an async test" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               setup do
                 on_exit(fn -> MyApp.Repo.delete_all(Thing) end)
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(OnExitDb)

    assert issue.check == OnExitDb
    assert issue.category == :warning
    assert issue.line_no == 5
    refute issue.message =~ "delete the cleanup"
  end

  test "reports a FunWithFlags write inside on_exit in a sync test" do
    assert [issue] =
             """
             defmodule SomeLiveTest do
               use ExUnit.Case

               test "renders" do
                 FunWithFlags.enable(:some_flag)
                 on_exit(fn -> FunWithFlags.disable(:some_flag) end)
               end
             end
             """
             |> to_source_file()
             |> run_check(OnExitDb)

    assert issue.check == OnExitDb
    assert issue.line_no == 6
  end

  test "reports a MyApp.FeatureFlags write inside on_exit" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               setup do
                 previous = FeatureFlags.enabled?(:new_checkout)
                 on_exit(fn -> unless previous, do: FeatureFlags.disable(:new_checkout) end)
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(OnExitDb, db_aliases: [:Repo, :FunWithFlags, :FeatureFlags, :SQL])

    assert issue.check == OnExitDb
  end

  test "reports an Ecto.Adapters.SQL query inside on_exit" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               setup do
                 on_exit(fn -> Ecto.Adapters.SQL.query!(MyApp.Repo, "DROP TABLE things") end)
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(OnExitDb)

    assert issue.check == OnExitDb
  end

  test "reports a bare imported insert inside on_exit" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               setup do
                 on_exit(fn -> insert(:user) end)
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(OnExitDb)

    assert issue.check == OnExitDb
  end

  test "reports a named on_exit with a capture that touches the DB" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               setup do
                 on_exit(:cleanup, &Other.Repo.checkout/1)
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(OnExitDb)

    assert issue.check == OnExitDb
  end

  test "reports a FunWithFlags capture passed to Enum.each inside on_exit" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               setup do
                 Enum.each([:one, :two], &FunWithFlags.enable/1)
                 on_exit(fn -> Enum.each([:one, :two], &FunWithFlags.disable/1) end)
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(OnExitDb)

    assert issue.check == OnExitDb
    assert issue.line_no == 6
  end

  test "reports a flag write mixed with non-DB cleanup inside on_exit" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               setup do
                 on_exit(fn ->
                   :telemetry.detach(:handler)
                   FunWithFlags.disable(:some_flag)
                 end)

                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(OnExitDb)

    assert issue.check == OnExitDb
    assert issue.line_no == 7
  end

  test "reports every offending on_exit in a file" do
    issues =
      """
      defmodule SomeTest do
        use ExUnit.Case

        test "one" do
          on_exit(fn -> FunWithFlags.clear(:one) end)
        end

        test "two" do
          on_exit(fn -> FunWithFlags.clear(:two) end)
        end
      end
      """
      |> to_source_file()
      |> run_check(OnExitDb)

    assert [first, second] = Enum.sort_by(issues, & &1.line_no)
    assert first.line_no == 5
    assert second.line_no == 9
  end

  test "reports a FunWithFlags capture mapped over a bound list inside on_exit in a test body" do
    assert [issue] =
             """
             defmodule SomeLiveTest do
               use ExUnit.Case

               test "renders" do
                 flags = [:one, :two]
                 on_exit(fn -> Enum.each(flags, &FunWithFlags.clear/1) end)
               end
             end
             """
             |> to_source_file()
             |> run_check(OnExitDb)

    assert issue.check == OnExitDb
    assert issue.line_no == 6
  end

  test "reports a flag write that sits next to an env restore in on_exit" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               setup do
                 on_exit(fn ->
                   FunWithFlags.clear(:some_flag)
                   Application.delete_env(:my_app, :some_key)
                 end)
               end
             end
             """
             |> to_source_file()
             |> run_check(OnExitDb)

    assert issue.check == OnExitDb
    assert issue.line_no == 6
  end

  test "does not report an env restore left alone in on_exit" do
    assert [] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               setup do
                 on_exit(fn ->
                   Application.delete_env(:my_app, :some_key)
                 end)
               end
             end
             """
             |> to_source_file()
             |> run_check(OnExitDb)
  end

  test "reports the flag line, not the on_exit line, in a mixed cleanup block" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               setup do
                 previous = Application.get_env(:my_app, :beta)
                 on_exit(fn ->
                   Application.put_env(:my_app, :beta, previous)
                   FunWithFlags.disable(:beta)
                 end)
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(OnExitDb)

    assert issue.check == OnExitDb
    assert issue.line_no == 8
  end

  test "reports each flag line in a multi-line on_exit block" do
    issues =
      """
      defmodule SomeTest do
        use ExUnit.Case

        setup do
          on_exit(fn ->
            FunWithFlags.disable(:one)
            MyApp.FeatureFlags.disable(:two, user)
          end)
          :ok
        end
      end
      """
      |> to_source_file()
      |> run_check(OnExitDb, db_aliases: [:Repo, :FunWithFlags, :FeatureFlags, :SQL])

    assert [first, second] = Enum.sort_by(issues, & &1.line_no)
    assert first.line_no == 6
    assert second.line_no == 7
  end

  test "does not report a project feature flag wrapper by default" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      setup do
        on_exit(fn -> MyApp.FeatureFlags.disable(:new_checkout) end)
        :ok
      end
    end
    """
    |> to_source_file()
    |> run_check(OnExitDb)
    |> refute_issues()
  end

  test "reports one issue for a line with several DB references" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               setup do
                 on_exit(fn -> Ecto.Adapters.SQL.query!(MyApp.Repo, "DELETE FROM things") end)
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(OnExitDb)

    assert issue.line_no == 5
  end

  test "does not report committed-fixture cleanup through Sandbox.unboxed_run" do
    """
    defmodule SomeRaceTest do
      use ExUnit.Case

      setup do
        on_exit(fn ->
          Ecto.Adapters.SQL.Sandbox.unboxed_run(MyApp.Repo, fn ->
            MyApp.Repo.delete_all(Thing)
          end)
        end)
      end
    end
    """
    |> to_source_file()
    |> run_check(OnExitDb)
    |> refute_issues()
  end

  test "does not report committed-fixture cleanup through a bare committed/1" do
    """
    defmodule SomeRaceTest do
      use ExUnit.Case
      import MyApp.CommitHelpers, only: [committed: 1]

      setup do
        on_exit(fn ->
          committed(fn -> FunWithFlags.clear(:some_flag, for_actor: user) end)
        end)
      end
    end
    """
    |> to_source_file()
    |> run_check(OnExitDb, commit_helper_module: MyApp.CommitHelpers, commit_helpers: [:committed])
    |> refute_issues()
  end

  test "does not report committed-fixture cleanup through CommitHelpers" do
    """
    defmodule SomeRaceTest do
      use ExUnit.Case

      setup do
        on_exit(fn ->
          MyApp.CommitHelpers.committed(fn -> MyApp.Repo.delete_all(Thing) end)
        end)
      end
    end
    """
    |> to_source_file()
    |> run_check(OnExitDb, commit_helper_module: MyApp.CommitHelpers, commit_helpers: [:committed])
    |> refute_issues()
  end

  test "does not report a FunWithFlags cache flush" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      setup do
        on_exit(fn -> FunWithFlags.Store.Cache.flush() end)
      end
    end
    """
    |> to_source_file()
    |> run_check(OnExitDb)
    |> refute_issues()
  end

  test "does not report a sandbox stop_owner" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      setup do
        pid = Ecto.Adapters.SQL.Sandbox.start_owner!(Other.Repo)
        on_exit(fn -> Ecto.Adapters.SQL.Sandbox.stop_owner(pid) end)
      end
    end
    """
    |> to_source_file()
    |> run_check(OnExitDb)
    |> refute_issues()
  end

  test "does not report a DB-free on_exit" do
    """
    defmodule SomeTest do
      use ExUnit.Case, async: true

      setup do
        on_exit(fn -> File.rm_rf!("/tmp/some_dir") end)
        :ok
      end
    end
    """
    |> to_source_file()
    |> run_check(OnExitDb)
    |> refute_issues()
  end

  test "does not report a DB call outside on_exit" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      setup do
        FunWithFlags.enable(:some_flag)
        MyApp.Repo.insert!(%Thing{})
        :ok
      end
    end
    """
    |> to_source_file()
    |> run_check(OnExitDb)
    |> refute_issues()
  end

  describe "with configured database aliases and helpers" do
    test "reports a call on a configured database alias" do
      assert [issue] =
               """
               defmodule SomeTest do
                 use ExUnit.Case

                 setup do
                   on_exit(fn -> MyApp.Store.delete_all(Thing) end)
                   :ok
                 end
               end
               """
               |> to_source_file()
               |> run_check(OnExitDb, db_aliases: [:Store])

      assert issue.line_no == 5
    end

    test "does not report the default database modules once others are configured" do
      """
      defmodule SomeTest do
        use ExUnit.Case

        setup do
          on_exit(fn ->
            MyApp.Repo.delete_all(Thing)
            FunWithFlags.clear(:some_flag)
          end)
        end
      end
      """
      |> to_source_file()
      |> run_check(OnExitDb, repo_modules: [MyApp.Store], flag_module: MyApp.Flags, db_aliases: [])
      |> refute_issues()
    end

    test "reports a configured imported fixture function" do
      assert [issue] =
               """
               defmodule SomeTest do
                 use ExUnit.Case

                 setup do
                   on_exit(fn -> create(:user) end)
                   :ok
                 end
               end
               """
               |> to_source_file()
               |> run_check(OnExitDb, db_imports: [:create])

      assert issue.line_no == 5
    end

    test "does not report a default imported fixture function once the imports are configured" do
      """
      defmodule SomeTest do
        use ExUnit.Case

        setup do
          on_exit(fn -> insert(:user) end)
        end
      end
      """
      |> to_source_file()
      |> run_check(OnExitDb, db_imports: [:create])
      |> refute_issues()
    end

    test "does not report cleanup through a configured commit helper module" do
      """
      defmodule SomeRaceTest do
        use ExUnit.Case

        setup do
          on_exit(fn ->
            Acme.TxHelpers.run(fn -> MyApp.Repo.delete_all(Thing) end)
          end)
        end
      end
      """
      |> to_source_file()
      |> run_check(OnExitDb, commit_helper_module: Acme.TxHelpers, commit_helpers: [:run])
      |> refute_issues()
    end

    test "reports cleanup through the MyApp commit helper module once the module is configured" do
      assert [issue] =
               """
               defmodule SomeRaceTest do
                 use ExUnit.Case

                 setup do
                   on_exit(fn ->
                     MyApp.CommitHelpers.run(fn -> MyApp.Repo.delete_all(Thing) end)
                   end)
                 end
               end
               """
               |> to_source_file()
               |> run_check(OnExitDb, commit_helper_module: Acme.TxHelpers, commit_helpers: [:run])

      assert issue.line_no == 6
    end

    test "does not report cleanup through a configured commit helper" do
      """
      defmodule SomeRaceTest do
        use ExUnit.Case

        setup do
          on_exit(fn ->
            Acme.TxHelpers.outside_sandbox(fn -> MyApp.Repo.delete_all(Thing) end)
          end)
        end
      end
      """
      |> to_source_file()
      |> run_check(OnExitDb, commit_helper_module: Acme.TxHelpers, commit_helpers: [:outside_sandbox])
      |> refute_issues()
    end

    test "does not report cleanup through Sandbox.unboxed_run once the helpers are configured" do
      """
      defmodule SomeRaceTest do
        use ExUnit.Case

        setup do
          on_exit(fn ->
            Ecto.Adapters.SQL.Sandbox.unboxed_run(MyApp.Repo, fn -> MyApp.Repo.delete_all(Thing) end)
          end)
        end
      end
      """
      |> to_source_file()
      |> run_check(OnExitDb, commit_helper_module: Acme.TxHelpers, commit_helpers: [:outside_sandbox])
      |> refute_issues()
    end

    test "does not report cleanup through a helper passed as a commit helper" do
      """
      defmodule SomeRaceTest do
        use ExUnit.Case

        setup do
          on_exit(fn ->
            Acme.TxHelpers.blocked_writer(fn -> MyApp.Repo.delete_all(Thing) end)
          end)
        end
      end
      """
      |> to_source_file()
      |> run_check(OnExitDb, commit_helper_module: Acme.TxHelpers, commit_helpers: [:committed, :blocked_writer])
      |> refute_issues()
    end

    test "reports cleanup through an unconfigured commit helper once the helpers are configured" do
      assert [issue] =
               """
               defmodule SomeRaceTest do
                 use ExUnit.Case

                 setup do
                   on_exit(fn ->
                     committed(fn -> MyApp.Repo.delete_all(Thing) end)
                   end)
                 end
               end
               """
               |> to_source_file()
               |> run_check(OnExitDb, commit_helper_module: Acme.TxHelpers, commit_helpers: [:outside_sandbox])

      assert issue.line_no == 6
    end
  end

  test "reports a call on a configured repo inside on_exit" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               setup do
                 on_exit(fn -> Repo.Primary.delete_all(Thing) end)
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(OnExitDb, repo_modules: [MyApp.Repo.Primary])

    assert issue.line_no == 5
  end

  test "reports a write on a configured flag module inside on_exit" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               setup do
                 on_exit(fn -> Flags.clear(:some_flag) end)
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(OnExitDb, flag_module: MyApp.Flags)

    assert issue.line_no == 5
  end

  test "reports a fully written repo inside on_exit with default params" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               setup do
                 on_exit(fn -> Acme.Repo.delete_all(User) end)
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(OnExitDb)

    assert issue.line_no == 5
  end

  test "validates both halves of an optional wrapper declaration" do
    alias CredoSnowplow.Helpers.RequiredParams

    assert [] == RequiredParams.errors({OnExitDb, []})
    assert [_] = RequiredParams.errors({OnExitDb, [commit_helpers: [:commit]]})
    assert [_] = RequiredParams.errors({OnExitDb, [commit_helper_module: Acme.DB]})
  end

  test "exempts the configured callback alone, including under alias or import" do
    issues =
      """
      alias Acme.Race, as: Tx
      import Acme.Race, only: [commit: 1]
      on_exit(fn ->
        Tx.commit(fn -> Repo.delete!(a) end)
        Repo.delete!(b)
        commit(fn -> Repo.delete!(c) end)
        Other.Race.commit(fn -> Repo.delete!(d) end)
        Tx.read(fn -> Repo.delete!(e) end)
        Tx.commit(Repo.get!(User, 1), fn -> Repo.delete!(f) end)
        Tx.commit(Repo.delete!(g))
      end)
      """
      |> to_source_file()
      |> run_check(OnExitDb, commit_helper_module: Acme.Race, commit_helpers: [:commit])

    assert Enum.map(issues, & &1.line_no) == [5, 7, 8, 9, 10]
  end

  test "a sandbox call only exempts its own committed work" do
    issues =
      """
      alias Ecto.Adapters.SQL.Sandbox, as: Box
      on_exit(fn ->
        Box.unboxed_run(Repo, fn -> Repo.delete!(a) end)
        Repo.delete!(b)
        Other.Sandbox.unboxed_run(Repo, fn -> Repo.delete!(c) end)
        unboxed_run(fn -> Repo.delete!(d) end)
      end)
      """
      |> to_source_file()
      |> run_check(OnExitDb)

    assert Enum.map(issues, & &1.line_no) == [4, 5, 6]
  end

  test "handles a piped repo, eagerly evaluated arguments and captured cleanup" do
    issues =
      """
      on_exit(fn ->
        Repo |> Sandbox.unboxed_run(fn -> Repo.delete!(a) end)
        Sandbox.unboxed_run(Repo.get!(Config, id), fn -> Repo.delete!(b) end)
        Acme.Tx.commit(&Repo.delete_all/1)
        Repo.delete_all(Thing)
      end)
      """
      |> to_source_file()
      |> run_check(OnExitDb, commit_helper_module: Acme.Tx, commit_helpers: [:commit])

    assert Enum.map(issues, & &1.line_no) == [3, 5]
  end
end
