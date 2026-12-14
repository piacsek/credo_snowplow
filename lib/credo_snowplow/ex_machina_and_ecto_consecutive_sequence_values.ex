defmodule CredoSnowplow.ExMachinaAndEctoConsecutiveSequenceValues do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [sequence_fields: %{}, repo_modules: []],
    explanations: [
      check: """
      Set `sequence_fields` to catch consecutive values expected from two inserts on the same factory or schema.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#allow-gaps-in-generated-ids
      """,
      params: [
        sequence_fields: "Sequence fields by factory or underscored schema name.",
        repo_modules: "Exact repos for struct inserts."
      ]
    ]

  use CredoSnowplow.Helpers.RequiredParams,
    required: [sequence_fields: {:field_map, %{"invoice" => [:id]}}],
    optional: [repo_modules: {:module_list, [Acme.Repo]}]

  alias CredoSnowplow.Helpers.InsertOwner
  alias CredoSnowplow.Helpers.ModuleRef
  alias CredoSnowplow.Helpers.StatementBlocks

  def run(%SourceFile{} = file, params \\ []) do
    fields = Params.get(params, :sequence_fields, __MODULE__)
    repos = params |> Params.get(:repo_modules, __MODULE__) |> Enum.map(&ModuleRef.segments/1)
    meta = IssueMeta.for(file, params)

    for line <- StatementBlocks.flat_map(SourceFile.ast(file), [], &lines(&1, fields, repos)) do
      format_issue(meta,
        line_no: line,
        message:
          "Sequence values can have gaps after concurrent inserts or rollbacks. Use the value returned by each insert."
      )
    end
  end

  defp lines(statements, fields, repos) do
    {lines, _} =
      Enum.flat_map_reduce(statements, %{}, fn
        {:=, _, [{var, _, nil}, call]}, bindings ->
          {[], Map.put(bindings, var, insert(call, repos))}

        {:=, _, [{:ok, {var, _, nil}}, {{:., _, [repo, :insert]}, _, args}]}, bindings ->
          {[], Map.put(bindings, var, struct_insert(repo, args, repos))}

        {:=, _, _}, _ ->
          {[], %{}}

        {:assert, meta, [{op, _, [left, right]} | _]}, bindings when op in [:==, :===] ->
          if consecutive?(left, right, bindings, fields) or consecutive?(right, left, bindings, fields),
            do: {[meta[:line]], bindings},
            else: {[], bindings}

        {:assert, _, [{:=, _, _} | _]}, _ ->
          {[], %{}}

        _, bindings ->
          {[], bindings}
      end)

    lines
  end

  defp insert({fun, _, [factory | opts]}, _) when fun in [:insert, :insert!] and is_atom(factory) do
    attributes({:factory, factory}, Atom.to_string(factory), opts)
  end

  defp insert({{:., _, [repo, :insert!]}, _, args}, repos), do: struct_insert(repo, args, repos)
  defp insert(_, _), do: nil

  defp struct_insert({:__aliases__, _, repo}, [{:%, _, [schema, attrs]} | _], repos) do
    if repo in repos and match?({:__aliases__, _, _}, schema) do
      attributes({repo, Macro.to_string(schema)}, InsertOwner.schema(schema), [attrs])
    end
  end

  defp struct_insert(_, _, _), do: nil

  defp attributes(key, owner, []), do: {key, owner, []}
  defp attributes(key, owner, [{:%{}, _, pairs}]), do: attributes(key, owner, [pairs])

  defp attributes(key, owner, [pairs]) do
    if Keyword.keyword?(pairs), do: {key, owner, Keyword.keys(pairs)}
  end

  defp attributes(_, _, _), do: nil

  defp consecutive?(next, {:+, _, [prev, 1]}, bindings, fields) do
    with {a, field} <- access(next),
         {b, ^field} <- access(prev),
         true <- a != b,
         {key, owner, attrs} <- bindings[a],
         {^key, ^owner, other} <- bindings[b] do
      field in Map.get(fields, owner, []) and field not in attrs and field not in other
    else
      _ -> false
    end
  end

  defp consecutive?(_, _, _, _), do: false

  defp access({{:., _, [{name, _, nil}, field]}, meta, []}) do
    if meta[:no_parens], do: {name, field}
  end

  defp access(_), do: nil
end
