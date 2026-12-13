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

      Use `Logger.put_module_level/2` to raise the level for the module under test, or
      `Logger.put_process_level/2` to quiet the calling process. In test files this check
      only applies to `async: true` files; in application code it always applies.

      Note: this check only catches `async: true` occurrences in the test file itself.
      If a custom Case macro adds an `async: true` opt, it won't be reported by this check.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#never-change-the-global-log-level
      """
    ]

  alias CredoSnowplow.Helpers.AsyncTestFile

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    ast = SourceFile.ast(source_file)

    if applies?(source_file.filename, ast) do
      ast
      |> configure_level_lines()
      |> Enum.map(&issue(issue_meta, &1))
    else
      []
    end
  end

  defp applies?(filename, ast) do
    if String.ends_with?(filename, ".exs") do
      AsyncTestFile.async_true?(ast)
    else
      true
    end
  end

  defp configure_level_lines(ast) do
    ast
    |> Macro.prewalk([], fn
      {{:., meta, [{:__aliases__, _, [:Logger]}, :configure]}, _, [opts]} = node, acc
      when is_list(opts) ->
        if Keyword.keyword?(opts) and Keyword.has_key?(opts, :level) do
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
      message:
        "Logger.configure(level: ...) changes the global Logger level; use Logger.put_module_level or Logger.put_process_level."
    )
  end
end
