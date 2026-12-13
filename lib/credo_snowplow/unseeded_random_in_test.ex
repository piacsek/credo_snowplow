defmodule CredoSnowplow.UnseededRandomInTest do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    explanations: [
      check: """
      A test must not pick its data or its case at random unless it pins the seed.

      `Enum.random/1`, `Enum.shuffle/1`, `Enum.take_random/2`, `:rand.uniform/0,1` and
      `:rand.uniform_real/0` draw from a per-process seed that ExUnit does not control, so
      each run covers a different case and a failure cannot be reproduced with `--seed`.
      A random number interpolated into an id can also collide under a unique index.

      Enumerate the cases instead of picking one. Use `System.unique_integer([:positive])`
      for unique ids. Intentional fuzzing is allowed when the call sits lexically inside a
      `test`, `def`, `defp` or `fn` whose body calls `:rand.seed/2`.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#pin-the-seed-of-any-random-pick-in-a-test
      """
    ]

  alias CredoSnowplow.Helpers.RandomCall

  @scopes [:test, :def, :defp]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)

    source_file
    |> SourceFile.ast()
    |> walk(false, [])
    |> Enum.reverse()
    |> Enum.map(&issue(issue_meta, &1))
  end

  defp walk({form, meta, args} = node, seeded?, acc) do
    seeded? = seeded? or seeded_scope?(node)
    acc = record(node, meta, seeded?, acc)
    acc = walk(form, seeded?, acc)
    walk(args, seeded?, acc)
  end

  defp walk({left, right}, seeded?, acc) do
    acc = walk(left, seeded?, acc)
    walk(right, seeded?, acc)
  end

  defp walk(list, seeded?, acc) when is_list(list) do
    Enum.reduce(list, acc, &walk(&1, seeded?, &2))
  end

  defp walk(_leaf, _seeded?, acc) do
    acc
  end

  defp record(_node, _meta, true, acc) do
    acc
  end

  defp record(node, meta, false, acc) do
    case RandomCall.trigger(node) do
      {:ok, trigger} -> [{trigger, meta[:line]} | acc]
      :error -> acc
    end
  end

  defp seeded_scope?({:fn, _meta, _clauses} = node) do
    contains_seed?(node)
  end

  defp seeded_scope?({name, _meta, args} = node) when name in @scopes and is_list(args) do
    contains_seed?(node)
  end

  defp seeded_scope?(_node) do
    false
  end

  defp contains_seed?(node) do
    node
    |> Macro.prewalk(false, fn subnode, found -> {subnode, found or RandomCall.seeds?(subnode)} end)
    |> elem(1)
  end

  defp issue(issue_meta, {trigger, line_no}) do
    format_issue(
      issue_meta,
      message:
        "#{trigger} in a test without a pinned seed. Enumerate the cases, use System.unique_integer/1, or call :rand.seed/2 in the same test or fn.",
      trigger: trigger,
      line_no: line_no
    )
  end
end
