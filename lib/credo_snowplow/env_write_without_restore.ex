defmodule CredoSnowplow.EnvWriteWithoutRestore do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [restoring_helpers: []],
    explanations: [
      check: """
      `Application` and `System` env are VM-global. A test file that writes them and never puts
      the previous value back leaves every later test file, in seed order, with its value. Save the
      previous value and restore it in `on_exit`, or in the `after` of a `try`. A restore written after
      the assertions does not run when an assertion fails, so one failure turns into many.

      Each test is checked with its applicable setup callbacks. For direct, unconditional
      `on_exit/2` registrations with the same literal ID, only the last callback runs.
      A write passes when an `on_exit` or an `after`
      writes the same app and key (or the same System variable) back, directly or through a `def` or
      `defp` of the file that it calls or captures (`&restore/0`), including helpers those call in turn.
      A call to such a helper from anywhere else is a write of the keys it is called with. Piped
      writes are read as unpiped calls. A restore whose key is a variable covers only the keys it can
      be matched to: the literal keys of the collection the variable was built from (module attributes
      included), traced through assignments, `<-` and the collection a callback is passed with, and
      variable keys written in that same test, setup or function. When the variable cannot be traced
      (a context or function argument), it covers the literal keys named in the test, setup or
      function that restores them and the literal keys a local restore function is called with. A
      write inside an `on_exit` or `after`
      counts as a restore.
      A test or setup that references a module listed in `restoring_helpers:` counts as restoring, for helpers
      that register their own `on_exit`.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#restore-every-environment-write-after-the-test
      """,
      params: [
        restoring_helpers: "Test helper modules that restore the env they change in their own on_exit."
      ]
    ]

  alias CredoSnowplow.Helpers.EnvScopes
  alias CredoSnowplow.Helpers.ModuleRef

  @env_writes %{
    Application: [:put_env, :delete_env, :put_all_env],
    System: [:put_env, :delete_env]
  }

  @units [:test, :setup, :setup_all, :def, :defp]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    ast = unpipe(SourceFile.ast(source_file))
    helpers = Params.get(params, :restoring_helpers, __MODULE__)

    ast
    |> EnvScopes.modules()
    |> Enum.flat_map(&module_findings(&1, helpers))
    |> Enum.sort()
    |> Enum.uniq_by(&elem(&1, 0))
    |> Enum.map(fn {line, overwritten?} -> issue(issue_meta, line, overwritten?) end)
  end

  defp module_findings(body, helpers) do
    clauses = fn_clauses(body)
    scope = %{attributes: attributes(body), aliases: ModuleRef.aliases(body), helpers: helpers}

    {findings, remaining} =
      body
      |> EnvScopes.executions(clauses)
      |> Enum.map_reduce(clauses, fn units, remaining ->
        # Named setup callbacks are already inlined in the execution.
        setups = for {kind, _, [head | _]} <- units, kind in [:def, :defp], do: fun_name(head)
        defs = reachable(units, Map.drop(clauses, setups), %{})
        {findings(units, defs, scope), Map.drop(remaining, setups ++ Map.keys(defs))}
      end)

    # Still check standalone helper definitions in support modules.
    List.flatten(findings) ++ findings([], remaining, scope)
  end

  defp reachable(_nodes, clauses, found) when map_size(clauses) == 0, do: found

  defp reachable(nodes, clauses, found) do
    names = nodes |> local_calls({MapSet.new(), nil}) |> Map.keys()
    {called, remaining} = Map.split(clauses, names)

    if map_size(called) == 0 do
      found
    else
      reachable(Map.values(called), remaining, Map.merge(called, found))
    end
  end

  defp findings(units, clauses, scope) do
    kept = EnvScopes.surviving_callbacks(units)

    if kept == units do
      Enum.map(unguarded_lines(units, clauses, scope), &{&1, false})
    else
      before = unguarded_lines(units, clauses, scope)
      kept |> unguarded_lines(reachable(kept, clauses, %{}), scope) |> Enum.map(&{&1, &1 not in before})
    end
  end

  defp unguarded_lines(units, clauses, scope) do
    ast = units ++ Map.values(clauses)

    if references_helper?(ast, scope.helpers, scope.aliases) do
      []
    else
      scope = Map.put(scope, :call_literals, call_literals(ast))

      ctx = %{
        restore_fns: restore_fns(ast, scope, clauses),
        clauses: clauses,
        scope: scope,
        sources: unit_sources(ast),
        in_restore?: false,
        bindings: [],
        literals: MapSet.new(),
        unit: nil
      }

      {restored, unguarded} = walk(ast, ctx, {[], []})

      for {line, target, unit} <- unguarded, not restored?(target, unit, restored), do: line
    end
  end

  defp references_helper?(_ast, [], _aliases), do: false

  defp references_helper?(ast, helpers, aliases) do
    {_ast, found?} =
      Macro.prewalk(ast, false, fn
        {:__aliases__, _, _parts} = node, acc ->
          {node, acc or ModuleRef.refers_to_any?(node, helpers, aliases)}

        node, acc ->
          {node, acc}
      end)

    found?
  end

  defp unpipe(ast) do
    Macro.prewalk(ast, fn
      {:|>, _, [lhs, {fun, meta, args}]} when is_list(args) -> {fun, meta, [lhs | args]}
      node -> node
    end)
  end

  defp fn_clauses(ast) do
    {_ast, clauses} =
      Macro.prewalk(ast, %{}, fn
        {unit, _, [head | _]} = node, acc when unit in [:def, :defp] ->
          case fun_name(head) do
            nil -> {node, acc}
            name -> {node, Map.update(acc, name, [node], &(&1 ++ [node]))}
          end

        node, acc ->
          {node, acc}
      end)

    clauses
  end

  defp attributes(ast) do
    {_ast, attributes} =
      Macro.prewalk(ast, %{}, fn
        {:@, _, [{name, _, [value]}]} = node, acc when is_atom(name) ->
          {node, Map.put(acc, name, literals(value, %{}))}

        node, acc ->
          {node, acc}
      end)

    attributes
  end

  defp call_literals(ast) do
    {_ast, calls} =
      Macro.prewalk(ast, %{}, fn
        {name, _, args} = node, acc when is_atom(name) and is_list(args) ->
          literals = literals(args, %{})
          {node, Map.update(acc, name, literals, &MapSet.union(&1, literals))}

        node, acc ->
          {node, acc}
      end)

    calls
  end

  defp unit_literals({unit, _, [head | _]} = node, scope) do
    own = literals(node, scope.attributes)

    if unit in [:def, :defp] do
      MapSet.union(own, Map.get(scope.call_literals, fun_name(head), MapSet.new()))
    else
      own
    end
  end

  defp unit_id({unit, meta, _args}) do
    {unit, meta[:line]}
  end

  defp restore_fns(ast, scope, clauses) do
    ast
    |> direct_restore_calls(scope)
    |> close_restore_fns(clauses, scope, 10)
  end

  defp close_restore_fns(calls, _clauses, _scope, 0) do
    calls
  end

  defp close_restore_fns(calls, clauses, scope, depth) do
    next =
      Enum.reduce(calls, calls, fn {name, entries}, acc ->
        clauses
        |> Map.get(name, [])
        |> Enum.reduce(acc, &merge_calls(&2, clause_restore_calls(&1, entries, scope)))
      end)

    if next == calls do
      calls
    else
      close_restore_fns(next, clauses, scope, depth - 1)
    end
  end

  defp clause_restore_calls({_unit, _, [head | _] = args} = clause, entries, scope) do
    own = unit_literals(clause, scope)
    body = List.last(args)

    head
    |> bindings(entries)
    |> Enum.reduce(%{}, fn {binding, literals, id}, acc ->
      calls =
        body
        |> local_calls({MapSet.union(own, literals), id})
        |> Map.new(fn {name, found} ->
          {name, Enum.map(found, fn {call_args, lits, call_id} -> {bind(call_args, binding), lits, call_id} end)}
        end)

      merge_calls(acc, calls)
    end)
  end

  defp merge_calls(left, right) do
    Map.merge(left, right, fn _name, l, r -> Enum.uniq(l ++ r) end)
  end

  defp direct_restore_calls(ast, scope) do
    {_ast, calls} =
      Macro.prewalk(ast, %{}, fn
        {unit, _, [_ | _]} = node, acc when unit in @units ->
          {node, merge_calls(acc, unit_restore_calls(node, scope))}

        node, acc ->
          {node, acc}
      end)

    calls
  end

  defp unit_restore_calls(unit, scope) do
    literals = unit_literals(unit, scope)
    id = unit_id(unit)

    {_ast, calls} =
      Macro.prewalk(unit, %{}, fn node, acc ->
        case restore_body(node) do
          nil ->
            {node, acc}

          body ->
            {node, merge_calls(acc, local_calls(body, {literals, id}))}
        end
      end)

    calls
  end

  defp restore_body({:on_exit, _, [_ | _] = args}) do
    args
  end

  defp restore_body({{:., _, [{:__aliases__, _, [:ExUnit, :Callbacks]}, :on_exit]}, _, args}) do
    args
  end

  defp restore_body({:try, _, [opts]}) when is_list(opts) do
    Keyword.get(opts, :after)
  end

  defp restore_body(_node) do
    nil
  end

  defp local_calls(body, {literals, id}) do
    {_ast, calls} =
      Macro.prewalk(body, %{}, fn
        {:&, _, [{:/, _, [{name, _, context}, arity]}]} = node, acc
        when is_atom(name) and is_atom(context) and is_integer(arity) ->
          entry = {List.duplicate(unknown(), arity), literals, id}
          {node, Map.update(acc, name, [entry], &[entry | &1])}

        {name, _, args} = node, acc when is_atom(name) and is_list(args) ->
          entry = {strip(args), literals, id}
          {node, Map.update(acc, name, [entry], &[entry | &1])}

        node, acc ->
          {node, acc}
      end)

    calls
  end

  defp walk({:on_exit, _, [_ | _] = args}, ctx, acc) do
    walk(args, %{ctx | in_restore?: true}, acc)
  end

  defp walk({{:., _, [{:__aliases__, _, [:ExUnit, :Callbacks]}, :on_exit]}, _, args}, ctx, acc) do
    walk(args, %{ctx | in_restore?: true}, acc)
  end

  defp walk({:try, _, [opts]}, ctx, acc) when is_list(opts) do
    walk_opts(opts, ctx, acc)
  end

  defp walk({unit, _, [head | _] = args} = node, ctx, acc) when unit in @units do
    calls = if unit in [:def, :defp], do: Map.get(ctx.restore_fns, fun_name(head)), else: nil
    ctx = %{ctx | literals: unit_literals(node, ctx.scope), unit: unit_id(node)}

    ctx =
      if calls do
        %{ctx | in_restore?: true, bindings: bindings(head, calls)}
      else
        %{ctx | bindings: []}
      end

    {opts, rest} = List.pop_at(args, -1)
    walk_opts(opts, ctx, walk(rest, ctx, acc))
  end

  defp walk(
         {{:., meta, [{:__aliases__, _, [module]}, fun]}, _, args} = node,
         ctx,
         acc
       ) do
    if fun in Map.get(@env_writes, module, []) do
      acc =
        module
        |> targets(fun, args)
        |> Enum.reduce(acc, &record_target(&1, meta[:line], ctx, &2))

      walk(args, ctx, acc)
    else
      walk_children(node, ctx, acc)
    end
  end

  defp walk(
         {:&, meta, [{:/, _, [{name, _, context}, arity]}]},
         %{in_restore?: false, restore_fns: fns} = ctx,
         acc
       )
       when is_atom(name) and is_atom(context) and is_integer(arity) and is_map_key(fns, name) do
    restore_fn_call(name, meta, List.duplicate(unknown(), arity), ctx, acc)
  end

  defp walk({name, meta, args} = node, %{in_restore?: false, restore_fns: fns} = ctx, acc)
       when is_atom(name) and is_list(args) and is_map_key(fns, name) do
    walk_children(node, ctx, restore_fn_call(name, meta, args, ctx, acc))
  end

  defp walk(node, ctx, acc) do
    walk_children(node, ctx, acc)
  end

  defp record_target(target, _line, %{in_restore?: true} = ctx, {restored, unguarded}) do
    {restore_targets(target, ctx) ++ restored, unguarded}
  end

  defp record_target(target, line, ctx, {restored, unguarded}) do
    {restored, [{line, target, ctx.unit} | unguarded]}
  end

  defp restore_fn_call(name, meta, args, ctx, {restored, unguarded}) do
    writes =
      name
      |> call_writes(strip(args), ctx, 10)
      |> Enum.uniq()
      |> Enum.map(&{meta[:line], &1, ctx.unit})

    {restored, writes ++ unguarded}
  end

  defp call_writes(_name, _args, _ctx, 0) do
    []
  end

  defp call_writes(name, args, ctx, depth) do
    ctx.clauses
    |> Map.get(name, [])
    |> Enum.flat_map(fn {_unit, _, [head | _] = clause_args} ->
      params = params(head)
      body = List.last(clause_args)

      if length(params) == length(args) do
        binding = binding(params, args)
        nested = nested_writes(body, binding, ctx, depth)
        Enum.map(env_write_targets(body), &substitute(&1, binding)) ++ nested
      else
        []
      end
    end)
  end

  defp nested_writes(body, binding, ctx, depth) do
    body
    |> local_calls({MapSet.new(), nil})
    |> Enum.filter(fn {name, _found} -> Map.has_key?(ctx.restore_fns, name) end)
    |> Enum.flat_map(fn {name, found} ->
      Enum.flat_map(found, fn {call_args, _literals, _id} ->
        call_writes(name, bind(call_args, binding), ctx, depth - 1)
      end)
    end)
  end

  defp env_write_targets(body) do
    {_ast, targets} =
      Macro.prewalk(body, [], fn
        {{:., _, [{:__aliases__, _, [module]}, fun]}, _, args} = node, acc when is_list(args) ->
          if fun in Map.get(@env_writes, module, []) do
            {node, targets(module, fun, args) ++ acc}
          else
            {node, acc}
          end

        node, acc ->
          {node, acc}
      end)

    targets
  end

  defp walk_children({form, _, args}, ctx, acc) when is_list(args) do
    walk(args, ctx, walk(form, ctx, acc))
  end

  defp walk_children({left, right}, ctx, acc) do
    walk(right, ctx, walk(left, ctx, acc))
  end

  defp walk_children(list, ctx, acc) when is_list(list) do
    Enum.reduce(list, acc, &walk(&1, ctx, &2))
  end

  defp walk_children(_node, _ctx, acc) do
    acc
  end

  defp walk_opts(opts, ctx, acc) when is_list(opts) do
    if Keyword.keyword?(opts) do
      Enum.reduce(opts, acc, fn
        {:after, body}, acc -> walk(body, %{ctx | in_restore?: true}, acc)
        {_key, body}, acc -> walk(body, ctx, acc)
      end)
    else
      walk(opts, ctx, acc)
    end
  end

  defp walk_opts(opts, ctx, acc) do
    walk(opts, ctx, acc)
  end

  defp bindings(head, calls) do
    params = params(head)

    calls
    |> Enum.filter(fn {args, _literals, _unit} -> length(args) == length(params) end)
    |> Enum.map(fn {args, literals, unit} -> {binding(params, args), literals, unit} end)
  end

  defp binding(params, args) do
    params
    |> Enum.zip(args)
    |> Enum.flat_map(fn
      {{name, _, context}, arg} when is_atom(name) and is_atom(context) -> [{name, arg}]
      _pair -> []
    end)
    |> Map.new()
  end

  defp bind(ast, binding) do
    Macro.prewalk(ast, fn
      {name, _, context} = node when is_atom(name) and is_atom(context) ->
        strip(Map.get(binding, name, node))

      node ->
        node
    end)
  end

  defp params({:when, _, [head | _]}) do
    params(head)
  end

  defp params({_name, _, params}) when is_list(params) do
    params
  end

  defp params(_head) do
    []
  end

  defp restore_targets(target, %{bindings: []} = ctx) do
    [{target, restore_literals(target, [ctx.unit], %{}, ctx.literals, ctx), ctx.unit}]
  end

  defp restore_targets(target, %{bindings: bindings} = ctx) do
    Enum.map(bindings, fn {binding, call_literals, call_unit} ->
      fallback = MapSet.union(ctx.literals, call_literals)

      {substitute(target, binding), restore_literals(target, [ctx.unit, call_unit], binding, fallback, ctx), call_unit}
    end)
  end

  defp restore_literals(target, unit_ids, binding, fallback, ctx) do
    maps = [
      Map.new(binding, fn {name, arg} -> {name, [arg]} end)
      | Enum.map(unit_ids, &Map.get(ctx.sources, &1, %{}))
    ]

    parts = target |> Tuple.to_list() |> tl() |> Enum.filter(&dynamic?/1)

    case trace(
           Enum.flat_map(parts, &vars/1),
           maps,
           ctx.scope.attributes,
           MapSet.new(),
           literals(parts, ctx.scope.attributes)
         ) do
      {:ok, literals} -> literals
      :error -> fallback
    end
  end

  defp trace([], _maps, _attributes, _seen, found) do
    {:ok, found}
  end

  defp trace([var | rest], maps, attributes, seen, found) do
    exprs =
      maps
      |> Enum.flat_map(&Map.get(&1, var, []))
      |> Enum.reject(&(vars(&1) == [var] and MapSet.size(literals(&1, attributes)) == 0))

    cond do
      MapSet.member?(seen, var) ->
        trace(rest, maps, attributes, seen, found)

      exprs == [] ->
        :error

      true ->
        trace(
          Enum.flat_map(exprs, &vars/1) ++ rest,
          maps,
          attributes,
          MapSet.put(seen, var),
          MapSet.union(found, literals(exprs, attributes))
        )
    end
  end

  defp unit_sources(ast) do
    {_ast, units} =
      Macro.prewalk(ast, %{}, fn
        {unit, _, [_ | _]} = node, acc when unit in @units ->
          {node, Map.put(acc, unit_id(node), sources(node))}

        node, acc ->
          {node, acc}
      end)

    units
  end

  defp sources(unit) do
    {_ast, found} =
      Macro.prewalk(unit, %{}, fn
        {op, _, [pattern, expr]} = node, acc when op in [:=, :<-] ->
          {node, add_sources(acc, pattern, [expr])}

        {_call, _, args} = node, acc when is_list(args) ->
          {node, callback_sources(acc, args)}

        node, acc ->
          {node, acc}
      end)

    found
  end

  defp callback_sources(acc, args) do
    {callbacks, others} = Enum.split_with(args, &callback?/1)

    if others == [] do
      acc
    else
      Enum.reduce(callbacks, acc, &callback_source(&1, &2, others))
    end
  end

  defp callback_source({:fn, _, clauses}, acc, others) do
    Enum.reduce(clauses, acc, fn
      {:->, _, [params, _body]}, acc -> add_sources(acc, params, others)
      _clause, acc -> acc
    end)
  end

  defp callback_source({:&, _, [body]}, acc, others) do
    add_sources(acc, body, others)
  end

  defp callback?({:fn, _, clauses}) when is_list(clauses) do
    true
  end

  defp callback?({:&, _, [{:/, _, _}]}) do
    false
  end

  defp callback?({:&, _, [body]}) do
    not is_integer(body)
  end

  defp callback?(_arg) do
    false
  end

  defp add_sources(acc, pattern, exprs) do
    pattern
    |> vars()
    |> Enum.reduce(acc, fn var, acc -> Map.update(acc, var, exprs, &Enum.uniq(&1 ++ exprs)) end)
  end

  defp vars(ast) do
    {_ast, found} =
      Macro.prewalk(ast, [], fn
        {:@, _, _}, acc -> {nil, acc}
        {:&, _, [index]} = node, acc when is_integer(index) -> {node, [{:&, index} | acc]}
        {name, _, context} = node, acc when is_atom(name) and is_atom(context) -> {node, [name | acc]}
        node, acc -> {node, acc}
      end)

    Enum.uniq(found)
  end

  defp substitute(target, binding) do
    target
    |> Tuple.to_list()
    |> Enum.map(&bind(&1, binding))
    |> List.to_tuple()
  end

  defp fun_name({:when, _, [head | _]}) do
    fun_name(head)
  end

  defp fun_name({name, _, _}) when is_atom(name) do
    name
  end

  defp fun_name(_head) do
    nil
  end

  defp targets(:System, :put_env, [{:%{}, _, pairs}] = args) do
    if Enum.all?(pairs, &match?({_name, _value}, &1)) do
      Enum.map(pairs, fn {name, _value} -> {:System, strip(name)} end)
    else
      [target(:System, :put_env, args)]
    end
  end

  defp targets(module, fun, args) do
    [target(module, fun, args)]
  end

  defp target(:Application, :put_all_env, [env | _]) do
    {:Application, strip(env), :*}
  end

  defp target(:Application, _fun, [app, key | _]) do
    {:Application, strip(app), strip(key)}
  end

  defp target(:Application, _fun, _args) do
    {:Application, unknown(), unknown()}
  end

  defp target(:System, _fun, [name | _]) do
    {:System, strip(name)}
  end

  defp target(:System, _fun, _args) do
    {:System, unknown()}
  end

  defp unknown do
    {:unknown, [], __MODULE__}
  end

  defp restored?(target, unit, restored) do
    Enum.any?(restored, fn {restore, literals, restore_unit} ->
      matches?(restore, target, {literals, unit == restore_unit})
    end)
  end

  defp matches?(restore, target, scope) when tuple_size(restore) == tuple_size(target) do
    [restore_module | restore_parts] = Tuple.to_list(restore)
    [target_module | target_parts] = Tuple.to_list(target)

    restore_module == target_module and
      restore_parts
      |> Enum.zip(target_parts)
      |> Enum.all?(fn {restore_part, target_part} -> part_matches?(restore_part, target_part, scope) end)
  end

  defp matches?(_restore, _target, _scope) do
    false
  end

  defp part_matches?(:*, _target_part, _scope) do
    true
  end

  defp part_matches?(part, part, _scope) do
    true
  end

  defp part_matches?(restore_part, target_part, {literals, same_unit?}) do
    cond do
      literal?(target_part) ->
        MapSet.member?(literals(restore_part, %{}), target_part) or
          (dynamic?(restore_part) and MapSet.member?(literals, target_part))

      same_unit? ->
        dynamic?(restore_part) and dynamic?(target_part)

      true ->
        false
    end
  end

  defp literal?({:__aliases__, _, parts}) do
    Enum.all?(parts, &is_atom/1)
  end

  defp literal?(ast) do
    is_atom(ast) or is_binary(ast)
  end

  defp literals(ast, attributes) do
    {_ast, found} =
      Macro.prewalk(ast, MapSet.new(), fn
        {:__aliases__, _, _} = node, acc ->
          {node, MapSet.put(acc, strip(node))}

        {:@, _, [{name, _, context}]} = node, acc when is_atom(name) and is_atom(context) ->
          {node, MapSet.union(acc, Map.get(attributes, name, MapSet.new()))}

        node, acc when is_atom(node) or is_binary(node) ->
          {node, MapSet.put(acc, node)}

        node, acc ->
          {node, acc}
      end)

    found
  end

  defp dynamic?(ast) do
    {_ast, found?} =
      Macro.prewalk(ast, false, fn
        {:@, _, _}, acc -> {nil, acc}
        {:&, _, [index]} = node, _acc when is_integer(index) -> {node, true}
        {name, _, context} = node, _acc when is_atom(name) and is_atom(context) -> {node, true}
        node, acc -> {node, acc}
      end)

    found?
  end

  defp strip(ast) do
    Macro.prewalk(ast, &Macro.update_meta(&1, fn _meta -> [] end))
  end

  defp issue(issue_meta, line_no, true) do
    format_issue(issue_meta,
      line_no: line_no,
      message:
        "A later on_exit replaces the cleanup for this environment write. Use distinct callback IDs or unnamed on_exit/1 callbacks."
    )
  end

  defp issue(issue_meta, line_no, false) do
    format_issue(issue_meta,
      line_no: line_no,
      message:
        "This changes Application or System env and does not restore it in on_exit or in the after of a try. Save the previous value and put it back in on_exit, so a failed assertion does not leak it into the next test file."
    )
  end
end
