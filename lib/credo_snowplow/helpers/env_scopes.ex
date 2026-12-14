defmodule CredoSnowplow.Helpers.EnvScopes do
  @moduledoc false

  alias CredoSnowplow.Helpers.AsyncTestFile

  def modules(ast) do
    outside =
      Macro.prewalk(ast, fn
        {:defmodule, _, _} -> nil
        node -> node
      end)

    [outside | AsyncTestFile.module_bodies(ast)]
  end

  # Each test has its own on_exit registry shared with its applicable setup
  # callbacks. setup_all runs in a separate process with a different registry.
  def executions(body, clauses) do
    body |> statements() |> executions([], clauses)
  end

  defp executions(nodes, inherited, clauses) do
    {setups, rest} = Enum.split_with(nodes, &match?({:setup, _, _}, &1))
    {all, rest} = Enum.split_with(rest, &match?({:setup_all, _, _}, &1))
    callbacks = inherited ++ expand_setups(setups, clauses)

    {tests, outside} = Enum.split_with(rest, &test_or_describe?/1)
    runs = Enum.flat_map(tests, &execution(&1, callbacks, clauses))
    runs = if runs == [], do: [callbacks], else: runs
    outside = Enum.reject(outside, &match?({kind, _, _} when kind in [:def, :defp], &1))
    [outside, expand_setups(all, clauses) | runs] |> Enum.reject(&(&1 == []))
  end

  defp test_or_describe?({:test, _, args}) when is_list(args), do: true
  defp test_or_describe?({:describe, _, [_, [do: _]]}), do: true
  defp test_or_describe?(_), do: false

  defp execution({:test, _, _} = test, callbacks, _clauses) do
    [callbacks ++ [test]]
  end

  defp execution({:describe, _, [_, [do: body]]}, callbacks, clauses) do
    executions(statements(body), callbacks, clauses)
  end

  defp expand_setups(setups, clauses) do
    Enum.flat_map(setups, fn
      {_, _, [name]} = setup when is_atom(name) ->
        Map.get(clauses, name, [setup])

      {kind, meta, [names]} = setup when is_list(names) ->
        if Keyword.keyword?(names) do
          [setup]
        else
          Enum.flat_map(names, &Map.get(clauses, &1, [{kind, meta, [&1]}]))
        end

      setup ->
        [setup]
    end)
  end

  # Only direct, unconditional registrations can displace an earlier callback.
  # Leave branches intact so alternatives cannot cancel each other's cleanup.
  def surviving_callbacks(units) do
    {units, _ids} = reverse_map(units, MapSet.new(), &surviving_unit/2)
    units
  end

  defp surviving_unit({kind, meta, args} = unit, ids) when kind in [:setup, :setup_all, :test, :def, :defp] do
    case List.last(args) do
      [{:do, body} | rest] ->
        {kept, ids} = keep_callback(body, ids)
        {{kind, meta, List.replace_at(args, -1, [{:do, kept} | rest])}, ids}

      _ ->
        {unit, ids}
    end
  end

  defp surviving_unit(node, ids), do: {node, ids}

  defp reverse_map(list, acc, fun) do
    {results, acc} = Enum.map_reduce(Enum.reverse(list), acc, fun)
    {Enum.reverse(results), acc}
  end

  defp keep_callback({:__block__, meta, nodes}, ids) do
    {kept, ids} = reverse_map(nodes, ids, &keep_callback/2)
    {{:__block__, meta, kept}, ids}
  end

  defp keep_callback({:on_exit, _, [id, _]} = node, ids), do: register(id, node, ids)

  defp keep_callback({{:., _, [{:__aliases__, _, [:ExUnit, :Callbacks]}, :on_exit]}, _, [id, _]} = node, ids) do
    register(id, node, ids)
  end

  defp keep_callback(node, ids), do: {node, ids}

  defp register(id, node, ids) do
    if Macro.quoted_literal?(id) do
      key = Macro.prewalk(id, &Macro.update_meta(&1, fn _ -> [] end))
      if MapSet.member?(ids, key), do: {nil, ids}, else: {node, MapSet.put(ids, key)}
    else
      {node, ids}
    end
  end

  defp statements({:__block__, _, nodes}), do: nodes
  defp statements(node), do: [node]
end
