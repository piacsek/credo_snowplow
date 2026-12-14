defmodule CredoSnowplow.TaskSupervisorFileRead do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [file_writers: []],
    explanations: [
      check: """
      Check immediate file assertions after `Task.Supervisor.start_child`. Configure custom writers with `file_writers`.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#wait-for-the-supervised-writer-before-reading
      """,
      params: [file_writers: "Additional {Module, function, arity} writers taking the path first."]
    ]

  use CredoSnowplow.Helpers.RequiredParams, optional: [file_writers: {:writers, [{Export, :write!, 1}]}]
  alias CredoSnowplow.Helpers.ModuleRef
  alias CredoSnowplow.Helpers.StatementBlocks

  @calls [
    {[:Task, :Supervisor], :start_child},
    {[:File], :read},
    {[:File], :read!},
    {[:File], :write},
    {[:File], :write!}
  ]

  def run(%SourceFile{} = file, params \\ []) do
    meta = IssueMeta.for(file, params)

    writers =
      for {module, name, arity} <- Params.get(params, :file_writers, __MODULE__),
          do: {ModuleRef.segments(module), name, arity}

    imports = @calls ++ Enum.map(writers, fn {parts, name, _} -> {parts, name} end)

    lines =
      StatementBlocks.flat_map(SourceFile.ast(file), imports, fn statements ->
        for [start, {:assert, meta, [expr | _]}] <- Enum.chunk_every(statements, 2, 1, :discard),
            path = output(StatementBlocks.value(start), writers),
            reads?(expr, path),
            do: meta[:line]
      end)

    for line <- lines,
        do:
          format_issue(meta,
            line_no: line,
            message:
              "Task.Supervisor.start_child can return before the file write finishes. Await the task or receive confirmation after the write before reading."
          )
  end

  defp output(
         {{:., _, [{:__aliases__, _, [:Task, :Supervisor]}, :start_child]}, _,
          [_, {:fn, _, [{:->, _, [[], body]}]} | _]},
         writers
       ) do
    writer(body, writers)
  end

  defp output(_, _), do: nil

  defp writer({{:., _, [{:__aliases__, _, parts}, name]}, _, [path | _] = args}, writers) do
    if (parts == [:File] and name in [:write, :write!] and length(args) in [2, 3]) or
         {parts, name, length(args)} in writers,
       do: StatementBlocks.resource(path)
  end

  defp writer(_, _), do: nil

  defp reads?({op, _, [left, right]}, path) when op in [:==, :===, :=], do: reads?(left, path) or reads?(right, path)

  defp reads?({{:., _, [{:__aliases__, _, [:File]}, name]}, _, [input]}, path) when name in [:read, :read!],
    do: StatementBlocks.resource(input) == path

  defp reads?(_, _), do: false
end
