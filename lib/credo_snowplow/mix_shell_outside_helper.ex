defmodule CredoSnowplow.MixShellOutsideHelper do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [mix_shell_helper_module: MyApp.MixShellHelpers],
    explanations: [
      check: """
      `Mix.shell/1` sets the shell for the whole VM. A call at file top level runs once, when the file
      loads, so the next file in seed order can find another shell. A call in setup without a restore
      leaks into the next file. A test that sets `Mix.Shell.IO` and never restores it can make
      `assert_received {:mix_shell, ...}` fail in another file, depending on the seed.
      Use `setup {MyApp.MixShellHelpers, :use_process}` or `MyApp.MixShellHelpers.use_io/1`,
      which restore the previous shell when the test exits.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#set-the-mix-shell-only-through-a-restoring-helper
      """,
      params: [
        mix_shell_helper_module:
          "The test helper module whose `use_process/1` and `use_io/1` set `Mix.shell` and restore it on exit."
      ]
    ]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    helper = inspect(Params.get(params, :mix_shell_helper_module, __MODULE__))

    source_file
    |> SourceFile.ast()
    |> Macro.prewalk([], &collect_line/2)
    |> elem(1)
    |> Enum.reverse()
    |> Enum.map(&issue(issue_meta, &1, helper))
  end

  defp collect_line({{:., meta, [{:__aliases__, _, [:Mix]}, :shell]}, _, [_shell]} = node, lines) do
    {node, [meta[:line] | lines]}
  end

  defp collect_line(node, lines) do
    {node, lines}
  end

  defp issue(issue_meta, line_no, helper) do
    format_issue(issue_meta,
      line_no: line_no,
      message:
        "Mix.shell/1 is global and outlives this test. Use `setup {#{helper}, :use_process}` " <>
          "or `#{helper}.use_io(%{})`, which restore the previous shell on exit."
    )
  end
end
