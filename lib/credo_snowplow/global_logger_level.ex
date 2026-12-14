defmodule CredoSnowplow.GlobalLoggerLevel do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    explanations: [
      check: """
      `Logger.configure(level: ...)` changes the primary Logger level for the whole VM.
      When seed code or an `async: true` test does it, every test running at the same
      time logs at that level, so a concurrent `capture_log` assertion loses its lines.

      In explicitly async test modules this check also reports `Logger.put_module_level/2`
      and `:logger.set_module_level/2`. A module override affects all processes logging
      through that module, even when the test restores the level on exit.

      Use `Logger.put_process_level(self(), level)` to quiet the calling process.
      In application code this check only reports primary level changes.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#never-change-the-global-log-level
      """
    ]

  alias CredoSnowplow.Helpers.AsyncTestFile
  alias CredoSnowplow.Helpers.ScopedCalls

  @calls [{[:Logger], :configure}, {[:Logger], :put_module_level}]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    ast = ScopedCalls.resolve(SourceFile.ast(source_file), @calls)
    async_modules = AsyncTestFile.async_true_module_bodies(ast)
    primary_scope = if String.ends_with?(source_file.filename, ".exs"), do: async_modules, else: ast

    (primary_changes(primary_scope) ++ module_changes(async_modules))
    |> Enum.sort()
    |> Enum.map(fn {line, change} -> issue(issue_meta, line, change) end)
  end

  defp primary_changes(ast) do
    ast
    |> Macro.prewalk([], fn
      {{:., _, [{:__aliases__, _, [:Logger]}, :configure]}, meta, [opts]} = node, acc
      when is_list(opts) ->
        if Keyword.keyword?(opts) and Keyword.has_key?(opts, :level) do
          {node, [{meta[:line], "Logger.configure(level: ...) changes the global Logger level"} | acc]}
        else
          {node, acc}
        end

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  defp module_changes(ast) do
    ast
    |> Macro.prewalk([], fn
      {{:., _, [{:__aliases__, _, [:Logger]}, :put_module_level]}, meta, [_, _]} = node, acc ->
        {node, [{meta[:line], "Logger.put_module_level affects every process logging through this module"} | acc]}

      {{:., _, [:logger, :set_module_level]}, meta, [_, _]} = node, acc ->
        {node, [{meta[:line], ":logger.set_module_level affects every process logging through this module"} | acc]}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  defp issue(issue_meta, line_no, change) do
    format_issue(
      issue_meta,
      line_no: line_no,
      message: "#{change}. Use Logger.put_process_level(self(), level) to quiet the current process."
    )
  end
end
