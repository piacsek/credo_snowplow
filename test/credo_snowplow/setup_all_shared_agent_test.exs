defmodule CredoSnowplow.SetupAllSharedAgentTest do
  use Credo.Test.Case, async: true
  alias CredoSnowplow.SetupAllSharedAgent

  @setup """
  setup_all do
    pid = start_supervised!({Agent, fn -> %{} end})
    %{cache: pid}
  end
  """
  @writer """
  test "fills cache", %{cache: pid} do
    Agent.update(pid, &Map.put(&1, :a, 1))
  end
  """
  @reader """
  test "reads cache", %{cache: other} do
    assert Agent.get(other, & &1) == %{}
  end
  """

  test "reports the shared setup even for serial tests and different local names" do
    assert [issue] = check(@setup <> @writer <> @reader)
    assert issue.line_no == 3
    assert issue.message =~ ":cache"
  end

  test "recognizes Agent.start_link and keyword contexts" do
    assert [_] =
             check(
               """
               setup_all do
                 {:ok, pid} = Agent.start_link(fn -> %{} end)
                 {:ok, cache: pid}
               end
               """ <> @reader <> @writer
             )
  end

  test "requires separate readers and writers on the same returned fixture" do
    for source <- [
          @setup <> @reader,
          @setup <> @writer,
          String.replace(@setup, "setup_all", "setup") <> @reader <> @writer,
          String.replace(@setup, "cache: pid", "cache: %{}") <> @writer <> @reader,
          @setup <> @writer <> String.replace(@reader, "cache:", "other:"),
          @setup <> String.replace(@writer, "Agent.update", "pid = fresh_agent()\nAgent.update") <> @reader,
          @setup <> String.replace(@reader, "assert Agent.get", "Agent.update(other, & &1)\nassert Agent.get"),
          @setup <> @writer <> "defmodule Inner do\n" <> @reader <> "end"
        ],
        do: assert(check(source) == [])
  end

  test "ignores the module fixture if setup supplies a fresh Agent under the same key" do
    per_test = String.replace(@setup, "setup_all", "setup")
    assert [] == check(@setup <> per_test <> @writer <> @reader)
  end

  test "recognizes a write matched against :ok and a read bound to a variable" do
    writer = String.replace(@writer, "Agent.update", ":ok = Agent.update")
    reader = String.replace(@reader, "assert Agent.get", "state = Agent.get")
    assert [_] = check(@setup <> writer <> reader)
  end

  defp check(source) do
    "defmodule CacheTest do\nuse ExUnit.Case, async: false\n#{source}\nend"
    |> to_source_file()
    |> run_check(SetupAllSharedAgent)
  end
end
