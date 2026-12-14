defmodule CredoSnowplow.Helpers.ScopedCalls do
  @moduledoc false

  alias CredoSnowplow.Helpers.ModuleRef

  @sandbox [:Ecto, :Adapters, :SQL, :Sandbox]
  @sandbox_functions [:checkout, :mode, :start_owner!, :unboxed_run]

  def sandbox?(parts), do: parts in [@sandbox, [:Sandbox]]

  def commit_helpers(params) do
    for fun <- params[:commit_helpers] || [],
        module = params[:commit_helper_module],
        do: {ModuleRef.segments(module), fun}
  end

  def resolve_sandbox(ast, helpers) do
    sandbox = Enum.map(@sandbox_functions, &{@sandbox, &1})
    resolve(ast, sandbox ++ helpers)
  end

  # Resolve references where they are used. A later alias, including one in a sibling
  # test, must never change which callback is exempt. Limit imports to tracked calls
  # so this does not require loading modules from the project under analysis.
  def resolve(ast, helpers) do
    env = %{aliases: %{}, imports: %{}, helpers: helpers}
    {resolved, _} = Macro.traverse(ast, [env], &enter/2, &leave/2)
    resolved
  end

  defp enter({:__block__, _, _} = node, [env | _] = stack), do: {node, [env | stack]}

  defp enter({:alias, _, _} = node, [env | rest]) do
    aliases = Map.new(ModuleRef.aliases(node), fn {key, parts} -> {key, expand(parts, env)} end)
    {nil, [%{env | aliases: Map.merge(env.aliases, aliases)} | rest]}
  end

  defp enter({:import, _, [{:__aliases__, _, parts} | opts]}, [env | rest]) do
    module = expand(parts, env)

    imports =
      for {^module, fun} <- env.helpers, into: env.imports do
        {fun, {module, List.first(opts) || []}}
      end

    {nil, [%{env | imports: imports} | rest]}
  end

  defp enter({:__aliases__, meta, parts}, [env | _] = stack) do
    {{:__aliases__, meta, expand(parts, env)}, stack}
  end

  # Include the piped argument when checking import arity and callback positions.
  defp enter({:|>, _, [arg, {{:., _, [_, _]}, _, args} = call]}, stack) when is_list(args) do
    {Macro.pipe(arg, call, 0), stack}
  end

  defp enter({:|>, _, [arg, {fun, _, args} = call]}, [env | _] = stack)
       when is_map_key(env.imports, fun) and (is_list(args) or is_nil(args)) do
    enter(Macro.pipe(arg, call, 0), stack)
  end

  defp enter({fun, meta, args} = node, [env | _] = stack)
       when is_list(args) and is_map_key(env.imports, fun) do
    {parts, opts} = env.imports[fun]

    call =
      if imported?(opts, {fun, length(args)}),
        do: {{:., meta, [{:__aliases__, meta, [:"Elixir" | parts]}, fun]}, meta, args},
        else: node

    {call, stack}
  end

  defp enter(node, stack), do: {node, stack}

  defp leave({:__block__, _, _} = node, [_ | rest]), do: {node, rest}
  defp leave(node, stack), do: {node, stack}

  defp expand([:"Elixir" | parts], _env), do: parts
  defp expand([first | rest], env), do: Map.get(env.aliases, first, [first]) ++ rest

  defp imported?(opts, pair) when is_list(opts) do
    only = opts[:only]
    except = Keyword.get(opts, :except, [])
    (not is_list(only) or pair in only) and is_list(except) and pair not in except
  end

  defp imported?(_opts, _pair), do: false

  def helper_name({module, function}), do: "#{inspect(module)}.#{function}"
  def helper_name(function), do: to_string(function)
end
