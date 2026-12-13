defmodule CredoSnowplow.EmptyOrUnimplementedTest do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    explanations: [
      check: """
      A test without a body asserts nothing. ExUnit tags a bodiless `test "name"` as
      `:not_implemented`, and a `test "name" do end` passes vacuously once it is
      unskipped, so both read as coverage that does not exist. They usually sit behind a
      skip tag and rot there.

      Write the test, or delete it. Track missing coverage in a ticket, not in an
      empty test.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#write-the-test-or-delete-it
      """
    ]

  @impl Credo.Check
  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)

    source_file
    |> SourceFile.ast()
    |> Macro.prewalk([], fn node, acc -> {node, collect(node, acc)} end)
    |> elem(1)
    |> Enum.reverse()
    |> Enum.map(&issue(issue_meta, &1))
  end

  defp collect({:test, meta, [name]}, acc) do
    if string_literal?(name) do
      [meta[:line] | acc]
    else
      acc
    end
  end

  defp collect({:test, meta, [_name | rest]}, acc) when rest != [] do
    if empty_body?(List.last(rest)) do
      [meta[:line] | acc]
    else
      acc
    end
  end

  defp collect(_node, acc) do
    acc
  end

  defp string_literal?(name) when is_binary(name) do
    true
  end

  defp string_literal?({:<<>>, _meta, _parts}) do
    true
  end

  defp string_literal?(_name) do
    false
  end

  defp empty_body?([{:do, nil}]) do
    true
  end

  defp empty_body?([{:do, {:__block__, _meta, []}}]) do
    true
  end

  defp empty_body?(_other) do
    false
  end

  defp issue(issue_meta, line_no) do
    format_issue(
      issue_meta,
      line_no: line_no,
      trigger: "test",
      message: "This test has no body. Write it or delete it; an empty test asserts nothing."
    )
  end
end
