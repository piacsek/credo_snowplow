defmodule CredoSnowplow.Helpers.StatementBlocks do
  @moduledoc false
  alias CredoSnowplow.Helpers.ScopedCalls

  # Only compare statements in the same lexical block. Quoted examples are data.
  def flat_map(ast, imports, fun) do
    ast
    |> ScopedCalls.resolve(imports)
    |> Macro.prewalk([], fn
      {:quote, _, _}, acc -> {nil, acc}
      {:__block__, _, statements} = block, acc -> {block, fun.(statements) ++ acc}
      node, acc -> {node, acc}
    end)
    |> elem(1)
    |> Enum.sort()
  end

  def value({:=, _, [_, rhs]}), do: rhs
  def value(node), do: node

  def resource({name, _, nil}) when is_atom(name), do: {:variable, name}
  def resource(value) when is_binary(value) or (is_atom(value) and not is_nil(value)), do: {:literal, value}
  def resource(_), do: nil
end
