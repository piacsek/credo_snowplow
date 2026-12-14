defmodule CredoSnowplow.PhoenixPubSubUnpinnedEventTest do
  use Credo.Test.Case, async: true
  alias CredoSnowplow.Helpers.RequiredParams
  alias CredoSnowplow.PhoenixPubSubUnpinnedEvent

  @options [shared_events: %{"exports" => [:exported]}]
  @subscribe ~S|Phoenix.PubSub.subscribe(App.PubSub, "exports")|
  @receive "assert_receive {:exported, id}, 1_000"
  @compare "assert id == user.id"

  test "reports the receive after a subscription, even with an intervening dispatch" do
    assert [issue] = check([@subscribe, "Export.start(user)", @receive, @compare])
    assert issue.line_no == 6
    assert issue.message =~ "pin"
  end

  test "supports aliased subscriptions, variable expectations and either operand order" do
    assert [_] =
             check([
               "alias Phoenix.PubSub",
               ~S|:ok = PubSub.subscribe(App.PubSub, "exports")|,
               @receive,
               "assert expected_id === id"
             ])
  end

  test "ignores pinned IDs, unrelated events, derived IDs and intentional first-event checks" do
    for {pattern, assertion} <- [
          {"assert_receive {:exported, ^id}", @compare},
          {"assert_receive {:started, id}", @compare},
          {@receive, "assert id == id.value"},
          {@receive, "assert id == user.id()"},
          {@receive, "assert id == expected()"},
          {@receive, "assert id == id"},
          {@receive, "assert other == user.id"},
          {@receive, "assert is_integer(id)"}
        ],
        do: assert([] == check([@subscribe, pattern, assertion]))
  end

  test "requires an active literal shared topic in the current async block" do
    for call <- [
          "",
          ~S|Phoenix.PubSub.subscribe(App.PubSub, "own")|,
          ~S|Phoenix.PubSub.subscribe(App.PubSub, "exports:#{user.id}")|,
          ~S|Other.subscribe(App.PubSub, "exports")|,
          @subscribe <> "\nPhoenix.PubSub.unsubscribe(App.PubSub, \"exports\")"
        ] do
      assert [] == check([call, @receive, @compare])
    end

    assert [] == check([@subscribe, @receive, @compare], false)
    assert [] == check([@subscribe, @receive, "inspect(id)", @compare])
    assert [] == check(["if subscribed?, do: " <> @subscribe, @receive, @compare])
  end

  test "requires explicit topics and tags" do
    for params <- [[], [shared_events: %{}], [shared_events: %{"exports" => []}]],
        do: assert([_] = RequiredParams.errors({PhoenixPubSubUnpinnedEvent, params}))
  end

  defp check(lines, async \\ true) do
    """
    defmodule ExportTest do
      use ExUnit.Case, async: #{async}
      test "receives the export", %{user: user} do
        #{Enum.join(lines, "\n")}
      end
    end
    """
    |> to_source_file()
    |> run_check(PhoenixPubSubUnpinnedEvent, @options)
  end
end
