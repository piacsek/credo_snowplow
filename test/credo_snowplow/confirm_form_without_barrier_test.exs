defmodule CredoSnowplow.ConfirmFormWithoutBarrierTest do
  use Credo.Test.Case

  alias CredoSnowplow.ConfirmFormWithoutBarrier

  @params [confirm_selector: "#approve-form", redirect_helper: :wait_for_redirect, patch_helper: :wait_for_patch]

  test "accepts a submit followed by await_redirect" do
    """
    defmodule ConfirmTest do
      test "confirms" do
        view |> form("#confirm-dialog-form", %{}) |> render_submit()
        await_redirect(view, "/admin/users")
        assert Repo.reload(user).disabled
      end
    end
    """
    |> to_source_file()
    |> run_check(ConfirmFormWithoutBarrier)
    |> refute_issues()
  end

  test "accepts a submit followed by a render" do
    """
    defmodule ConfirmTest do
      test "shows the error" do
        view
        |> form("#confirm-dialog-form", %{})
        |> render_submit()

        assert render(view) =~ "could not be deleted"
      end
    end
    """
    |> to_source_file()
    |> run_check(ConfirmFormWithoutBarrier)
    |> refute_issues()
  end

  test "accepts a submit followed by has_element?" do
    """
    defmodule ConfirmTest do
      test "shows the error" do
        view |> form("#confirm-dialog-form") |> render_submit()
        assert has_element?(view, "#error")
      end
    end
    """
    |> to_source_file()
    |> run_check(ConfirmFormWithoutBarrier)
    |> refute_issues()
  end

  test "accepts a submit followed by another event on the view" do
    """
    defmodule ConfirmTest do
      test "confirms twice" do
        view |> form("#confirm-dialog-form") |> render_submit()
        view |> element("#next") |> render_click()
        assert Repo.reload(user).disabled
      end
    end
    """
    |> to_source_file()
    |> run_check(ConfirmFormWithoutBarrier)
    |> refute_issues()
  end

  test "accepts a change event on the confirm form" do
    """
    defmodule ConfirmTest do
      test "validates" do
        view |> form("#confirm-dialog-form", %{}) |> render_change()
        {:ok, _view, _html} = live(conn, "/admin/users")
      end
    end
    """
    |> to_source_file()
    |> run_check(ConfirmFormWithoutBarrier)
    |> refute_issues()
  end

  test "accepts a submit on another form" do
    """
    defmodule ConfirmTest do
      test "saves" do
        view |> form("#user-form") |> render_submit()
        assert_redirect(view)
      end
    end
    """
    |> to_source_file()
    |> run_check(ConfirmFormWithoutBarrier)
    |> refute_issues()
  end

  test "accepts a helper that ends in a submit when its caller waits" do
    """
    defmodule ConfirmTest do
      test "confirms" do
        submit(view, "MATCH")
        await_redirect(view)
      end

      defp submit(view, value) do
        view
        |> form("#confirm-dialog-form", %{"confirm[confirm_value]" => value})
        |> render_submit()
      end
    end
    """
    |> to_source_file()
    |> run_check(ConfirmFormWithoutBarrier)
    |> refute_issues()
  end

  test "accepts a call to a same-file helper that renders" do
    """
    defmodule ConfirmTest do
      test "creates the link" do
        view |> form("#confirm-dialog-form") |> render_submit()
        assert made_link(view) =~ "https://"
      end

      defp made_link(view) do
        view |> element("#details-link") |> render()
      end
    end
    """
    |> to_source_file()
    |> run_check(ConfirmFormWithoutBarrier)
    |> refute_issues()
  end

  test "reports a remount after the submit" do
    assert [issue] =
             """
             defmodule ConfirmTest do
               test "confirms" do
                 view
                 |> form("#confirm-dialog-form", %{})
                 |> render_submit()

                 {:ok, _view, _html} = live(conn, "/admin/users")
                 assert Repo.reload(user).disabled
               end
             end
             """
             |> to_source_file()
             |> run_check(ConfirmFormWithoutBarrier)

    assert issue.check == ConfirmFormWithoutBarrier
    assert issue.category == :warning
    assert issue.line_no == 3
    assert issue.message =~ "render(view)"
  end

  test "reports a database read after the submit" do
    """
    defmodule ConfirmTest do
      test "confirms" do
        view |> form("#confirm-dialog-form") |> render_submit()
        assert Repo.reload(user).disabled
      end
    end
    """
    |> to_source_file()
    |> run_check(ConfirmFormWithoutBarrier)
    |> assert_issue()
  end

  test "reports an element lookup, which does not wait" do
    """
    defmodule ConfirmTest do
      test "confirms" do
        view |> form("#confirm-dialog-form") |> render_submit()
        button = element(view, "#next")
        assert Repo.reload(user).disabled
      end
    end
    """
    |> to_source_file()
    |> run_check(ConfirmFormWithoutBarrier)
    |> assert_issue()
  end

  test "reports a bare assert_redirect after the submit" do
    assert [issue] =
             """
             defmodule ConfirmTest do
               test "confirms" do
                 view |> form("#confirm-dialog-form") |> render_submit()
                 assert_redirect(view, "/admin/users")
               end
             end
             """
             |> to_source_file()
             |> run_check(ConfirmFormWithoutBarrier)

    assert issue.line_no == 3
    assert issue.message =~ "assert_redirect"
    refute issue.message =~ "await_redirect"
  end

  test "reports a bare assert_redirect with a long timeout" do
    """
    defmodule ConfirmTest do
      test "confirms" do
        view |> form("#confirm-dialog-form") |> render_submit()
        {path, _flash} = assert_redirect(view, 5_000)
      end
    end
    """
    |> to_source_file()
    |> run_check(ConfirmFormWithoutBarrier)
    |> assert_issue()
  end

  test "reports a bare assert_patch after the submit" do
    assert [issue] =
             """
             defmodule ConfirmTest do
               test "confirms" do
                 view |> form("#confirm-dialog-form") |> render_submit()
                 assert_patch(view)
               end
             end
             """
             |> to_source_file()
             |> run_check(ConfirmFormWithoutBarrier)

    refute issue.message =~ "await_patch"
  end

  test "reports a submit that ends the test" do
    assert [issue] =
             """
             defmodule ConfirmTest do
               test "confirms" do
                 {:ok, view, _html} = live(conn, "/admin/users")
                 view |> form("#confirm-dialog-form") |> render_submit()
               end
             end
             """
             |> to_source_file()
             |> run_check(ConfirmFormWithoutBarrier)

    assert issue.line_no == 4
  end

  test "reports a submit that ends a block closing the test" do
    assert [issue] =
             """
             defmodule ConfirmTest do
               test "confirms" do
                 with_mocks [{Storage, [], []}] do
                   {:ok, view, _html} = live(conn, "/admin/posts/1")
                   view |> form("#confirm-dialog-form") |> render_submit()
                 end
               end
             end
             """
             |> to_source_file()
             |> run_check(ConfirmFormWithoutBarrier)

    assert issue.line_no == 5
  end

  test "reports a test whose only expression is the submit" do
    """
    defmodule ConfirmTest do
      test "confirms", %{view: view} do
        view |> form("#confirm-dialog-form") |> render_submit()
      end
    end
    """
    |> to_source_file()
    |> run_check(ConfirmFormWithoutBarrier)
    |> assert_issue()
  end

  test "reports a nested submit wrapped in an assertion" do
    """
    defmodule ConfirmTest do
      test "confirms" do
        assert render_submit(form(view, "#confirm-dialog-form", %{})) =~ "Saving"
        assert Repo.reload(user).disabled
      end
    end
    """
    |> to_source_file()
    |> run_check(ConfirmFormWithoutBarrier)
    |> assert_issue()
  end

  test "reports a submit bound to a variable" do
    """
    defmodule ConfirmTest do
      test "confirms" do
        html = view |> form("#confirm-dialog-form") |> render_submit()
        assert Repo.reload(user).disabled
      end
    end
    """
    |> to_source_file()
    |> run_check(ConfirmFormWithoutBarrier)
    |> assert_issue()
  end

  test "reports a same-file submit helper followed by a bare assert_redirect" do
    assert [issue] =
             """
             defmodule ConfirmTest do
               test "confirms" do
                 submit(view, "MATCH")
                 assert_redirect(view, 5_000)
               end

               defp submit(view, value) do
                 view
                 |> form("#confirm-dialog-form", %{"confirm[confirm_value]" => value})
                 |> render_submit()
               end
             end
             """
             |> to_source_file()
             |> run_check(ConfirmFormWithoutBarrier)

    assert issue.line_no == 3
  end

  test "reports a same-file submit helper that ends the test" do
    """
    defmodule ConfirmTest do
      test "confirms" do
        submit(view)
      end

      defp submit(view) do
        view |> form("#confirm-dialog-form") |> render_submit()
      end
    end
    """
    |> to_source_file()
    |> run_check(ConfirmFormWithoutBarrier)
    |> assert_issue()
  end

  test "reports a helper that returns the view straight after the submit" do
    assert [issue] =
             """
             defmodule ConfirmTest do
               defp submit_confirm(view) do
                 view |> form("#confirm-dialog-form") |> render_submit()
                 view
               end
             end
             """
             |> to_source_file()
             |> run_check(ConfirmFormWithoutBarrier)

    assert issue.line_no == 3
  end

  test "reports a submit that ends a with_mocks block followed by a database read" do
    assert [issue] =
             """
             defmodule ConfirmTest do
               test "confirms" do
                 with_mocks [{Storage, [], []}] do
                   {:ok, view, _html} = live(conn, "/admin/posts/1")
                   view |> form("#confirm-dialog-form") |> render_submit()
                 end

                 assert Repo.reload(user).disabled
               end
             end
             """
             |> to_source_file()
             |> run_check(ConfirmFormWithoutBarrier)

    assert issue.line_no == 5
  end

  test "reports a submit that ends an if block followed by a database read" do
    assert [issue] =
             """
             defmodule ConfirmTest do
               test "confirms" do
                 if confirm? do
                   view |> form("#confirm-dialog-form") |> render_submit()
                 end

                 assert Repo.reload(user).disabled
               end
             end
             """
             |> to_source_file()
             |> run_check(ConfirmFormWithoutBarrier)

    assert issue.line_no == 4
  end

  test "reports a submit that ends a case clause followed by a database read" do
    """
    defmodule ConfirmTest do
      test "confirms" do
        case mode do
          :confirm ->
            {:ok, view, _html} = live(conn, "/admin/x")
            view |> form("#confirm-dialog-form") |> render_submit()

          _other ->
            :ok
        end

        assert Repo.reload(user).disabled
      end
    end
    """
    |> to_source_file()
    |> run_check(ConfirmFormWithoutBarrier)
    |> assert_issue()
  end

  test "reports a submit that ends a fn passed to a call followed by a database read" do
    """
    defmodule ConfirmTest do
      test "confirms" do
        Enum.each(views, fn view ->
          view |> form("#confirm-dialog-form") |> render_submit()
        end)

        assert Repo.reload(user).disabled
      end
    end
    """
    |> to_source_file()
    |> run_check(ConfirmFormWithoutBarrier)
    |> assert_issue()
  end

  test "accepts a submit that ends a with_mocks block followed by a barrier" do
    """
    defmodule ConfirmTest do
      test "confirms" do
        with_mocks [{Storage, [], []}] do
          {:ok, view, _html} = live(conn, "/admin/posts/1")
          view |> form("#confirm-dialog-form") |> render_submit()
          await_redirect(view)
        end

        assert Repo.reload(user).disabled
      end
    end
    """
    |> to_source_file()
    |> run_check(ConfirmFormWithoutBarrier)
    |> refute_issues()
  end

  test "accepts a submit helper defined inside a describe block" do
    """
    defmodule ConfirmTest do
      describe "confirm" do
        defp submit_confirm(view) do
          view |> form("#confirm-dialog-form") |> render_submit()
        end

        defp confirm_view(conn) do
          {:ok, view, _html} = live(conn, "/admin/x")
          view
        end

        test "confirms" do
          submit_confirm(view)
          await_redirect(view)
        end
      end
    end
    """
    |> to_source_file()
    |> run_check(ConfirmFormWithoutBarrier)
    |> refute_issues()
  end

  test "reports a same-file helper that remounts before rendering" do
    """
    defmodule ConfirmTest do
      test "confirms" do
        view |> form("#confirm-dialog-form") |> render_submit()
        reload(conn)
        assert Repo.reload(user).disabled
      end

      defp reload(conn) do
        {:ok, view, _html} = live(conn, "/admin/x")
        render_async(view)
      end
    end
    """
    |> to_source_file()
    |> run_check(ConfirmFormWithoutBarrier)
    |> assert_issue()
  end

  test "reports every unguarded submit" do
    issues =
      """
      defmodule ConfirmTest do
        test "confirms twice" do
          view |> form("#confirm-dialog-form") |> render_submit()
          {:ok, view, _html} = live(conn, "/a")
          view |> form("#confirm-dialog-form") |> render_submit()
          {:ok, _view, _html} = live(conn, "/b")
        end
      end
      """
      |> to_source_file()
      |> run_check(ConfirmFormWithoutBarrier)

    assert [first, second] = Enum.sort_by(issues, & &1.line_no)
    assert first.line_no == 3
    assert second.line_no == 5
  end

  test "reports a database read after a submit split over two statements" do
    """
    defmodule ConfirmTest do
      test "confirms" do
        form = form(view, "#confirm-dialog-form", %{})
        render_submit(form)
        Repo.get!(Post, post.id)
      end
    end
    """
    |> to_source_file()
    |> run_check(ConfirmFormWithoutBarrier)
    |> assert_issue(fn issue -> assert issue.line_no == 4 end)
  end

  test "accepts a submit split over two statements followed by a render" do
    """
    defmodule ConfirmTest do
      test "confirms" do
        form = form(view, "#confirm-dialog-form", %{})
        render_submit(form)
        assert render(view) =~ "deleted"
      end
    end
    """
    |> to_source_file()
    |> run_check(ConfirmFormWithoutBarrier)
    |> refute_issues()
  end

  test "accepts a submit of a variable rebound to another form" do
    """
    defmodule ConfirmTest do
      test "confirms" do
        form = form(view, "#confirm-dialog-form", %{})
        form = form(view, "#other-form", %{})
        render_submit(form)
        Repo.get!(Post, post.id)
      end
    end
    """
    |> to_source_file()
    |> run_check(ConfirmFormWithoutBarrier)
    |> refute_issues()
  end

  test "accepts a submit of another form that only mentions the confirm form variable" do
    """
    defmodule ConfirmTest do
      test "searches" do
        form = form(view, "#confirm-dialog-form", %{})
        render(view)
        view |> form("#search", %{q: form.selector}) |> render_submit()
        Repo.get!(Post, 1)
      end
    end
    """
    |> to_source_file()
    |> run_check(ConfirmFormWithoutBarrier)
    |> refute_issues()
  end

  test "reports a database read after a helper that submits a confirm form built in an earlier statement" do
    """
    defmodule ConfirmTest do
      test "confirms" do
        confirm(view)
        Repo.get!(Post, 1)
      end

      defp confirm(view) do
        form = form(view, "#confirm-dialog-form", %{})
        render_submit(form)
      end
    end
    """
    |> to_source_file()
    |> run_check(ConfirmFormWithoutBarrier)
    |> assert_issue(fn issue -> assert issue.line_no == 3 end)
  end

  describe "with a configured form and wait helpers" do
    test "reports a database read after a submit of the configured form" do
      assert [issue] =
               """
               defmodule ConfirmTest do
                 test "confirms" do
                   view |> form("#approve-form") |> render_submit()
                   assert Repo.reload(user).disabled
                 end
               end
               """
               |> to_source_file()
               |> run_check(ConfirmFormWithoutBarrier, @params)

      assert issue.line_no == 3

      assert issue.message ==
               "A `#approve-form` submit only queues the action. Call `wait_for_redirect(view)` " <>
                 "or `render(view)` before reading the database, asserting jobs or remounting."
    end

    test "no longer reports a submit of the default form" do
      """
      defmodule ConfirmTest do
        test "confirms" do
          view |> form("#confirm-dialog-form") |> render_submit()
          assert Repo.reload(user).disabled
        end
      end
      """
      |> to_source_file()
      |> run_check(ConfirmFormWithoutBarrier, @params)
      |> refute_issues()
    end

    test "names the configured helpers after a bare navigation assert" do
      assert [issue] =
               """
               defmodule ConfirmTest do
                 test "confirms" do
                   view |> form("#approve-form") |> render_submit()
                   assert_patch(view)
                 end
               end
               """
               |> to_source_file()
               |> run_check(ConfirmFormWithoutBarrier, @params)

      assert issue.message ==
               "A bare `assert_redirect`/`assert_patch` after a `#approve-form` submit only waits for its timeout. " <>
                 "Use `wait_for_redirect` or `wait_for_patch`."
    end

    test "names the configured form and helper when the test ends on the submit" do
      assert [issue] =
               """
               defmodule ConfirmTest do
                 test "confirms" do
                   view |> form("#approve-form") |> render_submit()
                 end
               end
               """
               |> to_source_file()
               |> run_check(ConfirmFormWithoutBarrier, @params)

      assert issue.message ==
               "The test ends on a `#approve-form` submit, so the action runs after the test. " <>
                 "Call `wait_for_redirect(view)` or `render(view)` first."
    end

    test "accepts the configured redirect helper as a barrier" do
      """
      defmodule ConfirmTest do
        test "confirms" do
          view |> form("#approve-form") |> render_submit()
          wait_for_redirect(view, "/admin/users")
          assert Repo.reload(user).disabled
        end
      end
      """
      |> to_source_file()
      |> run_check(ConfirmFormWithoutBarrier, @params)
      |> refute_issues()
    end

    test "accepts the configured patch helper as a barrier" do
      """
      defmodule ConfirmTest do
        test "confirms" do
          view |> form("#approve-form") |> render_submit()
          wait_for_patch(view)
          assert Repo.reload(user).disabled
        end
      end
      """
      |> to_source_file()
      |> run_check(ConfirmFormWithoutBarrier, @params)
      |> refute_issues()
    end

    test "no longer accepts the default redirect helper as a barrier" do
      """
      defmodule ConfirmTest do
        test "confirms" do
          view |> form("#approve-form") |> render_submit()
          await_redirect(view, "/admin/users")
          assert Repo.reload(user).disabled
        end
      end
      """
      |> to_source_file()
      |> run_check(ConfirmFormWithoutBarrier, @params)
      |> assert_issue()
    end

    test "no longer accepts the default patch helper as a barrier" do
      """
      defmodule ConfirmTest do
        test "confirms" do
          view |> form("#approve-form") |> render_submit()
          await_patch(view)
          assert Repo.reload(user).disabled
        end
      end
      """
      |> to_source_file()
      |> run_check(ConfirmFormWithoutBarrier, @params)
      |> assert_issue()
    end
  end

  test "accepts a submit followed by a configured render_async helper" do
    """
    defmodule ConfirmTest do
      test "confirms" do
        view |> form("#confirm-dialog-form") |> render_submit()
        render_async!(view)
        assert Repo.reload(user).disabled
      end
    end
    """
    |> to_source_file()
    |> run_check(ConfirmFormWithoutBarrier, render_async_helper: :render_async!)
    |> refute_issues()
  end

  describe "with a configured render_async helper" do
    test "accepts the configured helper as a barrier" do
      """
      defmodule ConfirmTest do
        test "confirms" do
          view |> form("#confirm-dialog-form") |> render_submit()
          await_async!(view)
          assert Repo.reload(user).disabled
        end
      end
      """
      |> to_source_file()
      |> run_check(ConfirmFormWithoutBarrier, render_async_helper: :await_async!)
      |> refute_issues()
    end

    test "ignores an unconfigured helper as a barrier" do
      """
      defmodule ConfirmTest do
        test "confirms" do
          view |> form("#confirm-dialog-form") |> render_submit()
          render_async!(view)
          assert Repo.reload(user).disabled
        end
      end
      """
      |> to_source_file()
      |> run_check(ConfirmFormWithoutBarrier, render_async_helper: :await_async!)
      |> assert_issue()
    end
  end
end
