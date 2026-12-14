defmodule CredoSnowplow.Helpers.AsyncTestFile do
  @moduledoc false

  @async_true_opt {:async, true}

  def async_true?(ast) do
    case_statements_opts =
      ast
      |> Macro.prewalk([], fn
        {:use, _line_and_column, [_case_name_tuple, case_statement_opts]} = node, acc ->
          {node, [case_statement_opts | acc]}

        node, acc ->
          {node, acc}
      end)
      |> elem(1)
      |> List.flatten()

    @async_true_opt in case_statements_opts
  end

  def async_true_module_bodies(ast) do
    ast |> module_bodies() |> Enum.filter(&async_true?/1)
  end

  def module_bodies(ast) do
    ast
    |> Macro.prewalk([], fn
      {:defmodule, _meta, [_name, [do: body]]} = node, acc ->
        {node, [without_nested_modules(body) | acc]}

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
