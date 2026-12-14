defmodule CredoSnowplow.ShortBarrierTimeoutTest do
  use Credo.Test.Case

  alias CredoSnowplow.ShortBarrierTimeout

  test "uses the custom millisecond cutoff for attributes, literals and piped helpers" do
    source = """
    defmodule Example do
      @wait 249
      assert_receive :done, @wait
      assert_redirect(view, "/ok", 250)
      view |> wait_async(251)
      view |> wait_async(249)
    end
    """

    issues =
      source |> to_source_file() |> run_check(ShortBarrierTimeout, min_timeout: 250, render_async_helper: :wait_async)

    assert [%{line_no: 3}, %{line_no: 6}] = issues
    assert Enum.all?(issues, &String.contains?(&1.message, "250 ms"))
  end

  test "can require more than the default minimum" do
    "render_async(view, 1_000)"
    |> to_source_file()
    |> run_check(ShortBarrierTimeout, min_timeout: 2_000)
    |> assert_issue()
  end

  test "accepts barriers that use the default timeout" do
    """
    defmodule BarrierTest do
      test "waits" do
        assert_receive {:done, _}
        assert_redirect(view)
        assert_patch(view, "/path")
        assert_push_event(view, "saved", %{})
        render_async!(view)
      end
    end
    """
    |> to_source_file()
    |> run_check(ShortBarrierTimeout, render_async_helper: :render_async!)
    |> refute_issues()
  end

  test "accepts timeouts of at least 1_000 ms" do
    """
    defmodule BarrierTest do
      @timeout 2_000

      test "waits" do
        assert_receive {:done, _}, 1_000
        assert_receive {:done, _}, @timeout
        assert_redirect(view, "/next", 5_000)
        assert_push_event(view, "saved", %{}, 1_000)
        render_async!(view, 5_000)
      end
    end
    """
    |> to_source_file()
    |> run_check(ShortBarrierTimeout, render_async_helper: :render_async!)
    |> refute_issues()
  end

  test "accepts short refute windows" do
    """
    defmodule BarrierTest do
      test "waits" do
        refute_receive {:done, _}, 50
        refute_push_event(view, "saved", %{}, 50)
      end
    end
    """
    |> to_source_file()
    |> run_check(ShortBarrierTimeout)
    |> refute_issues()
  end

  test "accepts a short barrier inside assert_raise that expects nothing to arrive" do
    """
    defmodule BarrierTest do
      test "does not patch" do
        assert_raise ArgumentError, ~r/but got none/, fn -> assert_patch(view, 50) end
      end
    end
    """
    |> to_source_file()
    |> run_check(ShortBarrierTimeout)
    |> refute_issues()
  end

  test "accepts an assert_receive failure message after a long timeout" do
    """
    defmodule BarrierTest do
      test "waits" do
        assert_receive {:done, _}, 2_000, "never finished"
      end
    end
    """
    |> to_source_file()
    |> run_check(ShortBarrierTimeout)
    |> refute_issues()
  end

  test "accepts a module attribute that is not an integer" do
    """
    defmodule BarrierTest do
      @timeout Application.compile_env(:my_app, :timeout)

      test "waits" do
        assert_receive {:done, _}, @timeout
      end
    end
    """
    |> to_source_file()
    |> run_check(ShortBarrierTimeout)
    |> refute_issues()
  end

  test "reports a short literal on assert_receive" do
    assert [issue] =
             """
             defmodule BarrierTest do
               test "waits" do
                 assert_receive {:done, _}, 500
               end
             end
             """
             |> to_source_file()
             |> run_check(ShortBarrierTimeout)

    assert issue.check == ShortBarrierTimeout
    assert issue.category == :warning
    assert issue.line_no == 3
    assert issue.message == "Barrier timeout of 500 ms is below 1000 ms; use the default or at least 1000"
  end

  test "reports a short literal on assert_receive with a failure message" do
    """
    defmodule BarrierTest do
      test "waits" do
        assert_receive {:done, _}, 100, "never finished"
      end
    end
    """
    |> to_source_file()
    |> run_check(ShortBarrierTimeout)
    |> assert_issue()
  end

  test "reports a short same-file module attribute" do
    issues =
      """
      defmodule BarrierTest do
        @timeout 500

        test "waits" do
          assert_receive {:done, _}, @timeout
          assert_receive {:done, _}, @timeout
        end
      end
      """
      |> to_source_file()
      |> run_check(ShortBarrierTimeout)

    assert [first, second] = Enum.sort_by(issues, & &1.line_no)
    assert first.line_no == 5
    assert second.line_no == 6
  end

  test "reports a short literal on assert_redirect" do
    """
    defmodule BarrierTest do
      test "waits" do
        assert_redirect(view, "/next", 200)
      end
    end
    """
    |> to_source_file()
    |> run_check(ShortBarrierTimeout)
    |> assert_issue()
  end

  test "reports a short literal on assert_patch" do
    """
    defmodule BarrierTest do
      test "waits" do
        assert_patch(view, 200)
      end
    end
    """
    |> to_source_file()
    |> run_check(ShortBarrierTimeout)
    |> assert_issue()
  end

  test "reports a short literal on assert_push_event" do
    """
    defmodule BarrierTest do
      test "waits" do
        assert_push_event(view, "saved", %{ok: false}, 500)
      end
    end
    """
    |> to_source_file()
    |> run_check(ShortBarrierTimeout)
    |> assert_issue()
  end

  test "reports a short literal on assert_push_event in a pipe" do
    """
    defmodule BarrierTest do
      test "waits" do
        view |> assert_push_event("saved", %{ok: false}, 500)
      end
    end
    """
    |> to_source_file()
    |> run_check(ShortBarrierTimeout)
    |> assert_issue()
  end

  test "reports a short literal on render_async" do
    """
    defmodule BarrierTest do
      test "waits" do
        render_async(view, 100)
      end
    end
    """
    |> to_source_file()
    |> run_check(ShortBarrierTimeout)
    |> assert_issue()
  end

  test "reports a short literal on render_async!" do
    """
    defmodule BarrierTest do
      test "waits" do
        render_async!(view, 25)
      end
    end
    """
    |> to_source_file()
    |> run_check(ShortBarrierTimeout, render_async_helper: :render_async!)
    |> assert_issue()
  end

  describe "with a configured render_async helper" do
    test "reports a short literal on the configured helper" do
      assert [issue] =
               """
               defmodule BarrierTest do
                 test "waits" do
                   await_async!(view, 25)
                 end
               end
               """
               |> to_source_file()
               |> run_check(ShortBarrierTimeout, render_async_helper: :await_async!)

      assert issue.line_no == 3
    end

    test "reports a short literal on the configured helper in a pipe" do
      """
      defmodule BarrierTest do
        test "waits" do
          view |> await_async!(25)
        end
      end
      """
      |> to_source_file()
      |> run_check(ShortBarrierTimeout, render_async_helper: :await_async!)
      |> assert_issue()
    end

    test "ignores an unconfigured helper" do
      """
      defmodule BarrierTest do
        test "waits" do
          render_async!(view, 25)
        end
      end
      """
      |> to_source_file()
      |> run_check(ShortBarrierTimeout, render_async_helper: :await_async!)
      |> refute_issues()
    end
  end
end
