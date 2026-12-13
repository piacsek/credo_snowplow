defmodule CredoSnowplow.NoRandomFactoryValues do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    explanations: [
      check: """
      Factories and test support modules must not pick values at random.

      `Enum.random/1`, `Enum.shuffle/1`, `Enum.take_random/2`, `:rand.uniform/0,1` and
      `:rand.uniform_real/0` give every test run a different fixture. When production code
      branches on the field, the test takes a different path each run and a failure cannot
      be reproduced from the ExUnit seed. A random value under a unique index can also
      collide with another test's row.

      Use a fixed default, or `sequence/2` when the value must be unique. A test that needs
      another branch passes the value explicitly. Zero-pad a sequence that is sorted, so
      that `"label_10"` does not sort before `"label_9"`.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#keep-factories-deterministic
      """
    ]

  alias CredoSnowplow.Helpers.RandomCall

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)

    source_file
    |> SourceFile.ast()
    |> Macro.prewalk([], &collect/2)
    |> elem(1)
    |> Enum.reverse()
    |> Enum.map(&issue(issue_meta, &1))
  end

  defp collect({_form, meta, _args} = node, acc) do
    case RandomCall.trigger(node) do
      {:ok, trigger} -> {node, [{trigger, meta[:line]} | acc]}
      :error -> {node, acc}
    end
  end

  defp collect(node, acc) do
    {node, acc}
  end

  defp issue(issue_meta, {trigger, line_no}) do
    format_issue(
      issue_meta,
      message: "#{trigger} in a factory or test support module. Use a fixed default or a deterministic sequence.",
      trigger: trigger,
      line_no: line_no
    )
  end
end
