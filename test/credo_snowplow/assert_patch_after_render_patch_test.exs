defmodule CredoSnowplow.AssertPatchAfterRenderPatchTest do
  use Credo.Test.Case

  alias CredoSnowplow.AssertPatchAfterRenderPatch

  test "accepts an immediate drain with the same path" do
    """
    defmodule NavTest do
      test "drains" do
        render_patch(view, "/a")
        assert_patch(view, "/a")
        view |> element("button") |> render_click()
        assert_patch(view, "/a")
      end
    end
    """
    |> to_source_file()
    |> run_check(AssertPatchAfterRenderPatch)
    |> refute_issues()
  end

  test "accepts an immediate piped drain" do
    """
    defmodule NavTest do
      test "drains" do
        html = view |> render_patch(~p"/a/\#{id}")
        view |> assert_patch(~p"/a/\#{id}")
        assert_patch(view)
      end
    end
    """
    |> to_source_file()
    |> run_check(AssertPatchAfterRenderPatch)
    |> refute_issues()
  end

  test "accepts a drain inside a private helper" do
    """
    defmodule NavTest do
      defp open(view, path) do
        html = render_patch(view, path)
        assert_patch(view, path)
        html
      end
    end
    """
    |> to_source_file()
    |> run_check(AssertPatchAfterRenderPatch)
    |> refute_issues()
  end

  test "accepts a drain inside a do block" do
    """
    defmodule NavTest do
      test "drains under a mock" do
        with_mock Client, [:passthrough], list: fn _ -> {:ok, []} end do
          render_patch(view, path)
          assert_patch(view, path)
          render_click(view, "go")
          assert_patch(view, path)
        end
      end
    end
    """
    |> to_source_file()
    |> run_check(AssertPatchAfterRenderPatch)
    |> refute_issues()
  end

  test "accepts a later assert_patch with a different path" do
    """
    defmodule NavTest do
      test "normalizes" do
        render_patch(view, "/a?x=1")
        assert_patch(view, "/a")
      end
    end
    """
    |> to_source_file()
    |> run_check(AssertPatchAfterRenderPatch)
    |> refute_issues()
  end

  test "accepts an assert_patch on another view" do
    """
    defmodule NavTest do
      test "two views" do
        render_patch(view, "/a")
        assert_patch(other)
      end
    end
    """
    |> to_source_file()
    |> run_check(AssertPatchAfterRenderPatch)
    |> refute_issues()
  end

  test "accepts render_patch and assert_patch in separate tests" do
    """
    defmodule NavTest do
      test "patches" do
        render_patch(view, "/a")
      end

      test "asserts" do
        assert_patch(view)
      end
    end
    """
    |> to_source_file()
    |> run_check(AssertPatchAfterRenderPatch)
    |> refute_issues()
  end

  test "reports a bare assert_patch right after render_patch" do
    assert [issue] =
             """
             defmodule NavTest do
               test "strips params" do
                 render_patch(view, "/a?x=1")

                 assert_patch(view)
               end
             end
             """
             |> to_source_file()
             |> run_check(AssertPatchAfterRenderPatch)

    assert issue.check == AssertPatchAfterRenderPatch
    assert issue.category == :warning
    assert issue.line_no == 5
    assert issue.message =~ "render_patch"
  end

  test "reports a bare assert_patch after an event" do
    """
    defmodule NavTest do
      test "submits" do
        render_patch(view, "/a?confirm=1")
        view |> form("#f", %{}) |> render_submit()
        assert_patch(view)
      end
    end
    """
    |> to_source_file()
    |> run_check(AssertPatchAfterRenderPatch)
    |> assert_issue()
  end

  test "reports a same-path assert_patch after an event" do
    assert [issue] =
             """
             defmodule NavTest do
               test "confirms" do
                 render_patch(page, path)
                 page |> element("#confirm") |> render_click()
                 assert_patch(page, path)
               end
             end
             """
             |> to_source_file()
             |> run_check(AssertPatchAfterRenderPatch)

    assert issue.line_no == 5
  end

  test "reports a stale assert_patch inside a do block" do
    """
    defmodule NavTest do
      test "under a mock" do
        with_mock Client, [:passthrough], list: fn _ -> {:ok, []} end do
          render_patch(view, path)
          render_click(view, "go")
          assert_patch(view, path)
        end
      end
    end
    """
    |> to_source_file()
    |> run_check(AssertPatchAfterRenderPatch)
    |> assert_issue()
  end

  test "reports a bare assert_patch with a timeout" do
    """
    defmodule NavTest do
      test "waits" do
        render_patch(view, "/a")
        render_click(view, "go")
        assert_patch(view, 500)
      end
    end
    """
    |> to_source_file()
    |> run_check(AssertPatchAfterRenderPatch)
    |> assert_issue()
  end

  test "reports a same-path assert_patch with a timeout" do
    """
    defmodule NavTest do
      test "waits" do
        render_patch(view, "/a")
        render_click(view, "go")
        assert_patch(view, "/a", 500)
      end
    end
    """
    |> to_source_file()
    |> run_check(AssertPatchAfterRenderPatch)
    |> assert_issue()
  end

  test "reports a piped render_patch and a piped assert_patch" do
    """
    defmodule NavTest do
      test "pipes" do
        view |> render_patch("/a")
        render_click(view, "go")
        view |> assert_patch()
      end
    end
    """
    |> to_source_file()
    |> run_check(AssertPatchAfterRenderPatch)
    |> assert_issue()
  end

  test "reports a render_patch spread over several lines" do
    assert [issue] =
             """
             defmodule NavTest do
               test "multi-line" do
                 render_patch(
                   view,
                   ~p"/a/\#{id}?x=1"
                 )

                 assert_patch(view)
               end
             end
             """
             |> to_source_file()
             |> run_check(AssertPatchAfterRenderPatch)

    assert issue.line_no == 8
  end

  test "reports only the first assert_patch that takes the stale notification" do
    assert [issue] =
             """
             defmodule NavTest do
               test "twice" do
                 render_patch(view, "/a")
                 render_click(view, "go")
                 assert_patch(view)
                 render_click(view, "again")
                 assert_patch(view)
               end
             end
             """
             |> to_source_file()
             |> run_check(AssertPatchAfterRenderPatch)

    assert issue.line_no == 5
  end
end
