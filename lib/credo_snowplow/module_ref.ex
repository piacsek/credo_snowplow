defmodule CredoSnowplow.ModuleRef do
  def aliases(ast) do
    ast
    |> Macro.prewalk(%{}, fn
      {:alias, _, [{{:., _, [{:__aliases__, _, base}, :{}]}, _, members}]} = node, acc ->
        {node, Enum.reduce(members, acc, &put_member(&1, base, &2))}

      {:alias, _, [{:__aliases__, _, parts}, opts]} = node, acc when is_list(opts) ->
        {node, Map.put(acc, alias_name(opts, parts), parts)}

      {:alias, _, [{:__aliases__, _, parts}]} = node, acc ->
        {node, Map.put(acc, List.last(parts), parts)}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  def refers_to?({:__aliases__, _, [first | rest] = parts}, module, aliases) when is_atom(first) do
    segments = segments(module)
    suffix?(parts, segments) or suffix?(Map.get(aliases, first, [first]) ++ rest, segments)
  end

  def refers_to?(_node, _module, _aliases) do
    false
  end

  def refers_to_any?(node, modules, aliases) do
    Enum.any?(modules, &refers_to?(node, &1, aliases))
  end

  def suffix?(parts, segments) do
    written = length(parts)
    written <= length(segments) and Enum.take(segments, -written) == parts
  end

  defp segments(module) do
    module
    |> Module.split()
    |> Enum.map(&String.to_atom/1)
  end

  defp put_member({:__aliases__, _, parts}, base, acc) do
    Map.put(acc, List.last(parts), base ++ parts)
  end

  defp put_member(_member, _base, acc) do
    acc
  end

  defp alias_name(opts, parts) do
    case Keyword.get(opts, :as) do
      {:__aliases__, _, [name]} -> name
      _other -> List.last(parts)
    end
  end
end
