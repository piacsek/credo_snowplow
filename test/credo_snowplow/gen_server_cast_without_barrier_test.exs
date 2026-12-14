defmodule CredoSnowplow.GenServerCastWithoutBarrierTest do
  use Credo.Test.Case, async: true
  alias CredoSnowplow.GenServerCastWithoutBarrier
  alias CredoSnowplow.Helpers.RequiredParams

  @params [reply_tags: [export: :exported], ets_write_tags: [:populate_cache]]

  test "reports only a configured reply after passing the caller" do
    assert [issue] =
             check("""
             GenServer.cast(worker, {:export, self()})
             assert_received {:exported, _path}
             """)

    assert issue.line_no == 2
    assert issue.message =~ "assert_receive"
  end

  test "reports the same ETS resource through an alias or pipeline" do
    assert [a, b] =
             check("""
             alias GenServer, as: Server
             Server.cast(worker, {:populate_cache, table})
             assert :ets.lookup(table, :ready) == [ready: true]
             :ok = worker |> GenServer.cast({:populate_cache, :cache})
             assert [_] = :ets.lookup(:cache, key)
             """)

    assert [a.line_no, b.line_no] == [3, 5]
  end

  test "ignores unrelated replies, synchronous work and waits" do
    for {call, assertion} <- [
          {"GenServer.call(w, {:export, self()})", "assert_received {:exported, _}"},
          {"GenServer.cast(w, {:export, self()})", "assert_receive {:exported, _}"},
          {"GenServer.cast(w, {:export, other})", "assert_received {:exported, _}"},
          {"GenServer.cast(w, {:export, self()})", "assert_received {:other, _}"},
          {"GenServer.cast(w, {:unknown, self()})", "assert_received {:exported, _}"}
        ],
        do: assert(check(call <> "\n" <> assertion) == [])
  end

  test "ignores other tables, unknown messages, intervening barriers and separate tests" do
    assert [] =
             check("""
             GenServer.cast(w, {:populate_cache, table})
             assert :ets.lookup(other, :ready) == []
             GenServer.cast(w, {:read, table})
             assert :ets.lookup(table, :ready) == []
             GenServer.cast(w, {:populate_cache, table})
             GenServer.call(w, :sync)
             assert :ets.lookup(table, :ready) == []
             GenServer.cast(w, {:populate_cache, table})
             assert_receive :done
             assert :ets.lookup(table, :ready) == []
             test "one", do: GenServer.cast(w, {:export, self()})
             test "two", do: assert_received({:exported, _})
             """)
  end

  test "requires valid protocols and accepts either option independently" do
    for opts <- [[], [reply_tags: [:export]], [ets_write_tags: []], [reply_tags: [export: nil]]] do
      assert [_] = RequiredParams.errors({GenServerCastWithoutBarrier, opts})
    end

    for pair <- @params, do: assert([] == RequiredParams.errors({GenServerCastWithoutBarrier, [pair]}))
  end

  defp check(code), do: code |> to_source_file() |> run_check(GenServerCastWithoutBarrier, @params)
end
