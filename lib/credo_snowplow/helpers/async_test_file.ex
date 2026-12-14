defmodule CredoSnowplow.Helpers.AsyncTestFile do
  @moduledoc false

  def async_true?(ast), do: async_options(ast) != nil

  defp async_options(ast) do
    ast
    |> Macro.prewalk(nil, fn
      {:use, _, [_case, opts]} = node, nil when is_list(opts) ->
        {node, if({:async, true} in opts, do: opts)}

      node, found ->
        {node, found}
    end)
    |> elem(1)
  end

  def async_true_module_bodies(ast) do
    ast |> module_bodies() |> Enum.filter(&async_true?/1)
  end

  def module_bodies(ast), do: Enum.map(modules(ast), &elem(&1, 1))

  # Keep the source identity separate from the name used in diagnostics.
  # Multiple modules can share a file, and parameter sets can overlap even
  # when there's only one module and one occurrence in the source.
  def concurrent_modules(ast, filename) do
    for {{name, body}, index} <- Enum.with_index(modules(ast)),
        opts = async_options(body) do
      group = literal_group(opts[:group])
      parallel? = is_nil(group) and match?([_, _ | _], opts[:parameterize])
      context = %{id: {filename, index}, name: Macro.to_string(name), group: group, parallel?: parallel?}
      {context, body}
    end
  end

  def concurrent?(%{id: id, parallel?: parallel?}, %{id: id}), do: parallel?
  def concurrent?(%{group: group}, %{group: group}) when not is_nil(group), do: false
  def concurrent?(_left, _right), do: true

  defp literal_group(group) do
    if Macro.quoted_literal?(group) do
      Macro.prewalk(group, &Macro.update_meta(&1, fn _ -> [] end))
    end
  end

  defp modules(ast) do
    ast
    |> Macro.prewalk([], fn
      {:defmodule, _meta, [name, [do: body]]} = node, acc ->
        {node, [{name, without_nested_modules(body)} | acc]}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
    |> Enum.reverse()
  end

  defp without_nested_modules(body) do
    Macro.prewalk(body, fn
      {:defmodule, meta, _args} -> {:__block__, meta, []}
      node -> node
    end)
  end
end
