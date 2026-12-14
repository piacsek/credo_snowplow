defmodule CredoSnowplow.Helpers.PostgresQuery do
  @moduledoc false

  alias CredoSnowplow.Helpers.ModuleRef
  alias CredoSnowplow.Helpers.ScopedCalls

  @sql [:Ecto, :Adapters, :SQL]
  @functions [:query, :query!]

  def calls(ast, repos, names) do
    modules = Enum.map(repos, &ModuleRef.segments/1)
    imports = for module <- [@sql | modules], fun <- @functions, do: {module, fun}

    ast
    |> ScopedCalls.resolve(imports)
    |> Macro.prewalk([], fn node, acc ->
      case query(node, modules) do
        {line, sql} -> {node, collect(sql, names, line, acc)}
        nil -> {node, acc}
      end
    end)
    |> elem(1)
    |> Enum.reverse()
  end

  defp query({{:., _, [{:__aliases__, _, @sql}, fun]}, meta, [{:__aliases__, _, repo}, sql | _]}, modules)
       when fun in @functions and is_binary(sql) do
    if repo in modules, do: {meta[:line], sql}
  end

  defp query({{:., _, [{:__aliases__, _, repo}, fun]}, meta, [sql | _]}, modules)
       when fun in @functions and is_binary(sql) do
    if repo in modules, do: {meta[:line], sql}
  end

  defp query(_, _), do: nil

  # Keep quoted data and comments opaque. A function name must be a complete
  # identifier followed by a parenthesis, optionally qualified by pg_catalog.
  @token ~r"""
    --[^\r\n]* | (?<block>/\*(?:[^*/]|/(?!\*)|\*(?!/)|(?&block))*\*/)
    | [eE]'(?:\\.|''|[^'\\])*' | '(?:''|[^'])*'
    | \$(?<tag>[a-zA-Z_][a-zA-Z_0-9]*|)\$.*?\$\k<tag>\$
    | "(?:""|[^"])*" | [\w$]+ | \S
  """sxu

  defp collect(sql, names, line, acc) do
    tokens =
      for [token] <- Regex.scan(@token, sql, capture: :first),
          not String.starts_with?(token, ["--", "/*"]),
          do: identifier(token)

    case executed_function(tokens, names) do
      nil -> acc
      name -> [{line, name} | acc]
    end
  end

  defp identifier("\"" <> rest), do: binary_part(rest, 0, byte_size(rest) - 1)
  defp identifier(token), do: String.downcase(token, :ascii)

  # Plain EXPLAIN plans the statement. ANALYZE also executes it.
  defp executed_function(["explain", "(" | rest], names) do
    {options, query} = Enum.split_while(rest, &(&1 != ")"))
    if analyze?(options), do: function(query, names)
  end

  defp executed_function(["explain", mode | rest], names) when mode in ["analyze", "analyse"],
    do: function(rest, names)

  defp executed_function([statement | rest], names)
       when statement in ~w(select with values insert update delete merge) do
    function(rest, names)
  end

  defp executed_function(_, _names), do: nil

  defp analyze?([mode, value | _]) when mode in ["analyze", "analyse"], do: value in [",", "true", "on", "1"]
  defp analyze?([mode]), do: mode in ["analyze", "analyse"]
  defp analyze?([_ | rest]), do: analyze?(rest)
  defp analyze?([]), do: false

  defp function([schema, ".", name, "(" | rest], names) do
    if schema == "pg_catalog" and name in names, do: name, else: function(rest, names)
  end

  defp function([name, "(" | rest], names) do
    if name in names, do: name, else: function(rest, names)
  end

  defp function([_ | rest], names), do: function(rest, names)
  defp function([], _names), do: nil
end
