defmodule CredoSnowplow.PhoenixPubSubUnpinnedEvent do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [shared_events: %{}],
    explanations: [
      check: """
      Map shared Phoenix PubSub topics to event tags whose IDs should be pinned in `assert_receive`.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#pin-the-expected-event-before-receiving
      """,
      params: [
        shared_events: "Maps shared literal topics to lists of event tags carrying an ID in the second tuple position."
      ]
    ]

  use CredoSnowplow.Helpers.RequiredParams, required: [shared_events: {:field_map, %{"exports" => [:exported]}}]
  alias CredoSnowplow.Helpers.AsyncTestFile
  alias CredoSnowplow.Helpers.StatementBlocks

  @calls [{[:Phoenix, :PubSub], :subscribe}, {[:Phoenix, :PubSub], :unsubscribe}]

  def run(%SourceFile{} = file, params \\ []) do
    topics = Params.get(params, :shared_events, __MODULE__)
    meta = IssueMeta.for(file, params)

    for body <- AsyncTestFile.async_true_module_bodies(SourceFile.ast(file)),
        line <- StatementBlocks.flat_map(body, @calls, &lines(&1, topics)) do
      format_issue(meta,
        line_no: line,
        message:
          "A shared Phoenix PubSub topic can deliver another event first. Bind the expected ID before assert_receive and pin it in the pattern."
      )
    end
  end

  defp lines(statements, topics) do
    {hits, _} =
      statements
      |> Enum.chunk_every(2, 1)
      |> Enum.flat_map_reduce(%{}, fn [current | rest], subscriptions ->
        case StatementBlocks.value(current) do
          {{:., _, [{:__aliases__, _, [:Phoenix, :PubSub]}, :subscribe]}, _, [_, topic | _]} when is_binary(topic) ->
            {[], Map.put(subscriptions, topic, Map.get(topics, topic, []))}

          {{:., _, [{:__aliases__, _, [:Phoenix, :PubSub]}, :unsubscribe]}, _, [_, topic]} ->
            {[], Map.delete(subscriptions, topic)}

          _ ->
            {matching_lines(current, rest, subscriptions), subscriptions}
        end
      end)

    hits
  end

  defp matching_lines(
         {:assert_receive, meta, [{tag, {name, _, nil}} | _]},
         [{:assert, _, [{op, _, [left, right]} | _]}],
         subscriptions
       )
       when is_atom(tag) and is_atom(name) and name != :_ and op in [:==, :===] do
    if Enum.any?(subscriptions, fn {_, tags} -> tag in tags end) and
         (comparison?(left, right, name) or comparison?(right, left, name)), do: [meta[:line]], else: []
  end

  defp matching_lines(_, _, _), do: []

  defp comparison?({name, _, nil}, expected, name), do: independent?(expected, name)
  defp comparison?(_, _, _), do: false

  defp independent?({other, _, nil}, name), do: other != name

  defp independent?({{:., _, [receiver, _]}, meta, []}, name) do
    meta[:no_parens] == true and independent?(receiver, name)
  end

  defp independent?(value, _), do: is_integer(value) or is_binary(value)
end
