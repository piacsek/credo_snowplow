defmodule CredoSnowplow.GenServerCastWithoutBarrier do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [reply_tags: [], ets_write_tags: []],
    explanations: [
      check: """
      Set `reply_tags` or `ets_write_tags` to catch immediate mailbox or ETS assertions after a cast.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#wait-for-a-cast-to-finish-before-asserting
      """,
      params: [
        reply_tags: "Pairs of request and reply tags for casts carrying self().",
        ets_write_tags: "Cast tags whose second tuple element names the ETS table being updated."
      ]
    ]

  use CredoSnowplow.Helpers.RequiredParams,
    one_of: [reply_tags: {:reply_tags, [export: :exported]}, ets_write_tags: {:ets_write_tags, [:populate_cache]}]

  alias CredoSnowplow.Helpers.StatementBlocks

  def run(%SourceFile{} = file, params \\ []) do
    meta = IssueMeta.for(file, params)
    replies = Params.get(params, :reply_tags, __MODULE__)
    writes = Params.get(params, :ets_write_tags, __MODULE__)

    matches =
      StatementBlocks.flat_map(SourceFile.ast(file), [{[:GenServer], :cast}], fn statements ->
        for [dispatch, assertion] <- Enum.chunk_every(statements, 2, 1, :discard),
            {{:., _, [{:__aliases__, _, [:GenServer]}, :cast]}, _, [_, {tag, arg}]} <- [StatementBlocks.value(dispatch)],
            is_atom(tag),
            finding = race(assertion, tag, arg, replies, writes),
            do: finding
      end)

    for {line, message} <- matches, do: format_issue(meta, line_no: line, message: message)
  end

  defp race({:assert_received, meta, [pattern | _]}, tag, {:self, _, []}, replies, _) do
    if {tag, event(pattern)} in replies do
      {meta[:line],
       "GenServer.cast can return before the reply arrives. Use assert_receive with a correlated reply and an adequate timeout."}
    end
  end

  defp race({:assert, meta, [expr | _]}, tag, table, _, writes) do
    key = StatementBlocks.resource(table)

    if tag in writes and key != nil and lookup?(expr, key) do
      {meta[:line],
       "The cast may still be updating this ETS table. Wait for an acknowledgment after the write before reading it."}
    end
  end

  defp race(_, _, _, _, _), do: nil

  defp event({tag, _}), do: tag
  defp event({:{}, _, [tag | _]}), do: tag
  defp event(tag), do: tag

  defp lookup?({op, _, [left, right]}, key) when op in [:==, :===, :=], do: lookup?(left, key) or lookup?(right, key)
  defp lookup?({{:., _, [:ets, :lookup]}, _, [table, _]}, key), do: StatementBlocks.resource(table) == key
  defp lookup?(_, _), do: false
end
