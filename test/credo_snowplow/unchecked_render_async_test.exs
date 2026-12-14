defmodule CredoSnowplow.UncheckedRenderAsyncTest do
  use Credo.Test.Case

  alias CredoSnowplow.UncheckedRenderAsync

  @message "`render_async` can hide async task failures. Check the result for failures after waiting."

  test "accepts a render_async!/1" do
    """
    defmodule LiveTest do
      test "waits" do
        render_async!(view)
      end
    end
    """
    |> to_source_file()
    |> run_check(UncheckedRenderAsync)
    |> refute_issues()
  end

  test "accepts a render_async!/1 at the end of a pipe" do
    """
    defmodule LiveTest do
      test "waits" do
        view |> render_async!()
      end
    end
    """
    |> to_source_file()
    |> run_check(UncheckedRenderAsync)
    |> refute_issues()
  end

  test "accepts a fully-qualified render_async/1 as the escape hatch" do
    """
    defmodule LiveTest do
      test "means to leave the failure in place" do
        Phoenix.LiveViewTest.render_async(view)
      end
    end
    """
    |> to_source_file()
    |> run_check(UncheckedRenderAsync)
    |> refute_issues()
  end

  test "does not report an import that only names the function" do
    """
    defmodule LiveTest do
      import Phoenix.LiveViewTest, only: [render_async: 1]
    end
    """
    |> to_source_file()
    |> run_check(UncheckedRenderAsync)
    |> refute_issues()
  end

  test "accepts a render_async/1 piped from an element" do
    """
    defmodule LiveTest do
      test "waits on an element" do
        view |> element("#panel") |> render_async()
      end
    end
    """
    |> to_source_file()
    |> run_check(UncheckedRenderAsync)
    |> refute_issues()
  end

  test "accepts a render_async/1 called on an element" do
    """
    defmodule LiveTest do
      test "waits on an element" do
        render_async(element(view, "#panel"))
      end
    end
    """
    |> to_source_file()
    |> run_check(UncheckedRenderAsync)
    |> refute_issues()
  end

  test "reports a render_async/1 in a file with no Mox import" do
    assert [issue] =
             """
             defmodule LiveTest do
               test "waits" do
                 render_async(view)
               end
             end
             """
             |> to_source_file()
             |> run_check(UncheckedRenderAsync)

    assert issue.check == UncheckedRenderAsync
    assert issue.category == :warning
    assert issue.line_no == 3
    assert issue.message == @message
  end

  test "reports a render_async/2 with a timeout" do
    """
    defmodule LiveTest do
      test "waits" do
        render_async(view, 5_000)
      end
    end
    """
    |> to_source_file()
    |> run_check(UncheckedRenderAsync)
    |> assert_issue()
  end

  test "reports a render_async/1 at the end of a pipe from the view" do
    """
    defmodule LiveTest do
      test "waits" do
        view |> render_async()
      end
    end
    """
    |> to_source_file()
    |> run_check(UncheckedRenderAsync)
    |> assert_issue()
  end

  test "reports a render_async/1 piped into another call in a support helper" do
    """
    defmodule LiveViewTestHelpers do
      def assert_text(view, id) do
        view |> render_async() |> get_text(id)
      end
    end
    """
    |> to_source_file("test/support/live_view_test_helpers.ex")
    |> run_check(UncheckedRenderAsync)
    |> assert_issue()
  end

  test "reports a render_async piped without parentheses" do
    """
    defmodule LiveTest do
      test "waits" do
        view |> render_async
      end
    end
    """
    |> to_source_file()
    |> run_check(UncheckedRenderAsync)
    |> assert_issue()
  end

  test "reports a captured render_async/1" do
    """
    defmodule LiveTest do
      test "waits on each view" do
        Enum.map(views, &render_async/1)
      end
    end
    """
    |> to_source_file()
    |> run_check(UncheckedRenderAsync)
    |> assert_issue()
  end

  test "reports a render_async/1 alongside a counted Mox expect" do
    """
    defmodule MockTest do
      import Mox

      test "waits" do
        expect(Mock, :list, 2, fn -> {:ok, []} end)
        render_async(view)
      end
    end
    """
    |> to_source_file()
    |> run_check(UncheckedRenderAsync)
    |> assert_issue()
  end

  test "reports every call" do
    issues =
      """
      defmodule LiveTest do
        test "waits twice" do
          render_async(view)
          render_async(view)
        end
      end
      """
      |> to_source_file()
      |> run_check(UncheckedRenderAsync)

    assert [first, second] = Enum.sort_by(issues, & &1.line_no)
    assert first.line_no == 3
    assert second.line_no == 4
  end

  describe "with a configured render_async helper" do
    test "names the configured helper in the message" do
      assert [issue] =
               """
               defmodule LiveTest do
                 test "waits" do
                   render_async(view)
                 end
               end
               """
               |> to_source_file()
               |> run_check(UncheckedRenderAsync, render_async_helper: :await_async!)

      assert issue.message ==
               "`render_async` can hide async task failures. Use `await_async!` to check the result."
    end

    test "no longer names the default helper" do
      assert [issue] =
               """
               defmodule LiveTest do
                 test "waits" do
                   render_async(view)
                 end
               end
               """
               |> to_source_file()
               |> run_check(UncheckedRenderAsync, render_async_helper: :await_async!)

      refute issue.message =~ "render_async!"
    end

    test "accepts the configured helper" do
      """
      defmodule LiveTest do
        test "waits" do
          await_async!(view)
        end
      end
      """
      |> to_source_file()
      |> run_check(UncheckedRenderAsync, render_async_helper: :await_async!)
      |> refute_issues()
    end
  end

  test "a checked wrapper can share the Phoenix function name without hiding standard calls" do
    issues =
      """
      defmodule Checked do
        import Acme.Live, only: [render_async: 1]
        render_async(view)
        view |> render_async()
        Other.render_async(view)
      end
      defmodule Raw do
        import Phoenix.LiveViewTest
        render_async(view)
      end
      """
      |> to_source_file()
      |> run_check(UncheckedRenderAsync, render_async_helper: {Acme.Live, :render_async})

    assert [issue] = issues
    assert issue.line_no == 9
    assert issue.message =~ "Acme.Live.render_async"
  end
end
