defmodule CredoSnowplow.MoxGlobalWithoutCleanupTest do
  use Credo.Test.Case, async: true

  alias CredoSnowplow.MoxGlobalWithoutCleanup

  @params [mox_mode_helper_module: Acme.MoxSupport, req_test_mode_helper_module: Acme.ReqSupport]

  test "reports Mox.set_mox_global/0" do
    assert [issue] =
             """
             defmodule SomeTest do
               test "renders" do
                 Mox.set_mox_global()
               end
             end
             """
             |> to_source_file()
             |> run_check(MoxGlobalWithoutCleanup)

    assert issue.line_no == 3
  end

  test "reports Mox.set_mox_global/1" do
    assert [issue] =
             """
             defmodule SomeTest do
               setup context do
                 Mox.set_mox_global(context)
               end
             end
             """
             |> to_source_file()
             |> run_check(MoxGlobalWithoutCleanup)

    assert issue.line_no == 3
  end

  test "reports :set_mox_global in a list of setup callbacks" do
    assert [issue] =
             """
             defmodule SomeTest do
               setup [:set_mox_global, :verify_on_exit!]
             end
             """
             |> to_source_file()
             |> run_check(MoxGlobalWithoutCleanup)

    assert issue.line_no == 2
  end

  test "reports {Mox, :set_mox_global} in a list of setup callbacks" do
    assert [issue] =
             """
             defmodule SomeTest do
               setup [{Mox, :set_mox_global}, :verify_on_exit!]
             end
             """
             |> to_source_file()
             |> run_check(MoxGlobalWithoutCleanup)

    assert issue.line_no == 2
  end

  test "reports :set_mox_global after other setup callbacks in the list" do
    assert [issue] =
             """
             defmodule SomeTest do
               setup [:verify_on_exit!, :set_mox_global]
             end
             """
             |> to_source_file()
             |> run_check(MoxGlobalWithoutCleanup)

    assert issue.line_no == 2
  end

  test "reports {Mox, :set_mox_global} after other setup callbacks in the list" do
    assert [issue] =
             """
             defmodule SomeTest do
               setup [:verify_on_exit!, {Mox, :set_mox_global}]
             end
             """
             |> to_source_file()
             |> run_check(MoxGlobalWithoutCleanup)

    assert issue.line_no == 2
  end

  test "reports setup {Mox, :set_mox_global}" do
    assert [issue] =
             """
             defmodule SomeTest do
               setup {Mox, :set_mox_global}
             end
             """
             |> to_source_file()
             |> run_check(MoxGlobalWithoutCleanup)

    assert issue.line_no == 2
  end

  test "reports setup :set_mox_from_context" do
    assert [issue] =
             """
             defmodule SomeTest do
               setup :set_mox_from_context
             end
             """
             |> to_source_file()
             |> run_check(MoxGlobalWithoutCleanup)

    assert issue.line_no == 2
  end

  test "points to the helper in its message" do
    assert [issue] =
             """
             defmodule SomeTest do
               setup :set_mox_global
             end
             """
             |> to_source_file()
             |> run_check(MoxGlobalWithoutCleanup)

    assert issue.message == """
           Mox can stay global briefly after this test exits and break the next test's stubs.
           Use `setup {MyApp.MoxModeHelpers, :set_global}` or `MyApp.MoxModeHelpers.set_global(%{})`,
           which restore private mode when the test exits.
           """
  end

  test "reports setup_all :set_mox_global" do
    assert [issue] =
             """
             defmodule SomeTest do
               setup_all :set_mox_global
             end
             """
             |> to_source_file()
             |> run_check(MoxGlobalWithoutCleanup)

    assert issue.line_no == 2
  end

  test "reports an imported set_mox_global/0" do
    assert [issue] =
             """
             defmodule SomeTest do
               import Mox

               test "renders" do
                 set_mox_global()
               end
             end
             """
             |> to_source_file()
             |> run_check(MoxGlobalWithoutCleanup)

    assert issue.line_no == 5
  end

  test "does not report the helper that restores private mode" do
    """
    defmodule SomeTest do
      setup {MyApp.MoxModeHelpers, :set_global}

      test "renders" do
        MyApp.MoxModeHelpers.set_global(%{})
      end
    end
    """
    |> to_source_file()
    |> run_check(MoxGlobalWithoutCleanup)
    |> refute_issues()
  end

  test "reports Req.Test.set_req_test_to_shared/0" do
    assert [issue] =
             """
             defmodule SomeTest do
               setup do
                 Req.Test.set_req_test_to_shared()
               end
             end
             """
             |> to_source_file()
             |> run_check(MoxGlobalWithoutCleanup)

    assert issue.line_no == 3
  end

  test "reports Req.Test.set_req_test_from_context/1" do
    assert [issue] =
             """
             defmodule SomeTest do
               setup context do
                 Req.Test.set_req_test_from_context(context)
               end
             end
             """
             |> to_source_file()
             |> run_check(MoxGlobalWithoutCleanup)

    assert issue.line_no == 3
  end

  test "reports setup {Req.Test, :set_req_test_to_shared}" do
    assert [issue] =
             """
             defmodule SomeTest do
               setup {Req.Test, :set_req_test_to_shared}
             end
             """
             |> to_source_file()
             |> run_check(MoxGlobalWithoutCleanup)

    assert issue.line_no == 2
  end

  test "reports setup :set_req_test_from_context in a list of setup callbacks" do
    assert [issue] =
             """
             defmodule SomeTest do
               setup [:verify_on_exit!, :set_req_test_from_context]
             end
             """
             |> to_source_file()
             |> run_check(MoxGlobalWithoutCleanup)

    assert issue.line_no == 2
  end

  test "reports Mox.set_mox_from_context/1 in a case template" do
    assert [issue] =
             """
             defmodule SomeCase do
               use ExUnit.CaseTemplate

               setup tags do
                 Mox.set_mox_from_context(tags)
               end
             end
             """
             |> to_source_file("test/support/some_case.ex")
             |> run_check(MoxGlobalWithoutCleanup)

    assert issue.line_no == 5
  end

  test "points Req.Test calls to the Req.Test helper in its message" do
    assert [issue] =
             """
             defmodule SomeTest do
               setup do
                 Req.Test.set_req_test_to_shared()
               end
             end
             """
             |> to_source_file()
             |> run_check(MoxGlobalWithoutCleanup)

    assert issue.message == """
           Req.Test can stay shared briefly after this test exits and break the next test's stubs.
           Use `setup {MyApp.ReqTestModeHelpers, :set_shared}`,
           which restores private mode when the test exits.
           """
  end

  test "does not report the helper that restores Req.Test private mode" do
    """
    defmodule SomeTest do
      setup {MyApp.ReqTestModeHelpers, :set_shared}

      test "renders" do
        MyApp.ReqTestModeHelpers.set_shared(%{})
      end
    end
    """
    |> to_source_file()
    |> run_check(MoxGlobalWithoutCleanup)
    |> refute_issues()
  end

  describe "with configured helper modules" do
    test "names the configured Mox helper in the message" do
      assert [issue] =
               """
               defmodule SomeTest do
                 setup :set_mox_global
               end
               """
               |> to_source_file()
               |> run_check(MoxGlobalWithoutCleanup, @params)

      assert issue.message == """
             Mox can stay global briefly after this test exits and break the next test's stubs.
             Use `setup {Acme.MoxSupport, :set_global}` or `Acme.MoxSupport.set_global(%{})`,
             which restore private mode when the test exits.
             """
    end

    test "names the configured Req.Test helper in the message" do
      assert [issue] =
               """
               defmodule SomeTest do
                 setup do
                   Req.Test.set_req_test_to_shared()
                 end
               end
               """
               |> to_source_file()
               |> run_check(MoxGlobalWithoutCleanup, @params)

      assert issue.message == """
             Req.Test can stay shared briefly after this test exits and break the next test's stubs.
             Use `setup {Acme.ReqSupport, :set_shared}`,
             which restores private mode when the test exits.
             """
    end

    test "no longer names the default helpers" do
      issues =
        """
        defmodule SomeTest do
          setup :set_mox_global
          setup :set_req_test_to_shared
        end
        """
        |> to_source_file()
        |> run_check(MoxGlobalWithoutCleanup, @params)

      assert [first, second] = Enum.sort_by(issues, & &1.line_no)
      refute first.message =~ "MyApp.MoxModeHelpers"
      refute second.message =~ "MyApp.ReqTestModeHelpers"
    end
  end
end
