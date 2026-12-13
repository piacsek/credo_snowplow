defmodule CredoSnowplow.GlobalStateWithAsync do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [sync_only: []],
    explanations: [
      check: """
      Async test files run next to each other in one VM. A call that changes VM-global state
      (`Application.delete_env/2`, `System.put_env/2`, `:persistent_term.put/2`, `Process.register/2`,
      `Calendar.put_time_zone_database/1`, `:meck.new/2` and similar) changes it for every test running
      at the same time. Test helpers that do the same are listed by exact module, function and arity in
      the `sync_only:` param, and are reported whether they are called qualified, through an alias,
      or through an import.

      Move the test to a sync module, or pass the value in explicitly. `Application.put_env/3`
      and Mock have their own checks.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#never-write-global-state-in-async-files
      """,
      params: [
        sync_only: "Test helpers, as `{Module, :function, arity}`, that change VM-global state."
      ]
    ]

  alias CredoSnowplow.Helpers.AsyncTestFile

  @global_setters %{
    [:Application] => [:delete_env, :put_all_env],
    [:System] => [:put_env, :delete_env],
    [:Process] => [:register],
    [:Calendar] => [:put_time_zone_database],
    :application => [:set_env, :unset_env],
    :persistent_term => [:put, :erase],
    :meck => [:new]
  }

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    ast = SourceFile.ast(source_file)

    if AsyncTestFile.async_true?(ast) do
      sync_only =
        params
        |> Params.get(:sync_only, __MODULE__)
        |> Enum.map(fn {module, fun, arity} -> {inspect(module), fun, arity} end)

      scope = %{aliases: aliases(ast), imports: imports(ast), sync_only: sync_only}

      ast
      |> Macro.prewalk([], fn node, found -> {node, collect(node, scope, found)} end)
      |> elem(1)
      |> Enum.reverse()
      |> Enum.map(fn {name, line_no} -> issue(issue_meta, name, line_no) end)
    else
      []
    end
  end

  defp collect({macro, meta, [callbacks]}, scope, found) when macro in [:setup, :setup_all] do
    callbacks
    |> List.wrap()
    |> Enum.reduce(found, fn
      {module, fun}, acc when is_atom(fun) ->
        if sync_only?(expand(module, scope.aliases), fun, 1, scope.sync_only) do
          [{"#{display(module)}.#{fun}", meta[:line]} | acc]
        else
          acc
        end

      fun, acc when is_atom(fun) ->
        if Enum.any?(scope.imports, &sync_only?(&1, fun, 1, scope.sync_only)) do
          [{"#{fun}", meta[:line]} | acc]
        else
          acc
        end

      _callback, acc ->
        acc
    end)
  end

  defp collect({{:., meta, [module, fun]}, _, args}, scope, found) when is_list(args) do
    cond do
      fun in Map.get(@global_setters, module_key(module), []) ->
        [{"#{display(module)}.#{fun}", meta[:line]} | found]

      sync_only?(expand(module, scope.aliases), fun, length(args), scope.sync_only) ->
        [{"#{display(module)}.#{fun}", meta[:line]} | found]

      true ->
        found
    end
  end

  defp collect({fun, meta, args}, scope, found) when is_atom(fun) and is_list(args) do
    if Enum.any?(scope.imports, &sync_only?(&1, fun, length(args), scope.sync_only)) do
      [{"#{fun}", meta[:line]} | found]
    else
      found
    end
  end

  defp collect(_node, _scope, found) do
    found
  end

  defp module_key({:__aliases__, _, parts}) do
    parts
  end

  defp module_key(module) when is_atom(module) do
    module
  end

  defp module_key(_module) do
    nil
  end

  defp display({:__aliases__, _, parts}) do
    Enum.join(parts, ".")
  end

  defp display(module) do
    inspect(module)
  end

  defp sync_only?(nil, _fun, _arity, _sync_only) do
    false
  end

  defp sync_only?(module, fun, arity, sync_only) do
    {module, fun, arity} in sync_only
  end

  defp expand({:__aliases__, _, [first | rest] = parts}, aliases) do
    if Enum.all?(parts, &is_atom/1) do
      expand_alias(first, rest, aliases)
    end
  end

  defp expand(_module, _aliases) do
    nil
  end

  defp expand_alias(first, rest, aliases) do
    case Map.fetch(aliases, first) do
      {:ok, full} -> Enum.join([full | rest], ".")
      :error -> Enum.join([first | rest], ".")
    end
  end

  defp aliases(ast) do
    ast
    |> Macro.prewalk(%{}, fn
      {:alias, _, [{:__aliases__, _, parts}]} = node, acc ->
        {node, put_alias(acc, List.last(parts), parts)}

      {:alias, _, [{:__aliases__, _, parts}, [as: {:__aliases__, _, [as]}]]} = node, acc ->
        {node, put_alias(acc, as, parts)}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  defp imports(ast) do
    ast
    |> Macro.prewalk([], fn
      {:import, _, [{:__aliases__, _, parts} | _opts]} = node, acc ->
        {node, if(Enum.all?(parts, &is_atom/1), do: [Enum.join(parts, ".") | acc], else: acc)}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  defp put_alias(aliases, name, parts) do
    if Enum.all?(parts, &is_atom/1) do
      Map.put(aliases, name, Enum.join(parts, "."))
    else
      aliases
    end
  end

  defp issue(issue_meta, name, line_no) do
    format_issue(issue_meta,
      line_no: line_no,
      trigger: name,
      message:
        "#{name} changes global state that concurrent async tests share. Move the test to a sync module or pass the value in explicitly."
    )
  end
end
