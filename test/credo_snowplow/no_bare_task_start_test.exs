defmodule CredoSnowplow.NoBareTaskStartTest do
  use Credo.Test.Case

  alias CredoSnowplow.NoBareTaskStart

  @params [task_helper_module: Acme.Jobs, task_helper: :run_later]

  test "it should report Task.start/1" do
    assert [issue] =
             """
             defmodule SomePlug do
               def call(conn, _opts) do
                 Task.start(fn -> touch(conn) end)
                 conn
               end
             end
             """
             |> to_source_file()
             |> run_check(NoBareTaskStart)

    assert issue.check == NoBareTaskStart
    assert issue.category == :warning
    assert issue.line_no == 3
    assert issue.message =~ "Task.Supervisor"
    refute issue.message =~ "MyApp"
  end

  test "does not infer a function on a custom supervisor" do
    assert [issue] =
             "Task.start(fn -> :ok end)"
             |> to_source_file()
             |> run_check(NoBareTaskStart, task_helper_module: Acme.Jobs)

    refute issue.message =~ "Acme.Jobs.start_child"
  end

  test "it should report Task.start/3" do
    assert [issue] =
             """
             defmodule SomeModule do
               def run do
                 Task.start(Worker, :touch, [])
               end
             end
             """
             |> to_source_file()
             |> run_check(NoBareTaskStart)

    assert issue.check == NoBareTaskStart
    assert issue.line_no == 3
  end

  test "it should report spawn/1" do
    assert [issue] =
             """
             defmodule SomeModule do
               def run do
                 spawn(fn -> :ok end)
               end
             end
             """
             |> to_source_file()
             |> run_check(NoBareTaskStart)

    assert issue.check == NoBareTaskStart
    assert issue.line_no == 3
  end

  test "it should report Kernel.spawn/3" do
    assert [issue] =
             """
             defmodule SomeModule do
               def run do
                 Kernel.spawn(Worker, :touch, [])
               end
             end
             """
             |> to_source_file()
             |> run_check(NoBareTaskStart)

    assert issue.check == NoBareTaskStart
    assert issue.line_no == 3
  end

  test "it should name a custom task helper in the message" do
    assert [issue] =
             """
             defmodule SomeModule do
               def run do
                 Task.start(fn -> :ok end)
               end
             end
             """
             |> to_source_file()
             |> run_check(NoBareTaskStart, @params)

    assert issue.message =~ "Acme.Jobs.run_later/2"
    refute issue.message =~ "MyApp.TaskSupervisor"
  end

  test "it should NOT report Task.start_link in a child spec" do
    """
    defmodule SomeModule do
      def start_link(args) do
        Task.start_link(__MODULE__, :run, [args])
      end
    end
    """
    |> to_source_file()
    |> run_check(NoBareTaskStart)
    |> refute_issues()
  end

  test "it should NOT report a supervised task" do
    """
    defmodule SomeModule do
      def run do
        MyApp.TaskSupervisor.start_child(fn -> :ok end, [])
        Task.Supervisor.start_child(SomeSupervisor, fn -> :ok end)
      end
    end
    """
    |> to_source_file()
    |> run_check(NoBareTaskStart)
    |> refute_issues()
  end

  test "it should NOT report a local function named start" do
    """
    defmodule SomeModule do
      def run do
        start(fn -> :ok end)
      end
    end
    """
    |> to_source_file()
    |> run_check(NoBareTaskStart)
    |> refute_issues()
  end

  test "distinguishes Task aliases from unrelated modules even with custom advice" do
    issues =
      """
      alias Task, as: Background
      alias Acme.Task, as: Task
      Background.start(fun)
      Task.start(fun)
      Other.start(fun)
      spawn(fun)
      """
      |> to_source_file()
      |> run_check(NoBareTaskStart, @params)

    assert Enum.map(issues, & &1.line_no) == [3, 6]
  end
end
