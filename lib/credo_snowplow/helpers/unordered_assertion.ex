defmodule CredoSnowplow.Helpers.UnorderedAssertion do
  @moduledoc false

  alias CredoSnowplow.Helpers.ScopedCalls

  def lines(ast, kind) do
    ast |> ScopedCalls.resolve([]) |> scan(kind, %{}) |> Enum.uniq()
  end

  # Follow assignments in source order only within the same straight-line block.
  defp scan({:__block__, _, expressions}, kind, _) do
    {lines, _bindings} =
      Enum.flat_map_reduce(expressions, %{}, fn expression, bindings ->
        {scan(expression, kind, bindings), bind(expression, kind, bindings)}
      end)

    lines
  end

  defp scan({:assert, meta, [{op, _, [left, right]} | _]}, kind, bindings) when op in [:==, :===, :=] do
    if ordered?(left, source(right, kind, bindings), op) or
         (op != := and ordered?(right, source(left, kind, bindings), op)) do
      [meta[:line]]
    else
      []
    end
  end

  defp scan({:quote, _, _}, _, _), do: []
  defp scan({_, _, args}, kind, _) when is_list(args), do: scan(args, kind, %{})
  defp scan({_, value}, kind, _), do: scan(value, kind, %{})
  defp scan(nodes, kind, _) when is_list(nodes), do: Enum.flat_map(nodes, &scan(&1, kind, %{}))
  defp scan(_, _, _), do: []

  defp bind({:assert, _, [match = {:=, _, _} | _]}, kind, bindings), do: bind(match, kind, bindings)

  defp bind({:=, _, [{name, _, context}, value]}, kind, bindings) when is_atom(name) and is_atom(context) do
    Map.put(bindings, name, source(value, kind, bindings))
  end

  defp bind({:=, _, [{:ok, {name, _, context}}, value]}, kind, bindings) when is_atom(name) and is_atom(context) do
    result = if source(value, kind, bindings) == :listing_result, do: :list
    Map.put(bindings, name, result)
  end

  defp bind({:=, _, _}, _, _), do: %{}
  defp bind(_, _, bindings), do: bindings

  defp source({name, _, context}, _, bindings) when is_atom(name) and is_atom(context), do: Map.get(bindings, name)

  defp source({{:., _, [{:__aliases__, _, [:File]}, name]}, _, args}, :file, _) when length(args) in [0, 1] do
    case name do
      :ls! -> :list
      :ls -> :listing_result
      _ -> nil
    end
  end

  defp source({{:., _, [{:__aliases__, _, [:Task]}, :async_stream]}, _, args}, :task, _) when length(args) in [3, 5] do
    opts = List.last(args)

    if Keyword.keyword?(opts) and opts[:ordered] == false and opts[:max_concurrency] != 1, do: :stream
  end

  defp source({{:., _, [{:__aliases__, _, [:Enum]}, :to_list]}, _, [input]}, :task, bindings) do
    if source(input, :task, bindings) == :stream, do: :list
  end

  defp source(_, _, _), do: nil

  defp ordered?({:ok, items}, :listing_result, op), do: ordered?(items, :list, op)

  defp ordered?(items, :list, op), do: positional?(items, op)
  defp ordered?(_, _, _), do: false

  def positional?([_, _ | _] = items, op) do
    # Restrict comparisons to complete lists, excluding [first, second | rest].
    not match?({:|, _, _}, List.last(items)) and
      length(Enum.uniq_by(items, &position(&1, op))) > 1
  end

  def positional?(_, _), do: false

  # A match such as [{:ok, a}, {:ok, b}] binds names in either order.
  defp position(pattern, :=) do
    pattern
    |> Macro.prewalk(fn
      {:^, _, [{name, _, _}]} -> {:pinned, name}
      {name, _, context} when is_atom(name) and is_atom(context) -> :_
      node -> node
    end)
    |> Macro.to_string()
  end

  defp position(expression, _), do: Macro.to_string(expression)
end
