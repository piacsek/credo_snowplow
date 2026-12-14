defmodule CredoSnowplow.EctoRepoAllOrderAssertion do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [repo_modules: []],
    explanations: [
      check: """
      Set `repo_modules` to flag fixed list positions on visible unordered Ecto queries.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#order-rows-before-comparing-positions
      """,
      params: [repo_modules: "Exact Ecto repos to inspect after alias resolution."]
    ]

  use CredoSnowplow.Helpers.RequiredParams, required: [repo_modules: {:module_list, [Acme.Repo]}]
  alias CredoSnowplow.Helpers.ModuleRef
  alias CredoSnowplow.Helpers.ScopedCalls
  alias CredoSnowplow.Helpers.UnorderedAssertion

  def run(%SourceFile{} = file, params \\ []) do
    repos = params |> Params.get(:repo_modules, __MODULE__) |> Enum.map(&ModuleRef.segments/1)
    meta = IssueMeta.for(file, params)

    file
    |> SourceFile.ast()
    |> ScopedCalls.resolve([])
    |> Macro.prewalk([], fn
      {:quote, _, _}, acc ->
        {nil, acc}

      {:assert, at, [{op, _, [left, right]} | _]} = node, acc when op in [:==, :===, :=] ->
        if positional?(left, right, op, repos) or (op != := and positional?(right, left, op, repos)) do
          issue =
            format_issue(meta,
              line_no: at[:line],
              message:
                "Repo.all has no visible order_by. Specify a deterministic order or compare rows without relying on position."
            )

          {node, [issue | acc]}
        else
          {node, acc}
        end

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
    |> Enum.reverse()
  end

  defp positional?(items, {{:., _, [{:__aliases__, _, repo}, :all]}, _, [query | _]}, op, repos) do
    repo in repos and unordered?(query) and UnorderedAssertion.positional?(items, op)
  end

  defp positional?(_, _, _, _), do: false

  defp unordered?({call, _, [{:in, _, [_, source]} | rest]}) do
    from?(call) and visible?(source) and no_order?(rest)
  end

  defp unordered?(_), do: false
  defp from?(:from), do: true
  defp from?({:., _, [{:__aliases__, _, [:Ecto, :Query]}, :from]}), do: true
  defp from?(_), do: false

  defp visible?({:__aliases__, _, _}), do: true
  defp visible?(table), do: is_binary(table)

  defp no_order?([]), do: true
  defp no_order?([opts]), do: Keyword.keyword?(opts) and not Keyword.has_key?(opts, :order_by)
  defp no_order?(_), do: false
end
