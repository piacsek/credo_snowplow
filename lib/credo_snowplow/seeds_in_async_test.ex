defmodule CredoSnowplow.SeedsInAsyncTest do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [
      seeds_module: nil,
      seed_function: nil
    ],
    explanations: [
      check: """
      A full seed run (for example `MyApp.Seeds.seed!`) and the `priv/repo*/seeds.exs` scripts
      write fixed unique keys (demo accounts, emails, lookup codes) and global feature flags.
      In an `async: true` file the sandbox transaction holds every one of those keys
      uncommitted for the whole run, so every concurrent test that writes the same key waits
      on it, deadlocks (40P01) or times out (57014).

      Run full seeds only from a synchronous test file. Seed scripts are always checked.
      To check a project function too, set both `seeds_module` and `seed_function`.

      Note: this check only catches `async: true` occurrences in the test file itself.
      If a custom Case macro adds an `async: true` opt, it won't be reported by this check.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#keep-full-seeds-out-of-async-tests
      """,
      params: [
        seeds_module: "The module whose seed function runs the full seeds.",
        seed_function: "The name of the function on the seeds module that runs the full seeds."
      ]
    ]

  use CredoSnowplow.Helpers.RequiredParams,
    together: [seeds_module: {:module, Acme.Seeds}, seed_function: {:function, :seed!}]

  alias CredoSnowplow.Helpers.AsyncTestFile

  @seeds_script ~r{priv/repo[^/]*/seeds\.exs$}

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    ast = SourceFile.ast(source_file)

    if AsyncTestFile.async_true?(ast) do
      seeds_module = Params.get(params, :seeds_module, __MODULE__)
      seed_function = Params.get(params, :seed_function, __MODULE__)
      seeds_modules = seeds_modules(ast, seeds_module)

      ast
      |> seed_call_lines(seeds_modules, seed_function)
      |> Enum.map(&issue(issue_meta, &1))
    else
      []
    end
  end

  defp module_parts(module) do
    module
    |> Module.split()
    |> Enum.map(&String.to_atom/1)
  end

  defp seeds_modules(_ast, nil), do: MapSet.new()

  defp seeds_modules(ast, seeds_module) do
    seeds_parts = module_parts(seeds_module)

    ast
    |> Macro.prewalk(MapSet.new([seeds_parts]), fn
      {:alias, _, [aliased | opts]} = node, acc ->
        {node, Enum.reduce(seeds_aliases(aliased, opts, seeds_parts), acc, &MapSet.put(&2, &1))}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  defp seeds_aliases({:__aliases__, _, seeds_parts}, opts, seeds_parts) do
    case opts do
      [[as: {:__aliases__, _, as}]] -> [as]
      _no_as -> [[List.last(seeds_parts)]]
    end
  end

  defp seeds_aliases({{:., _, [{:__aliases__, _, base}, :{}]}, _, members}, _opts, seeds_parts) do
    if Enum.any?(members, &(base ++ single_alias(&1) == seeds_parts)) do
      [[List.last(seeds_parts)]]
    else
      []
    end
  end

  defp seeds_aliases(_aliased, _opts, _seeds_parts) do
    []
  end

  defp single_alias({:__aliases__, _, [name]}) do
    [name]
  end

  defp single_alias(_member) do
    [nil]
  end

  defp seed_call_lines(ast, seeds_modules, seed_function) do
    ast
    |> Macro.prewalk([], fn
      {{:., meta, [{:__aliases__, _, module}, ^seed_function]}, _, _args} = node, acc ->
        if MapSet.member?(seeds_modules, module) do
          {node, [meta[:line] | acc]}
        else
          {node, acc}
        end

      {{:., meta, [{:__aliases__, _, [:Code]}, :eval_file]}, _, [path | _rest]} = node, acc
      when is_binary(path) ->
        if Regex.match?(@seeds_script, path) do
          {node, [meta[:line] | acc]}
        else
          {node, acc}
        end

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
    |> Enum.reverse()
  end

  defp issue(issue_meta, line_no) do
    format_issue(
      issue_meta,
      line_no: line_no,
      message: "Seed runs can write shared data. Run them in a synchronous test module."
    )
  end
end
