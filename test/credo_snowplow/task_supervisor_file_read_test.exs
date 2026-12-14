defmodule CredoSnowplow.TaskSupervisorFileReadTest do
  use Credo.Test.Case, async: true
  alias CredoSnowplow.Helpers.RequiredParams
  alias CredoSnowplow.TaskSupervisorFileRead

  @start "{:ok, _pid} = Task.Supervisor.start_child(Sup, fn -> Export.write!(path) end)"
  @read "assert File.read!(path) == content"
  @options [file_writers: [{Export, :write!, 1}]]

  test "requires the exact configured writer and arity" do
    assert [issue] = check([@start, @read], @options)
    assert issue.line_no == 2
    assert issue.message =~ "Await"
    assert [] == check([@start, @read])
    assert [] == check([@start, @read], file_writers: [{Other.Export, :write!, 1}])
    assert [] == check([@start, @read], file_writers: [{Export, :write!, 2}])
  end

  test "detects a direct File writer with a literal path and aliased supervisor" do
    assert [_] =
             check([
               "alias Task.Supervisor, as: Tasks",
               ~S|Tasks.start_child(Sup, fn -> File.write!("out", data) end)|,
               ~S|assert {:ok, ^data} = File.read("out")|
             ])
  end

  test "skips unrelated paths, intervening signals, other calls and quoted examples" do
    for lines <- [
          [@start, "assert File.read!(other) == content"],
          [@start, "assert_receive :written", @read],
          [@start, "assert done?()"],
          [String.replace(@start, "Task.Supervisor", "Other"), @read],
          ["quote do", @start, @read, "end"],
          ["test \"one\", do: " <> @start, "test \"two\", do: " <> @read]
        ],
        do: assert(check(lines, @options) == [])
  end

  test "custom writers require a positive arity and module" do
    for writer <- [{Export, :write!, 0}, {:export, :write!, 1}, {Export, :write!}] do
      assert [_] = RequiredParams.errors({TaskSupervisorFileRead, file_writers: [writer]})
    end
  end

  defp check(lines, opts \\ []),
    do: lines |> Enum.join("\n") |> to_source_file() |> run_check(TaskSupervisorFileRead, opts)
end
