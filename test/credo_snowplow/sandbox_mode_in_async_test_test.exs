defmodule CredoSnowplow.SandboxModeInAsyncTestTest do
  use Credo.Test.Case

  alias CredoSnowplow.SandboxModeInAsyncTest

  @params [commit_helper_module: Acme.TxHelpers, commit_helpers: [:outside_sandbox]]

  test "it should report a direct Sandbox.checkout in an async module" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.DataCase, async: true

               setup do
                 :ok = Ecto.Adapters.SQL.Sandbox.checkout(MyApp.OtherRepo)
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(SandboxModeInAsyncTest, check_checkout: true)

    assert issue.check == SandboxModeInAsyncTest
    assert issue.category == :warning
    assert issue.line_no == 5
    refute issue.message =~ "setup_sandbox"
  end

  test "it should report an aliased Sandbox.checkout/2 in an async module" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               alias Ecto.Adapters.SQL.Sandbox

               setup do
                 Sandbox.checkout(MyApp.OtherRepo, sandbox: false)
               end
             end
             """
             |> to_source_file()
             |> run_check(SandboxModeInAsyncTest, check_checkout: true)

    assert issue.check == SandboxModeInAsyncTest
    assert issue.line_no == 7
  end

  test "always reports disabling transactions once per checkout or owner, including imports and aliases" do
    file =
      """
      defmodule Sample do
        use ExUnit.Case, async: true
        alias Ecto.Adapters.SQL.Sandbox, as: Box
        import Ecto.Adapters.SQL.Sandbox, only: [checkout: 2, start_owner!: 2]
        Box.start_owner!(Repo, shared: false, sandbox: false)
        Repo |> checkout(sandbox: false)
        start_owner!(Repo, sandbox: false, shared: true)
        Box.checkout(Repo, sandbox: false)
      end
      """
      |> to_source_file()

    for params <- [[], [check_checkout: true]] do
      issues = run_check(file, SandboxModeInAsyncTest, params)
      assert Enum.map(issues, & &1.line_no) == [5, 6, 7, 8]
      assert Enum.all?(issues, &String.contains?(&1.message, "sandbox: false"))
    end
  end

  test "leaves private checkouts, unknown options, unrelated modules and sync tests alone" do
    """
    defmodule Sample do
      use ExUnit.Case, async: true
      Sandbox.start_owner!(Repo, shared: false, sandbox: true)
      Sandbox.checkout(Repo, sandbox: true)
      Sandbox.checkout(Repo, sandbox: flag)
      Other.Sandbox.start_owner!(Repo, sandbox: false)
    end

    defmodule Serial do
      use ExUnit.Case
      Sandbox.start_owner!(Repo, sandbox: false)
      Sandbox.checkout(Repo, sandbox: false)
    end
    """
    |> to_source_file()
    |> run_check(SandboxModeInAsyncTest)
    |> refute_issues()
  end

  test "it should report Sandbox.unboxed_run in an async module" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.DataCase, async: true

               test "commits" do
                 Ecto.Adapters.SQL.Sandbox.unboxed_run(Repo, fn -> :ok end)
               end
             end
             """
             |> to_source_file()
             |> run_check(SandboxModeInAsyncTest)

    assert issue.check == SandboxModeInAsyncTest
    assert issue.line_no == 5
  end

  test "it should report shared sandbox mode in an async module" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.DataCase, async: true

               setup do
                 Ecto.Adapters.SQL.Sandbox.mode(Repo, {:shared, self()})
               end
             end
             """
             |> to_source_file()
             |> run_check(SandboxModeInAsyncTest)

    assert issue.check == SandboxModeInAsyncTest
    assert issue.line_no == 5
  end

  test "it should report a shared start_owner! in an async module" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.DataCase, async: true

               setup do
                 Ecto.Adapters.SQL.Sandbox.start_owner!(Repo, shared: true)
               end
             end
             """
             |> to_source_file()
             |> run_check(SandboxModeInAsyncTest)

    assert issue.check == SandboxModeInAsyncTest
    assert issue.line_no == 5
  end

  test "it should report CommitHelpers.committed in an async module" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.DataCase, async: true

               test "commits" do
                 MyApp.CommitHelpers.committed(fn -> :ok end)
               end
             end
             """
             |> to_source_file()
             |> run_check(SandboxModeInAsyncTest,
               commit_helper_module: MyApp.CommitHelpers,
               commit_helpers: [:committed]
             )

    assert issue.check == SandboxModeInAsyncTest
    assert issue.line_no == 5
    assert issue.message =~ "CommitHelpers.committed"
  end

  test "it should report a custom commit helper in an async module" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.DataCase, async: true

               test "commits" do
                 Acme.TxHelpers.outside_sandbox(fn -> :ok end)
               end
             end
             """
             |> to_source_file()
             |> run_check(SandboxModeInAsyncTest, @params)

    assert issue.check == SandboxModeInAsyncTest
    assert issue.line_no == 5
    assert issue.message =~ "TxHelpers.outside_sandbox"
  end

  test "it should NOT report the MyApp commit helper when custom commit helpers are given" do
    """
    defmodule SomeTest do
      use MyApp.DataCase, async: true

      test "commits" do
        MyApp.CommitHelpers.committed(fn -> :ok end)
      end
    end
    """
    |> to_source_file()
    |> run_check(SandboxModeInAsyncTest, @params)
    |> refute_issues()
  end

  test "it should NOT report a non-shared start_owner! in an async module" do
    """
    defmodule SomeTest do
      use MyApp.DataCase, async: true

      setup tags do
        Ecto.Adapters.SQL.Sandbox.start_owner!(Repo, shared: not tags[:async])
      end
    end
    """
    |> to_source_file()
    |> run_check(SandboxModeInAsyncTest)
    |> refute_issues()
  end

  test "it should NOT report a direct checkout in a sync module" do
    """
    defmodule SomeTest do
      use MyApp.DataCase, async: false

      setup do
        :ok = Ecto.Adapters.SQL.Sandbox.checkout(MyApp.OtherRepo)
      end
    end
    """
    |> to_source_file()
    |> run_check(SandboxModeInAsyncTest)
    |> refute_issues()
  end

  test "it should NOT report unboxed_run in a sync module that follows an async module in the same file" do
    """
    defmodule SomeAsyncTest do
      use MyApp.OtherDataCase, async: true

      test "reads" do
        assert true
      end
    end

    defmodule SomeSyncTest do
      use MyApp.OtherDataCase, async: false

      test "commits" do
        Ecto.Adapters.SQL.Sandbox.unboxed_run(MyApp.OtherRepo, fn -> :ok end)
      end
    end
    """
    |> to_source_file()
    |> run_check(SandboxModeInAsyncTest)
    |> refute_issues()
  end

  test "it should report only the async module when a file holds an async and a sync module" do
    assert [issue] =
             """
             defmodule SomeSyncTest do
               use MyApp.OtherDataCase, async: false

               test "commits" do
                 Ecto.Adapters.SQL.Sandbox.unboxed_run(MyApp.OtherRepo, fn -> :ok end)
               end
             end

             defmodule SomeAsyncTest do
               use MyApp.OtherDataCase, async: true

               test "commits" do
                 Ecto.Adapters.SQL.Sandbox.unboxed_run(MyApp.OtherRepo, fn -> :ok end)
               end
             end
             """
             |> to_source_file()
             |> run_check(SandboxModeInAsyncTest)

    assert issue.check == SandboxModeInAsyncTest
    assert issue.line_no == 13
  end

  test "it should report a configured commit helper function on the MyApp module" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.DataCase, async: true

               test "commits" do
                 MyApp.CommitHelpers.connection_task(fn -> :ok end)
                 MyApp.CommitHelpers.committed(fn -> :ok end)
               end
             end
             """
             |> to_source_file()
             |> run_check(SandboxModeInAsyncTest,
               commit_helper_module: MyApp.CommitHelpers,
               commit_helpers: [:connection_task]
             )

    assert issue.line_no == 5
    assert issue.message =~ "CommitHelpers.connection_task"
  end

  test "it should report committed/1 on a configured module" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.DataCase, async: true

               test "commits" do
                 MyApp.CommitHelpers.committed(fn -> :ok end)
                 Acme.TxHelpers.committed(fn -> :ok end)
               end
             end
             """
             |> to_source_file()
             |> run_check(SandboxModeInAsyncTest, commit_helper_module: Acme.TxHelpers, commit_helpers: [:committed])

    assert issue.line_no == 6
    assert issue.message =~ "TxHelpers.committed"
  end

  test "direct checkout is opt-in and shared mode remains unsafe" do
    issues =
      """
      defmodule Sample do
        use ExUnit.Case, async: true
        alias Ecto.Adapters.SQL.Sandbox, as: Box
        Sandbox.checkout(Repo)
        Box.mode(Repo, {:shared, self()})
        Box.start_owner!(Repo, shared: true)
        Other.Sandbox.unboxed_run(Repo, fn -> :ok end)
      end
      """
      |> to_source_file()
      |> run_check(SandboxModeInAsyncTest)

    assert Enum.map(issues, & &1.line_no) == [5, 6]
  end

  test "checks only the configured commit functions on the matching module or import" do
    issues =
      """
      defmodule Sample do
        use ExUnit.Case, async: true
        alias Acme.TxHelpers, as: Transactions
        import Acme.TxHelpers, only: [outside_sandbox: 1]
        Transactions.outside_sandbox(fun)
        Other.TxHelpers.outside_sandbox(fun)
        Transactions.other(fun)
        outside_sandbox(fun)
        outside_sandbox(repo, fun)
      end
      """
      |> to_source_file()
      |> run_check(SandboxModeInAsyncTest, @params)

    assert Enum.map(issues, & &1.line_no) == [5, 8]
  end
end
