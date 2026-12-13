defmodule CredoSnowplow.FunWithFlagsWriteWithAsyncTest do
  use Credo.Test.Case, async: true

  alias CredoSnowplow.FunWithFlagsWriteWithAsync

  test "reports a global flag enable in an async test" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               setup do
                 FunWithFlags.enable(:some_flag)
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(FunWithFlagsWriteWithAsync)

    assert issue.check == FunWithFlagsWriteWithAsync
    assert issue.category == :warning
    assert issue.line_no == 5
  end

  test "reports a global disable and a clear in an async test" do
    issues =
      """
      defmodule SomeTest do
        use ExUnit.Case, async: true

        setup do
          FunWithFlags.disable(:some_flag)
          FunWithFlags.clear(:other_flag)
          :ok
        end
      end
      """
      |> to_source_file()
      |> run_check(FunWithFlagsWriteWithAsync)

    assert [first, second] = Enum.sort_by(issues, & &1.line_no)
    assert first.line_no == 5
    assert second.line_no == 6
  end

  test "reports a for_group write in an async test" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               setup do
                 FunWithFlags.enable(:some_flag, for_group: :beta_testers)
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(FunWithFlagsWriteWithAsync)

    assert issue.check == FunWithFlagsWriteWithAsync
  end

  test "does not report a for_actor write in an async test" do
    """
    defmodule SomeTest do
      use ExUnit.Case, async: true

      setup do
        user = insert(:user)
        FunWithFlags.enable(:some_flag, for_actor: user)
        FunWithFlags.clear(:some_flag, for_actor: user)
        :ok
      end
    end
    """
    |> to_source_file()
    |> run_check(FunWithFlagsWriteWithAsync)
    |> refute_issues()
  end

  test "does not report flag reads in an async test" do
    """
    defmodule SomeTest do
      use ExUnit.Case, async: true

      test "reads a flag" do
        assert FunWithFlags.enabled?(:some_flag)
      end
    end
    """
    |> to_source_file()
    |> run_check(FunWithFlagsWriteWithAsync)
    |> refute_issues()
  end

  test "does not report a global flag write in a sync test" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      setup do
        FunWithFlags.enable(:some_flag)
        :ok
      end
    end
    """
    |> to_source_file()
    |> run_check(FunWithFlagsWriteWithAsync)
    |> refute_issues()
  end

  describe "with a configured flag module" do
    test "reports a global write on the configured module" do
      assert [issue] =
               """
               defmodule SomeTest do
                 use ExUnit.Case, async: true

                 setup do
                   MyApp.Flags.enable(:some_flag)
                   :ok
                 end
               end
               """
               |> to_source_file()
               |> run_check(FunWithFlagsWriteWithAsync, flag_module: MyApp.Flags)

      assert issue.line_no == 5
    end

    test "does not report a global write on the default module" do
      """
      defmodule SomeTest do
        use ExUnit.Case, async: true

        setup do
          FunWithFlags.enable(:some_flag)
          :ok
        end
      end
      """
      |> to_source_file()
      |> run_check(FunWithFlagsWriteWithAsync, flag_module: MyApp.Flags)
      |> refute_issues()
    end
  end

  test "reports a flag write through an as: alias of the flag module" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               alias FunWithFlags, as: Flags

               test "enables" do
                 Flags.enable(:some_flag)
               end
             end
             """
             |> to_source_file()
             |> run_check(FunWithFlagsWriteWithAsync)

    assert issue.line_no == 7
  end

  test "does not report a call on a different module aliased to the flag module's short name" do
    """
    defmodule SomeTest do
      use ExUnit.Case, async: true

      alias Other.Flags

      test "enables" do
        Flags.enable(:some_flag)
      end
    end
    """
    |> to_source_file()
    |> run_check(FunWithFlagsWriteWithAsync, flag_module: Acme.Flags)
    |> refute_issues()
  end

  test "reports a flag write through a bare short name of the flag module" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               test "enables" do
                 Flags.enable(:some_flag)
               end
             end
             """
             |> to_source_file()
             |> run_check(FunWithFlagsWriteWithAsync, flag_module: Acme.Flags)

    assert issue.line_no == 5
  end
end
