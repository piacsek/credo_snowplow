defmodule CredoSnowplow.LiveViewEndsWithPendingExpectTest do
  use Credo.Test.Case

  alias CredoSnowplow.LiveViewEndsWithPendingExpect

  test "accepts a test that ends on live/2 in a file without Mox" do
    """
    defmodule PageTest do
      test "mounts" do
        {:ok, _view, _html} = live(conn, "/page")
      end
    end
    """
    |> to_source_file()
    |> run_check(LiveViewEndsWithPendingExpect)
    |> refute_issues()
  end

  test "accepts a test that ends on live/2 in a Mox file with no expect" do
    """
    defmodule PageTest do
      import Mox

      test "mounts" do
        stub(Mock, :page, fn -> :ok end)
        {:ok, _view, _html} = live(conn, "/page")
      end
    end
    """
    |> to_source_file()
    |> run_check(LiveViewEndsWithPendingExpect)
    |> refute_issues()
  end

  test "accepts a test that renders the view after live/2" do
    """
    defmodule PageTest do
      import Mox

      test "tracks the page" do
        expect(Mock, :page, fn -> :ok end)
        {:ok, view, _html} = live(conn, "/page")
        render(view)
      end
    end
    """
    |> to_source_file()
    |> run_check(LiveViewEndsWithPendingExpect)
    |> refute_issues()
  end

  test "accepts a test that ends on a refused mount" do
    """
    defmodule PageTest do
      import Mox

      test "redirects" do
        expect(Mock, :page, fn -> :ok end)
        assert {:error, {:redirect, _}} = live(conn, "/page")
      end
    end
    """
    |> to_source_file()
    |> run_check(LiveViewEndsWithPendingExpect)
    |> refute_issues()
  end

  test "reports a test that ends on a matched live/2" do
    assert [issue] =
             """
             defmodule PageTest do
               import Mox

               test "tracks the page" do
                 expect(Mock, :page, fn -> :ok end)
                 {:ok, _view, _html} = live(conn, "/page")
               end
             end
             """
             |> to_source_file()
             |> run_check(LiveViewEndsWithPendingExpect)

    assert issue.check == LiveViewEndsWithPendingExpect
    assert issue.category == :warning
    assert issue.line_no == 6
    assert issue.message =~ "render(view)"
  end

  test "reports a test that ends on an asserted live/2" do
    """
    defmodule PageTest do
      import Mox

      test "tracks the page" do
        expect(Mock, :page, fn -> :ok end)
        assert {:ok, _view, _html} = live(conn, "/page")
      end
    end
    """
    |> to_source_file()
    |> run_check(LiveViewEndsWithPendingExpect)
    |> assert_issue()
  end

  test "reports a test whose only expression is live/2 with a piped conn" do
    """
    defmodule PageTest do
      import Mox

      setup do
        Mock |> expect(:page, fn -> :ok end)
        :ok
      end

      test "tracks the page", %{conn: conn} do
        {:ok, _view, _html} = conn |> live("/page")
      end
    end
    """
    |> to_source_file()
    |> run_check(LiveViewEndsWithPendingExpect)
    |> assert_issue()
  end

  test "reports a test that ends on live_isolated" do
    """
    defmodule PageTest do
      import Mox

      test "tracks the page" do
        expect(Mock, :page, fn -> :ok end)
        {:ok, _view, _html} = live_isolated(conn, Page)
      end
    end
    """
    |> to_source_file()
    |> run_check(LiveViewEndsWithPendingExpect)
    |> assert_issue()
  end

  test "reports every test that ends on live/2" do
    issues =
      """
      defmodule PageTest do
        import Mox

        test "one" do
          expect(Mock, :page, fn -> :ok end)
          {:ok, _view, _html} = live(conn, "/one")
        end

        test "two" do
          {:ok, _view, _html} = live(conn, "/two")
        end
      end
      """
      |> to_source_file()
      |> run_check(LiveViewEndsWithPendingExpect)

    assert [first, second] = Enum.sort_by(issues, & &1.line_no)
    assert first.line_no == 6
    assert second.line_no == 10
  end
end
