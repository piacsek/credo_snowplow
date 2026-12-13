defmodule CredoSnowplow.MixShellOutsideHelperTest do
  use Credo.Test.Case, async: true

  alias CredoSnowplow.MixShellOutsideHelper

  @message "Mix.shell/1 is global and outlives this test. Use `setup {MyApp.MixShellHelpers, :use_process}` " <>
             "or `MyApp.MixShellHelpers.use_io(%{})`, which restore the previous shell on exit."

  test "reports Mix.shell/1 at file top level" do
    assert [issue] =
             """
             Mix.shell(Mix.Shell.Process)

             defmodule SomeTest do
               use ExUnit.Case
             end
             """
             |> to_source_file()
             |> run_check(MixShellOutsideHelper)

    assert issue.line_no == 1
  end

  test "reports Mix.shell/1 in setup without a restore" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               setup do
                 Mix.shell(Mix.Shell.IO)
               end
             end
             """
             |> to_source_file()
             |> run_check(MixShellOutsideHelper)

    assert issue.line_no == 5
  end

  test "reports a hand-written save and restore" do
    issues =
      """
      defmodule SomeTest do
        use ExUnit.Case

        setup do
          previous = Mix.shell()
          Mix.shell(Mix.Shell.Process)
          on_exit(fn -> Mix.shell(previous) end)
        end
      end
      """
      |> to_source_file()
      |> run_check(MixShellOutsideHelper)

    assert [first, second] = Enum.sort_by(issues, & &1.line_no)
    assert first.line_no == 6
    assert second.line_no == 7
  end

  test "points to the helper in its message" do
    assert [issue] =
             """
             Mix.shell(Mix.Shell.Process)
             """
             |> to_source_file()
             |> run_check(MixShellOutsideHelper)

    assert issue.message == @message
  end

  test "does not report reading the shell" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      test "prints" do
        Mix.shell().info("hello")
      end
    end
    """
    |> to_source_file()
    |> run_check(MixShellOutsideHelper)
    |> refute_issues()
  end

  test "does not report the helper" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      setup {MyApp.MixShellHelpers, :use_process}

      test "prints" do
        MyApp.MixShellHelpers.use_io(%{})
      end
    end
    """
    |> to_source_file()
    |> run_check(MixShellOutsideHelper)
    |> refute_issues()
  end

  describe "with a configured helper module" do
    test "names the configured helper in the message" do
      assert [issue] =
               """
               Mix.shell(Mix.Shell.Process)
               """
               |> to_source_file()
               |> run_check(MixShellOutsideHelper, mix_shell_helper_module: Acme.ShellSupport)

      assert issue.message ==
               "Mix.shell/1 is global and outlives this test. Use `setup {Acme.ShellSupport, :use_process}` " <>
                 "or `Acme.ShellSupport.use_io(%{})`, which restore the previous shell on exit."
    end

    test "no longer names the default helper" do
      assert [issue] =
               """
               Mix.shell(Mix.Shell.Process)
               """
               |> to_source_file()
               |> run_check(MixShellOutsideHelper, mix_shell_helper_module: Acme.ShellSupport)

      refute issue.message =~ "MyApp.MixShellHelpers"
    end
  end
end
