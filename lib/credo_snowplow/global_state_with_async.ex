defmodule CredoSnowplow.GlobalStateWithAsync do
  use Credo.Check,
    run_on_all: true,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [sync_only: []],
    explanations: [
      check: """
      Async test modules run next to each other in one VM. A call that changes VM-global state
      (`Application.delete_env/2`, `System.put_env/2`, `:persistent_term.put/2`, `Process.register/2`,
      `Calendar.put_time_zone_database/1`, `:meck.new/2` and similar) changes it for every test running
      at the same time. Test helpers that do the same are listed by exact module, function and arity in
      the `sync_only:` param, and are reported whether they are called qualified, through an alias,
      or through an import.

      File.cd and File.cd! change the working directory for the entire VM, including
      during callbacks. Use absolute paths or pass cd: to System.cmd/3.

      Named ETS tables and local Agent and GenServer names can collide across async
      modules or concurrent parameter sets. The same applies to Telemetry handler IDs,
      nonzero TCP listening ports on overlapping addresses and writes to fixed paths
      under System.tmp_dir!(). The check compares literal resources in the
      files Credo scans. Run Credo across the full test suite to see cross-file conflicts.

      Move the test to a sync module, or pass the value in explicitly. `Application.put_env/3`
      and Mock have their own checks.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#never-write-global-state-in-async-files
      """,
      params: [
        sync_only: "Test helpers, as `{Module, :function, arity}`, that change VM-global state."
      ]
    ]

  alias Credo.Execution.ExecutionIssues
  alias CredoSnowplow.Helpers.AsyncTestFile
  alias CredoSnowplow.Helpers.ScopedCalls
  alias CredoSnowplow.Helpers.TcpListener
  alias CredoSnowplow.Helpers.TempPathWrites

  @resource_calls [
    {[:Path], :join},
    {[:System], :tmp_dir!},
    {[:File], :write},
    {[:File], :write!},
    {[:File], :cd},
    {[:File], :cd!},
    {[:Agent], :start},
    {[:Agent], :start_link},
    {[:GenServer], :start},
    {[:GenServer], :start_link}
  ]

  @global_setters %{
    [:Application] => [:delete_env, :put_all_env],
    [:System] => [:put_env, :delete_env],
    [:Process] => [:register],
    [:Calendar] => [:put_time_zone_database],
    :application => [:set_env, :unset_env],
    :persistent_term => [:put, :erase],
    :meck => [:new]
  }

  @impl true
  def run_on_all_source_files(exec, source_files, params) do
    ExecutionIssues.append(exec, issues(source_files, params))
    :ok
  end

  @impl true
  def run(%SourceFile{} = source_file, params \\ []), do: issues([source_file], params)

  defp issues(source_files, params) do
    sync_only =
      params
      |> Params.get(:sync_only, __MODULE__)
      |> Enum.map(fn {module, fun, arity} -> {inspect(module), fun, arity} end)

    source_files
    |> Enum.flat_map(&file_calls(&1, params, sync_only))
    |> Enum.group_by(fn {key, _, _, _} -> resource_group(key) end)
    |> Enum.flat_map(&report_calls/1)
    |> Enum.sort_by(&{&1.filename, &1.line_no})
  end

  defp file_calls(file, params, sync_only) do
    meta = IssueMeta.for(file, params)

    for {context, body} <- AsyncTestFile.concurrent_modules(SourceFile.ast(file), file.filename),
        {key, line} <- calls(body, sync_only) do
      {key, line, context, meta}
    end
  end

  defp calls(body, sync_only) do
    scope = %{aliases: aliases(body), imports: imports(body), sync_only: sync_only}
    {_, setters} = Macro.prewalk(body, [], fn node, acc -> {node, collect(node, scope, acc)} end)

    body
    |> ScopedCalls.resolve(@resource_calls)
    |> Macro.prewalk(setters, fn node, acc -> {node, resource(node, acc)} end)
    |> elem(1)
  end

  defp resource_group({:tcp, port, family, _address}), do: {:tcp, port, family}
  defp resource_group(key), do: key

  defp overlap?({:tcp, _, _, left}, {:tcp, _, _, right}), do: left == right or :any in [left, right]
  defp overlap?(_, _), do: true

  # A directory change affects any concurrent reader. Named resources need
  # a second creator, which may be another parameter set at the same line.
  defp report_calls({key, calls}) when is_binary(key) do
    Enum.map(calls, fn {_, line, _, meta} -> issue(meta, key, line) end)
  end

  defp report_calls({_group, calls}) do
    peers = calls |> Enum.map(fn {key, _, context, _} -> {key, context} end) |> Enum.uniq()

    for {key, line, context, meta} <- calls,
        Enum.any?(peers, fn {other, peer} -> overlap?(key, other) and AsyncTestFile.concurrent?(context, peer) end) do
      issue(meta, key, line)
    end
  end

  defp resource({{:., _, [{:__aliases__, _, [:File]}, fun]}, meta, args}, acc)
       when (fun == :cd and length(args) == 1) or (fun == :cd! and length(args) in [1, 2]) do
    [{"File.#{fun}", meta[:line]} | acc]
  end

  defp resource({{:., _, [:ets, :new]}, meta, [name, opts]}, acc) when is_list(opts) do
    if :named_table in opts, do: register(:ets, name, meta, acc), else: acc
  end

  defp resource({{:., _, [{:__aliases__, _, [module]}, fun]}, meta, args}, acc)
       when fun in [:start, :start_link] and
              ((module == :Agent and length(args) in [2, 4]) or (module == :GenServer and length(args) == 3)) do
    opts = List.last(args)
    if is_list(opts), do: register(:process, opts[:name], meta, acc), else: acc
  end

  defp resource({{:., _, [:telemetry, fun]}, meta, [id, _, _, _]}, acc)
       when fun in [:attach, :attach_many] do
    if Macro.quoted_literal?(id), do: [{{:telemetry, Macro.to_string(id)}, meta[:line]} | acc], else: acc
  end

  defp resource({{:., _, [:gen_tcp, :listen]}, meta, [port, options]}, acc) do
    case TcpListener.key(port, options) do
      nil -> acc
      key -> [{key, meta[:line]} | acc]
    end
  end

  defp resource(node, acc), do: TempPathWrites.collect(node, acc)

  defp register(kind, name, meta, acc) when is_atom(name) and not is_nil(name) do
    [{{kind, inspect(name)}, meta[:line]} | acc]
  end

  defp register(kind, {:__aliases__, _, parts}, meta, acc) do
    if Enum.all?(parts, &is_atom/1), do: [{{kind, Enum.join(parts, ".")}, meta[:line]} | acc], else: acc
  end

  defp register(_kind, _name, _meta, acc), do: acc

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

  defp issue(meta, name, line) when name in ["File.cd", "File.cd!"] do
    format_issue(meta,
      line_no: line,
      trigger: name,
      message: "#{name} changes the VM working directory. Use absolute paths or pass cd: to System.cmd/3."
    )
  end

  defp issue(meta, {:telemetry, id}, line) do
    format_issue(meta,
      line_no: line,
      trigger: id,
      message:
        "Concurrent tests attach the same Telemetry handler ID #{id}. Use make_ref() and detach that reference in on_exit."
    )
  end

  defp issue(meta, {:tcp, port, _family, _address}, line) do
    format_issue(meta,
      line_no: line,
      trigger: to_string(port),
      message:
        "Concurrent tests listen on TCP port #{port} with overlapping addresses. Bind port 0 and read the assigned port with :inet.sockname/1."
    )
  end

  defp issue(meta, {:tmp, path}, line) do
    format_issue(meta,
      line_no: line,
      trigger: path,
      message:
        "Concurrent tests write #{inspect(path)} under System.tmp_dir!(). Use @tag :tmp_dir and build the path under the test context directory."
    )
  end

  defp issue(meta, {:ets, name}, line) do
    format_issue(meta,
      line_no: line,
      trigger: name,
      message: "Concurrent tests create the same ETS table #{name}. Omit :named_table and pass the table ID."
    )
  end

  defp issue(meta, {:process, name}, line) do
    format_issue(meta,
      line_no: line,
      trigger: name,
      message: "Concurrent tests register the same process name #{name}. Pass the PID or use a unique registry key."
    )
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
