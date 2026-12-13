defmodule CredoSnowplow.SandboxModeInAsyncTest do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [
      commit_helper_module: MyApp.CommitHelpers,
      commit_helpers: [:committed]
    ],
    explanations: [
      check: """
      An `async: true` test module must leave sandbox ownership to its case template.

      A direct `Ecto.Adapters.SQL.Sandbox.checkout/1,2` makes the test pid the owner, with no
      `stop_owner` ordering after the case template drains background tasks. Shared mode
      (`Sandbox.mode(repo, {:shared, pid})` or `start_owner!(repo, shared: true)`) lets every
      concurrent test use one connection. `Sandbox.unboxed_run` and the project's commit
      helpers (by default `MyApp.CommitHelpers.committed`) write outside the sandbox
      transaction, so concurrent tests see the rows.

      Use the case template's `setup_sandbox(tags)` (for example
      `MyApp.OtherDataCase.setup_sandbox(tags)` for a second repo), or move the test into a
      module declared `async: false`.

      The check reads each `defmodule` on its own, so a sync module in a file that also holds an
      async module is not reported. It only sees `async: true` written in the module itself.
      The commit helper module is matched on the last segment of its alias.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#leave-sandbox-checkout-and-mode-to-the-case-template
      """,
      params: [
        commit_helper_module: "The module whose helpers commit rows outside the sandbox and clean them up.",
        commit_helpers: "The functions of the commit helper module that commit rows outside the sandbox."
      ]
    ]

  use CredoSnowplow.Helpers.RequiredParams,
    together: [commit_helper_module: {:module, Acme.DB}, commit_helpers: {:function_list, [:committed]}]

  alias CredoSnowplow.Helpers.AsyncTestFile

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    commit_helpers = {helper_alias(params), Params.get(params, :commit_helpers, __MODULE__)}

    source_file
    |> SourceFile.ast()
    |> AsyncTestFile.async_true_module_bodies()
    |> Enum.flat_map(&violations(&1, commit_helpers))
    |> Enum.uniq()
    |> Enum.sort()
    |> Enum.map(fn {line_no, call} -> issue(issue_meta, line_no, call) end)
  end

  defp helper_alias(params) do
    params
    |> Params.get(:commit_helper_module, __MODULE__)
    |> Module.split()
    |> List.last()
    |> String.to_atom()
  end

  defp violations(body, commit_helpers) do
    body
    |> Macro.prewalk([], fn
      {{:., _, [{:__aliases__, _, aliases}, fun]}, meta, args} = node, acc when is_list(args) ->
        case violation(List.last(aliases), fun, args, commit_helpers) do
          nil -> {node, acc}
          call -> {node, [{Keyword.get(meta, :line, 1), call} | acc]}
        end

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  defp violation(:Sandbox, :checkout, _args, _commit_helpers) do
    "Sandbox.checkout"
  end

  defp violation(:Sandbox, :unboxed_run, _args, _commit_helpers) do
    "Sandbox.unboxed_run"
  end

  defp violation(:Sandbox, :mode, [_repo, {:shared, _pid}], _commit_helpers) do
    "shared Sandbox.mode"
  end

  defp violation(:Sandbox, :start_owner!, [_repo, opts], _commit_helpers) when is_list(opts) do
    if {:shared, true} in opts do
      "Sandbox.start_owner! with shared: true"
    end
  end

  defp violation(last_alias, fun, _args, {helper_alias, commit_helpers}) do
    if last_alias == helper_alias and fun in commit_helpers do
      "#{last_alias}.#{fun}"
    end
  end

  defp issue(issue_meta, line_no, call) do
    format_issue(
      issue_meta,
      line_no: line_no,
      message:
        "#{call} in an async: true test module bypasses the case template's per-test sandbox; use setup_sandbox(tags) or move the test to an async: false module."
    )
  end
end
