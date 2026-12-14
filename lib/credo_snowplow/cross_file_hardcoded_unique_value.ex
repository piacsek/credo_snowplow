defmodule CredoSnowplow.CrossFileHardcodedUniqueValue do
  use Credo.Check,
    run_on_all: true,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [
      owner_tables: %{},
      unique_fields: %{},
      param_map_fields: [],
      string_id_owners: [],
      scoped_unique_fields: %{}
    ],
    explanations: [
      check: """
      Each async test keeps its inserts in an open sandbox transaction. When two concurrent
      tests insert the same literal into a unique column, the second insert waits for the
      first test's transaction to end. A long holder test turns that wait into a 57014 query
      timeout, and two shared keys taken in opposite orders deadlock (40P01).

      Async modules can run together even in one file. Multiple literal ExUnit
      parameter sets in an async module can run the same insert concurrently.
      Modules with the same explicit literal group run serially, as do tests
      inside one ordinary module. The check compares configured unique columns
      on the same table across concurrent executions. It recognizes inserts
      through any factory (`insert`, `insert_list`, `params_for` and friends), a `build` that
      reaches an insert in the same test body, a struct passed to `Repo.insert`, literal
      rows passed to `Repo.insert_all`, or a param map.
      Any UUID or integer id counts too (a negative id as well: it avoids the sequence,
      not another test). Let the factory sequence generate the value, interpolate
      `System.unique_integer([:positive])` or `Ecto.UUID.generate()`, or give each execution
      its own value.

      The check compares files with each other, so it only sees every file on a full
      `mix credo` run. A run on a few paths can miss a collision with a file it did not read.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#never-reuse-a-literal-unique-value-across-async-files
      """,
      params: [
        owner_tables:
          "Maps a factory name (or the underscored struct name) to the table it writes, so " <>
            "factories for one table share their unique values. Unmapped names stand for themselves.",
        unique_fields: "Maps a table or factory name to its unique columns.",
        param_map_fields: "Unique keys reported in any atom or string keyed map literal, wherever it appears.",
        string_id_owners:
          "Tables or factories whose `id` is a string, so any string id counts. Elsewhere only UUIDs and integers do.",
        scoped_unique_fields:
          "Unique columns that are unique only within a scope, as " <>
            "`%{{owner, field} => {association, scope_field, default}}`. The scope value is read from " <>
            "the association's attributes (a keyword list, map, struct or `build(association, attrs)`) " <>
            "and falls back to the default when the association or its scope field is missing."
      ]
    ]

  alias Credo.Execution.ExecutionIssues
  alias CredoSnowplow.Helpers.AsyncTestFile

  @insert_factory_calls [:insert, :insert!, :insert_list]
  @build_calls [:build, :build_list]
  @factory_calls @insert_factory_calls ++ @build_calls ++ [:params_for, :string_params_for]
  @list_calls [:insert_list, :build_list]
  @repo_insert_calls [:insert, :insert!, :insert_or_update, :insert_or_update!]
  @insert_calls Enum.uniq(@insert_factory_calls ++ @repo_insert_calls)
  @uuid ~r/\A[[:xdigit:]]{8}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{12}\z/

  @impl true
  def run_on_all_source_files(exec, source_files, params) do
    config = config(params)

    occurrences =
      source_files
      |> Enum.flat_map(&file_occurrences(&1, config))
      |> Enum.uniq_by(fn {key, context, _, _} -> {key, context.id} end)
      |> Enum.group_by(&elem(&1, 0))

    issues =
      for {key, sites} <- occurrences,
          {_, context, file, line} <- sites,
          peers = concurrent_sites(sites, context),
          peers != [] do
        issue(key, context, file, line, peers, params)
      end

    ExecutionIssues.append(exec, issues)
    :ok
  end

  defp concurrent_sites(sites, context) do
    for {_, peer, file, line} <- sites, AsyncTestFile.concurrent?(context, peer) do
      if context.id == peer.id do
        "concurrent parameter sets"
      else
        "#{peer.name} (#{file.filename}:#{line})"
      end
    end
  end

  defp issue({owner, field, value}, context, file, line, peers, params) do
    format_issue(IssueMeta.for(file, params),
      line_no: line,
      trigger: value,
      message:
        "#{context.name} inserts #{field}: #{inspect(value)} for #{format_owner(owner)}. " <>
          "This can cause unique index contention with #{Enum.join(Enum.sort(peers), ", ")}. " <>
          "Generate a distinct value per test execution."
    )
  end

  defp format_owner({:map, _}) do
    "a param map"
  end

  defp format_owner(owner) do
    owner
  end

  defp config(params) do
    %{
      owner_tables: Params.get(params, :owner_tables, __MODULE__),
      unique_fields: Params.get(params, :unique_fields, __MODULE__),
      param_map_fields: Params.get(params, :param_map_fields, __MODULE__),
      string_id_owners: Params.get(params, :string_id_owners, __MODULE__),
      scoped_unique_fields: Params.get(params, :scoped_unique_fields, __MODULE__)
    }
  end

  defp file_occurrences(%SourceFile{} = source_file, config) do
    for {context, body} <- AsyncTestFile.concurrent_modules(SourceFile.ast(source_file), source_file.filename),
        {key, line} <- module_occurrences(body, config) do
      {key, context, source_file, line}
    end
  end

  defp module_occurrences(ast, config) do
    attributes = module_attributes(ast)
    inserted_builds = inserted_builds(ast)

    ast
    |> Macro.traverse(
      {0, []},
      fn
        {:use, _, _}, state ->
          {nil, state}

        node, {depth, acc} ->
          call = unpipe(node)
          inserted? = depth > 0 or MapSet.member?(inserted_builds, call)
          occurrences = node_occurrences(call, inserted?, attributes, config)
          {skip_struct_fields(call), {depth + insert_depth(call), occurrences ++ acc}}
      end,
      fn node, {depth, acc} -> {node, {depth - insert_depth(node), acc}} end
    )
    |> elem(1)
    |> elem(1)
  end

  defp unpipe({:|>, _, [left, {call, meta, args}]}) when is_list(args) do
    {call, meta, [left | args]}
  end

  defp unpipe(node) do
    node
  end

  defp inserted_builds(ast) do
    ast
    |> Macro.prewalk(MapSet.new(), fn
      {:__block__, _, exprs} = node, acc -> {node, block_inserted_builds(exprs, acc)}
      node, acc -> {node, acc}
    end)
    |> elem(1)
  end

  defp block_inserted_builds([], acc) do
    acc
  end

  defp block_inserted_builds([{:=, _, [{var, _, context}, value]} | rest], acc)
       when is_atom(var) and is_atom(context) do
    builds = matching_nodes(value, &build_call?/1)

    if builds != [] and inserts_variable?(rest, var) do
      block_inserted_builds(rest, MapSet.union(acc, MapSet.new(builds)))
    else
      block_inserted_builds(rest, acc)
    end
  end

  defp block_inserted_builds([_expr | rest], acc) do
    block_inserted_builds(rest, acc)
  end

  defp build_call?({call, _meta, args}) when is_list(args) do
    call_name(call) in @build_calls
  end

  defp build_call?(_node) do
    false
  end

  defp insert_call?({call, _meta, args}) when is_list(args) do
    call_name(call) in @insert_calls
  end

  defp insert_call?(_node) do
    false
  end

  defp inserts_variable?(exprs, var) do
    Enum.any?(exprs, fn expr ->
      matching_nodes(expr, &insert_call?/1) != [] and
        matching_nodes(expr, &match?({^var, _, context} when is_atom(context), &1)) != []
    end)
  end

  defp matching_nodes(ast, match?) do
    ast
    |> Macro.prewalk([], fn node, acc ->
      call = unpipe(node)
      {call, if(match?.(call), do: [call | acc], else: acc)}
    end)
    |> elem(1)
  end

  defp insert_depth({call, _meta, args}) when is_list(args) do
    if call_name(call) in @insert_calls, do: 1, else: 0
  end

  defp insert_depth(_node) do
    0
  end

  defp skip_struct_fields({:%, meta, [struct_alias, {:%{}, fields_meta, fields}]}) do
    {:%, meta, [struct_alias, {:struct_fields, fields_meta, fields}]}
  end

  defp skip_struct_fields(node) do
    node
  end

  defp node_occurrences({:%{}, _meta, _pairs} = node, _inserted?, attributes, config) do
    param_map_occurrences(node, attributes, config)
  end

  defp node_occurrences({call, meta, args}, inserted?, attributes, config) when is_list(args) do
    name = call_name(call)

    if name in @build_calls and not inserted? do
      []
    else
      call_occurrences(name, args, meta, attributes, config)
    end
  end

  defp node_occurrences(_node, _inserted?, _attributes, _config) do
    []
  end

  defp call_name({:., _, [_module, name]}) when is_atom(name) do
    name
  end

  defp call_name(name) when is_atom(name) do
    name
  end

  defp call_name(_call) do
    nil
  end

  defp call_occurrences(name, [_count, factory, attrs | _], meta, attributes, config)
       when name in @list_calls and is_atom(factory) do
    attrs_occurrences(factory, attrs, meta, attributes, config)
  end

  defp call_occurrences(name, [factory, attrs | _], meta, attributes, config)
       when name in @factory_calls and is_atom(factory) do
    attrs_occurrences(factory, attrs, meta, attributes, config)
  end

  defp call_occurrences(name, [{:%, _, [struct_alias, {:%{}, _, fields}]} | _], meta, attributes, config)
       when name in @repo_insert_calls do
    case struct_owner(struct_alias) do
      nil -> []
      owner -> fields_occurrences(owner, fields, meta, attributes, config)
    end
  end

  defp call_occurrences(:insert_all, [destination, rows | _], meta, attributes, config) when is_list(rows) do
    case bulk_owner(destination) do
      nil -> []
      owner -> Enum.flat_map(rows, &attrs_occurrences(owner, &1, meta, attributes, config))
    end
  end

  defp call_occurrences(_name, _args, _meta, _attributes, _config) do
    []
  end

  defp param_map_occurrences({:%{}, meta, pairs}, attributes, config) do
    Enum.flat_map(pairs, fn
      {key, value} when is_atom(key) or is_binary(key) ->
        field = to_string(key)

        case literal(value, attributes) do
          {:ok, literal} -> param_map_occurrence(field, literal, meta, config)
          _other -> []
        end

      _pair ->
        []
    end)
  end

  defp param_map_occurrence(field, literal, meta, config) do
    if field in config.param_map_fields do
      [{{{:map, field}, field, literal}, meta[:line]}]
    else
      []
    end
  end

  defp attrs_occurrences(factory, {:%{}, _, fields}, meta, attributes, config) do
    fields_occurrences(factory, fields, meta, attributes, config)
  end

  defp attrs_occurrences(factory, fields, meta, attributes, config) when is_list(fields) do
    fields_occurrences(factory, fields, meta, attributes, config)
  end

  defp attrs_occurrences(_factory, _attrs, _meta, _attributes, _config) do
    []
  end

  defp fields_occurrences(factory, fields, meta, attributes, config) do
    name = to_string(factory)
    owner = Map.get(config.owner_tables, name, name)

    Enum.flat_map(fields, fn
      {field, value} when is_atom(field) ->
        with true <- unique_field?(owner, field, config),
             {:ok, literal} <- literal(value, attributes),
             true <- unique_value?(owner, field, literal, config),
             {:ok, key_value} <- key_value(owner, field, literal, fields, attributes, config) do
          [{{owner, field, key_value}, meta[:line]}]
        else
          _other -> []
        end

      _field ->
        []
    end)
  end

  defp unique_field?(_owner, :id, _config) do
    true
  end

  defp unique_field?(owner, field, config) do
    field in Map.get(config.unique_fields, owner, [])
  end

  defp unique_value?(owner, :id, value, config) do
    if owner in config.string_id_owners do
      is_binary(value)
    else
      is_integer(value) or uuid?(value)
    end
  end

  defp unique_value?(_owner, _field, value, _config) do
    is_binary(value)
  end

  defp uuid?(<<_::128>>) do
    true
  end

  defp uuid?(value) when is_binary(value) do
    Regex.match?(@uuid, value)
  end

  defp uuid?(_value) do
    false
  end

  defp key_value(owner, field, literal, fields, attributes, config) do
    case Map.fetch(config.scoped_unique_fields, {owner, field}) do
      {:ok, scope} -> scoped_key_value(scope, literal, fields, attributes)
      :error -> {:ok, literal}
    end
  end

  defp scoped_key_value({association, _scope_field, _default} = scope, literal, fields, attributes) do
    case scope_value(Keyword.get(fields, association, :default), scope, attributes) do
      {:ok, scope_value} -> {:ok, "#{scope_value}/#{literal}"}
      :error -> :error
    end
  end

  defp scope_value(:default, {_association, _scope_field, default}, _attributes) do
    {:ok, default}
  end

  defp scope_value({:build, _, [association]}, {association, _scope_field, default}, _attributes) do
    {:ok, default}
  end

  defp scope_value({:build, _, [association, attrs]}, {association, _scope_field, _default} = scope, attributes) do
    association_scope(attrs, scope, attributes)
  end

  defp scope_value({:%, _, [_struct_alias, {:%{}, _, fields}]}, scope, attributes) do
    association_scope(fields, scope, attributes)
  end

  defp scope_value(association_attrs, scope, attributes) do
    association_scope(association_attrs, scope, attributes)
  end

  defp association_scope({:%{}, _, fields}, scope, attributes) do
    association_scope(fields, scope, attributes)
  end

  defp association_scope(fields, {_association, scope_field, default}, attributes) when is_list(fields) do
    if Keyword.keyword?(fields) do
      fields
      |> Keyword.get(scope_field, default)
      |> literal(attributes)
    else
      :error
    end
  end

  defp association_scope(_association_attrs, _scope, _attributes) do
    :error
  end

  defp literal(value, _attributes) when is_binary(value) or is_integer(value) do
    {:ok, value}
  end

  defp literal({:-, _, [value]}, _attributes) when is_integer(value) do
    {:ok, -value}
  end

  defp literal({:@, _, [{name, _, context}]}, attributes) when is_atom(name) and is_atom(context) do
    Map.fetch(attributes, name)
  end

  defp literal(_value, _attributes) do
    :error
  end

  defp module_attributes(ast) do
    ast
    |> Macro.prewalk(%{}, fn
      {:@, _, [{name, _, [value]}]} = node, acc when is_atom(name) and is_binary(value) ->
        {node, Map.put(acc, name, value)}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  defp bulk_owner({table, _schema}) when is_binary(table), do: table
  defp bulk_owner(table) when is_binary(table), do: table
  defp bulk_owner(schema), do: struct_owner(schema)

  defp struct_owner({:__aliases__, _, segments}) do
    segments
    |> List.last()
    |> Atom.to_string()
    |> Macro.underscore()
  end

  defp struct_owner(_struct_alias) do
    nil
  end
end
