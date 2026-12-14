defmodule CredoSnowplow.SandboxModeInAsyncTest do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [
      check_checkout: false,
      commit_helper_module: nil,
      commit_helpers: []
    ],
    explanations: [
      check: """
      Shared mode (`Sandbox.mode(repo, {:shared, pid})` or
      `Sandbox.start_owner!(repo, shared: true)`) lets concurrent tests share one connection.
      Passing `sandbox: false` to `Sandbox.checkout` or `Sandbox.start_owner!` disables
      the transaction. Like `Sandbox.unboxed_run` and configured commit wrappers, this
      can leave committed rows visible to other tests.

      A case template may manage sandbox ownership and stop the owner after background
      tasks finish. Set `check_checkout: true` to report direct `Sandbox.checkout/1,2`
      calls in those projects. Tests that manage their own private checkout can leave
      this setting off.

      The check only reports calls in modules that explicitly specify `async: true`.
      It matches configured wrappers by module and function, including aliases and imports.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#leave-sandbox-checkout-and-mode-to-the-case-template
      """,
      params: [
        check_checkout: "Also report a direct checkout when the case template manages sandbox ownership.",
        commit_helper_module: "The module whose helpers commit rows outside the sandbox.",
        commit_helpers: "The functions of the commit helper module that commit rows outside the sandbox."
      ]
    ]

  use CredoSnowplow.Helpers.RequiredParams,
    together: [commit_helper_module: {:module, Acme.DB}, commit_helpers: {:function_list, [:committed]}]

  alias CredoSnowplow.Helpers.AsyncTestFile
  alias CredoSnowplow.Helpers.ScopedCalls

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)

    helpers = ScopedCalls.commit_helpers(params)
    checkout? = Params.get(params, :check_checkout, __MODULE__)

    source_file
    |> SourceFile.ast()
    |> ScopedCalls.resolve_sandbox(helpers)
    |> AsyncTestFile.async_true_module_bodies()
    |> Enum.flat_map(&violations(&1, helpers, checkout?))
    |> Enum.uniq()
    |> Enum.sort()
    |> Enum.map(fn {line_no, call} -> issue(issue_meta, line_no, call) end)
  end

  defp violations(body, helpers, checkout?) do
    body
    |> Macro.prewalk([], fn
      {{:., _, [{:__aliases__, _, parts}, fun]}, meta, args} = node, acc when is_list(args) ->
        call =
          cond do
            ScopedCalls.sandbox?(parts) -> sandbox_call(fun, args, checkout?)
            {parts, fun} in helpers -> "#{List.last(parts)}.#{fun}"
            true -> nil
          end

        if call, do: {node, [{Keyword.get(meta, :line, 1), call} | acc]}, else: {node, acc}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  defp sandbox_call(fun, [_repo, opts], checkout?) when fun in [:checkout, :start_owner!] and is_list(opts) do
    cond do
      {:sandbox, false} in opts -> {:disabled, fun}
      fun == :start_owner! and {:shared, true} in opts -> "Sandbox.start_owner! with shared: true"
      fun == :checkout and checkout? -> "Sandbox.checkout"
      true -> nil
    end
  end

  defp sandbox_call(:checkout, _args, true), do: "Sandbox.checkout"
  defp sandbox_call(:unboxed_run, _args, _checkout?), do: "Sandbox.unboxed_run"
  defp sandbox_call(:mode, [_repo, {:shared, _pid}], _checkout?), do: "shared Sandbox.mode"

  defp sandbox_call(_fun, _args, _checkout?), do: nil

  defp issue(issue_meta, line_no, {:disabled, fun}) do
    format_issue(issue_meta,
      line_no: line_no,
      message:
        "Sandbox.#{fun} with sandbox: false disables transaction rollback and can leave committed rows behind. " <>
          "Keep the sandbox enabled in async tests."
    )
  end

  defp issue(issue_meta, line_no, call) do
    format_issue(
      issue_meta,
      line_no: line_no,
      message:
        "#{call} can break sandbox isolation in an async test. Use per-test sandbox ownership or move the test to an async: false module."
    )
  end
end
