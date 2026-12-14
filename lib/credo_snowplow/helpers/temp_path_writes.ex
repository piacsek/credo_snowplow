defmodule CredoSnowplow.Helpers.TempPathWrites do
  @moduledoc false

  # Follow a simple assignment only for later statements in the same block.
  # Never reuse a variable from another test, callback or pattern match.
  def collect({:__block__, _, statements}, acc) do
    {_, writes} = Enum.reduce(statements, {%{}, acc}, &statement/2)
    writes
  end

  def collect({{:., _, [{:__aliases__, _, [:File]}, fun]}, meta, [path | args]}, acc)
      when fun in [:write, :write!] and length(args) in [1, 2] do
    record(literal_path(path), meta, acc)
  end

  def collect(_, acc), do: acc

  defp statement({:=, _, [pattern, value]}, {paths, acc}) do
    {bind(pattern, value, paths), bound_write(value, paths, acc)}
  end

  defp statement(node, {paths, acc}), do: {paths, bound_write(node, paths, acc)}

  defp bind({var, _, nil}, value, paths), do: Map.put(paths, var, literal_path(value))

  defp bind(pattern, _, paths) do
    pattern
    |> Macro.prewalk(paths, fn
      {var, _, nil} = node, paths -> {node, Map.delete(paths, var)}
      node, paths -> {node, paths}
    end)
    |> elem(1)
  end

  defp bound_write({{:., _, [{:__aliases__, _, [:File]}, fun]}, meta, [{var, _, nil} | args]}, paths, acc)
       when fun in [:write, :write!] and length(args) in [1, 2] do
    record(paths[var], meta, acc)
  end

  defp bound_write(_, _, acc), do: acc

  defp record(nil, _, acc), do: acc
  defp record(path, meta, acc), do: [{{:tmp, path}, meta[:line]} | acc]

  defp literal_path({{:., _, [{:__aliases__, _, [:Path]}, :join]}, _, [dir, name]})
       when is_binary(name) and name != "" do
    case dir do
      {{:., _, [{:__aliases__, _, [:System]}, :tmp_dir!]}, _, []} -> name
      _ -> nil
    end
  end

  defp literal_path(_), do: nil
end
