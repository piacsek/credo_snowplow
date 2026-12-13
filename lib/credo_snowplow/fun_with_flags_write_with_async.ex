defmodule CredoSnowplow.FunWithFlagsWriteWithAsync do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [flag_module: FunWithFlags],
    explanations: [
      check: """
      Global and `for_group` feature-flag writes upsert shared rows in
      `fun_with_flags_toggles`; concurrent sandbox transactions writing the same flag
      block on each other until rollback and can deadlock (Postgres 40P01). Either mark
      the file `async: false` or scope the write with `for_actor:` (per-actor rows don't
      contend). Reads (`FunWithFlags.enabled?`) are always async-safe.

      Note: this check only catches `async: true` occurrences in the test file itself.
      If a custom Case macro adds an `async: true` opt, it won't be reported by this check.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#never-write-global-state-in-async-files
      """,
      params: [
        flag_module: "The feature-flag module whose `enable`, `disable` and `clear` calls are checked."
      ]
    ]

  alias CredoSnowplow.Helpers.AsyncTestFile
  alias CredoSnowplow.Helpers.ModuleRef

  @write_functions [:enable, :disable, :clear]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    ast = SourceFile.ast(source_file)
    flag = {Params.get(params, :flag_module, __MODULE__), ModuleRef.aliases(ast)}

    if AsyncTestFile.async_true?(ast) do
      ast
      |> shared_gate_write_lines(flag)
      |> Enum.map(&shared_gate_write_issue(issue_meta, &1))
    else
      []
    end
  end

  defp shared_gate_write_lines(ast, {flag_module, aliases}) do
    ast
    |> Macro.prewalk([], fn
      {{:., meta, [{:__aliases__, _, _} = module, write_function]}, _, args} = node, acc
      when write_function in @write_functions ->
        if actor_scoped?(args) or not ModuleRef.refers_to?(module, flag_module, aliases) do
          {node, acc}
        else
          {node, [Keyword.get(meta, :line, 1) | acc]}
        end

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
    |> Enum.reverse()
  end

  defp actor_scoped?(args) do
    Enum.any?(args, fn
      opts when is_list(opts) -> Enum.any?(opts, &match?({:for_actor, _}, &1))
      _ -> false
    end)
  end

  defp shared_gate_write_issue(issue_meta, line_no) do
    format_issue(
      issue_meta,
      line_no: line_no,
      message:
        "Global/for_group feature-flag writes contend on shared fun_with_flags_toggles rows across concurrent tests (57014/40P01); mark the file async: false or scope the write with for_actor:."
    )
  end
end
