defmodule CredoSnowplow.SetupAllSharedAgent do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    explanations: [
      check: """
      **Policy** Find an Agent returned by `setup_all` that one test updates and another reads.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#give-each-test-its-own-agent
      """,
      params: []
    ]

  alias CredoSnowplow.Helpers.AsyncTestFile
  alias CredoSnowplow.Helpers.ScopedCalls

  def run(%SourceFile{} = file, params \\ []) do
    meta = IssueMeta.for(file, params)
    ast = ScopedCalls.resolve(SourceFile.ast(file), [])

    for {:__block__, _, statements} <- AsyncTestFile.module_bodies(ast),
        {:setup_all, setup, [[do: body]]} <- statements,
        key <- agent_keys(body),
        not Enum.any?(statements, &replaces?(&1, key)),
        shared?(statements, key) do
      format_issue(meta,
        line_no: setup[:line],
        message:
          "Tests update and read the same Agent under #{inspect(key)}. Start it in setup so each test gets fresh state."
      )
    end
  end

  defp agent_keys(body) do
    {result, statements} = List.pop_at(expressions(body), -1)
    for {key, value} <- entries(result), is_atom(key), agent?(value, statements), do: key
  end

  defp entries({:ok, context}), do: entries(context)
  defp entries({:%{}, _, pairs}), do: pairs
  defp entries(pairs) when is_list(pairs), do: pairs
  defp entries(_), do: []

  defp agent?({name, _, nil}, statements) do
    case List.last(statements) do
      {:=, _, [{^name, _, nil}, rhs]} ->
        supervised?(rhs)

      {:=, _, [{:ok, {^name, _, nil}}, {{:., _, [{:__aliases__, _, [:Agent]}, fun]}, _, _}]} ->
        fun in [:start, :start_link]

      _ ->
        false
    end
  end

  defp agent?(value, _), do: supervised?(value)

  defp supervised?({:start_supervised!, _, [{{:__aliases__, _, [:Agent]}, _} | _]}), do: true
  defp supervised?(_), do: false

  defp replaces?({:setup, _, args}, key) when is_list(args) do
    case List.last(args) do
      [do: body] -> body |> expressions() |> List.last() |> entries() |> Keyword.has_key?(key)
      _ -> false
    end
  end

  defp replaces?(_, _), do: false

  defp shared?(statements, key) do
    accesses =
      for {{:test, _, [_, {:%{}, _, fields}, [do: body]]}, index} <- Enum.with_index(statements),
          {^key, {var, _, nil}} <- fields,
          mode <- accesses(body, var),
          do: {mode, index}

    Enum.any?(accesses, fn
      {:write, writer} -> Enum.any?(accesses, fn {mode, reader} -> mode == :read and reader != writer end)
      _ -> false
    end)
  end

  defp expressions({:__block__, _, statements}), do: statements
  defp expressions(single), do: [single]

  defp accesses(body, var) do
    body
    |> expressions()
    |> Enum.take_while(fn
      {:=, _, [{^var, _, nil}, _]} -> false
      {:=, _, [{_, _, nil}, _]} -> true
      {:=, _, [literal, _]} when is_atom(literal) -> true
      {:=, _, _} -> false
      _ -> true
    end)
    |> Enum.flat_map(&access(&1, var))
  end

  defp access({kind, _, [expr | _]}, var) when kind in [:assert, :refute], do: access(expr, var)
  defp access({op, _, [left, right]}, var) when op in [:==, :===, :=], do: access(left, var) ++ access(right, var)

  defp access({{:., _, [{:__aliases__, _, [:Agent]}, fun]}, _, [{var, _, nil} | _]}, var) do
    case fun do
      :get -> [:read]
      :get_and_update -> [:read, :write]
      name when name in [:update, :cast] -> [:write]
      _ -> []
    end
  end

  defp access(_, _), do: []
end
