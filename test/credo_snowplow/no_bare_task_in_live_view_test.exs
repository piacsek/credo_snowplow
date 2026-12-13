defmodule CredoSnowplow.NoBareTaskInLiveViewTest do
  use Credo.Test.Case

  alias CredoSnowplow.NoBareTaskInLiveView

  @params [task_helpers: [:run_later]]

  test "reports a supervisor task started from a LiveView mount" do
    assert [issue] =
             """
             defmodule MyAppWeb.PageLive do
               use MyAppWeb, :live_view

               def mount(_params, _session, socket) do
                 pid = self()

                 MyAppWeb.TaskSupervisor.start_background(fn ->
                   send(pid, {:loaded, load()})
                 end)

                 {:ok, socket}
               end
             end
             """
             |> to_source_file()
             |> run_check(NoBareTaskInLiveView, task_helpers: [:start_background])

    assert issue.check == NoBareTaskInLiveView
    assert issue.category == :warning
    assert issue.line_no == 7

    assert issue.message ==
             "LiveViews and LiveComponents must not start bare tasks. " <>
               "Use start_async/3 or assign_async/3 so tests can await the work."
  end

  test "reports Task.start in a LiveComponent" do
    assert [issue] =
             """
             defmodule MyAppWeb.FormComponent do
               use MyAppWeb, :live_component

               def handle_event("save", _params, socket) do
                 Task.start(fn -> save() end)
                 {:noreply, socket}
               end
             end
             """
             |> to_source_file()
             |> run_check(NoBareTaskInLiveView)

    assert issue.check == NoBareTaskInLiveView
    assert issue.line_no == 5
  end

  test "reports Task.async in a module that uses Phoenix.LiveView directly" do
    assert [issue] =
             """
             defmodule MyAppWeb.AccountLive do
               use Phoenix.LiveView

               def handle_info(:fetch, socket) do
                 task = Task.async(fn -> fetch() end)
                 {:noreply, assign(socket, :task, task)}
               end
             end
             """
             |> to_source_file()
             |> run_check(NoBareTaskInLiveView)

    assert issue.check == NoBareTaskInLiveView
    assert issue.line_no == 5
  end

  test "reports Task.Supervisor.start_child and Task.Supervisor.async_nolink" do
    issues =
      """
      defmodule MyAppWeb.ReportLive do
        use MyAppWeb, :live_view

        def handle_event("run", _params, socket) do
          Task.Supervisor.start_child(MyApp.TaskSupervisor, fn -> run() end)
          Task.Supervisor.async_nolink(MyApp.TaskSupervisor, fn -> run() end)
          {:noreply, socket}
        end
      end
      """
      |> to_source_file()
      |> run_check(NoBareTaskInLiveView)

    assert [first, second] = Enum.sort_by(issues, & &1.line_no)
    assert first.line_no == 5
    assert second.line_no == 6
  end

  test "reports a custom task helper" do
    assert [issue] =
             """
             defmodule MyAppWeb.PageLive do
               use MyAppWeb, :live_view

               def mount(_params, _session, socket) do
                 Acme.Jobs.run_later(fn -> load() end)
                 {:ok, socket}
               end
             end
             """
             |> to_source_file()
             |> run_check(NoBareTaskInLiveView, @params)

    assert issue.check == NoBareTaskInLiveView
    assert issue.line_no == 5
  end

  test "does not report an unconfigured task helper when custom task helpers are given" do
    """
    defmodule MyAppWeb.PageLive do
      use MyAppWeb, :live_view

      def mount(_params, _session, socket) do
        MyAppWeb.TaskSupervisor.start_background(fn -> load() end)
        {:ok, socket}
      end
    end
    """
    |> to_source_file()
    |> run_check(NoBareTaskInLiveView, @params)
    |> refute_issues()
  end

  test "does not report start_async or assign_async" do
    """
    defmodule MyAppWeb.PageLive do
      use MyAppWeb, :live_view

      def mount(_params, _session, socket) do
        socket =
          socket
          |> start_async(:templates, fn -> load() end)
          |> assign_async(:count, fn -> {:ok, %{count: 1}} end)

        {:ok, socket}
      end
    end
    """
    |> to_source_file()
    |> run_check(NoBareTaskInLiveView)
    |> refute_issues()
  end

  test "does not report tasks in modules that are not LiveViews or LiveComponents" do
    """
    defmodule MyApp.Worker do
      use Oban.Worker

      def perform(_job) do
        Task.start(fn -> run() end)
        :ok
      end
    end
    """
    |> to_source_file()
    |> run_check(NoBareTaskInLiveView)
    |> refute_issues()
  end

  describe "render_async_helper" do
    test "names a custom helper in the message" do
      assert [issue] =
               """
               defmodule MyAppWeb.PageLive do
                 use MyAppWeb, :live_view

                 def mount(_params, _session, socket) do
                   Task.start(fn -> load() end)
                   {:ok, socket}
                 end
               end
               """
               |> to_source_file()
               |> run_check(NoBareTaskInLiveView, render_async_helper: :await_async!)

      assert issue.message ==
               "LiveViews and LiveComponents must not start bare tasks. " <>
                 "Use start_async/3 or assign_async/3 so tests can await the work with await_async!/2."
    end

    test "no longer names render_async! once a custom one is given" do
      assert [issue] =
               """
               defmodule MyAppWeb.PageLive do
                 use MyAppWeb, :live_view

                 def mount(_params, _session, socket) do
                   Task.start(fn -> load() end)
                   {:ok, socket}
                 end
               end
               """
               |> to_source_file()
               |> run_check(NoBareTaskInLiveView, render_async_helper: :await_async!)

      refute issue.message =~ "render_async!"
    end
  end
end
