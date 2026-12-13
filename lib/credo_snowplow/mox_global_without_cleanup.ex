defmodule CredoSnowplow.MoxGlobalWithoutCleanup do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [
      mox_mode_helper_module: MyApp.MoxModeHelpers,
      req_test_mode_helper_module: MyApp.ReqTestModeHelpers
    ],
    explanations: [
      check: """
      A test that calls `Mox.set_mox_global/0` leaves Mox in global mode until Mox notices the test
      process exited. With nimble_ownership before 1.0.3, the next test's `Mox.stub_with/2` can run
      first and raise "Mox is in global mode".
      Use `setup {MyApp.MoxModeHelpers, :set_global}` or `MyApp.MoxModeHelpers.set_global(%{})`,
      which restore private mode when the test exits.
      `Req.Test.set_req_test_to_shared/0` has the same problem. Use `setup {MyApp.ReqTestModeHelpers, :set_shared}`.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#choose-mox-and-req-test-modes-from-the-test-context
      """,
      params: [
        mox_mode_helper_module:
          "The test helper module whose `set_global/1` sets Mox to global mode and restores private mode on exit.",
        req_test_mode_helper_module:
          "The test helper module whose `set_shared/1` sets Req.Test to shared mode and restores private mode on exit."
      ]
    ]

  @mox_funs [:set_mox_global, :set_mox_from_context]
  @req_test_funs [:set_req_test_to_shared, :set_req_test_from_context]
  @setup_macros [:setup, :setup_all]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    mox_helper = inspect(Params.get(params, :mox_mode_helper_module, __MODULE__))
    req_test_helper = inspect(Params.get(params, :req_test_mode_helper_module, __MODULE__))

    source_file
    |> SourceFile.ast()
    |> Macro.prewalk([], fn node, found -> {node, collect(node, found)} end)
    |> elem(1)
    |> Enum.reverse()
    |> Enum.map(fn
      {:mox, line_no} -> issue(issue_meta, :mox, line_no, mox_helper)
      {:req_test, line_no} -> issue(issue_meta, :req_test, line_no, req_test_helper)
    end)
  end

  defp collect({_name, meta, _args} = node, found) do
    case shared_mode_call(node) do
      nil -> found
      kind -> [{kind, meta[:line]} | found]
    end
  end

  defp collect(_node, found) do
    found
  end

  defp shared_mode_call({{:., _, [{:__aliases__, _, [:Mox]}, fun]}, _, _args}) when fun in @mox_funs do
    :mox
  end

  defp shared_mode_call({{:., _, [{:__aliases__, _, [:Req, :Test]}, fun]}, _, _args})
       when fun in @req_test_funs do
    :req_test
  end

  defp shared_mode_call({macro, _, [callbacks]}) when macro in @setup_macros and is_list(callbacks) do
    Enum.find_value(callbacks, &shared_mode_callback/1)
  end

  defp shared_mode_call({macro, _, [callback]}) when macro in @setup_macros do
    shared_mode_callback(callback)
  end

  defp shared_mode_call({fun, _, args}) when fun in @mox_funs and is_list(args) do
    :mox
  end

  defp shared_mode_call({fun, _, args}) when fun in @req_test_funs and is_list(args) do
    :req_test
  end

  defp shared_mode_call(_node) do
    nil
  end

  defp shared_mode_callback(fun) when fun in @mox_funs do
    :mox
  end

  defp shared_mode_callback(fun) when fun in @req_test_funs do
    :req_test
  end

  defp shared_mode_callback({{:__aliases__, _, [:Mox]}, fun}) when fun in @mox_funs do
    :mox
  end

  defp shared_mode_callback({{:__aliases__, _, [:Req, :Test]}, fun}) when fun in @req_test_funs do
    :req_test
  end

  defp shared_mode_callback(_callback) do
    nil
  end

  defp issue(issue_meta, :mox, line_no, helper) do
    format_issue(issue_meta,
      line_no: line_no,
      message: """
      Mox can stay global briefly after this test exits and break the next test's stubs.
      Use `setup {#{helper}, :set_global}` or `#{helper}.set_global(%{})`,
      which restore private mode when the test exits.
      """
    )
  end

  defp issue(issue_meta, :req_test, line_no, helper) do
    format_issue(issue_meta,
      line_no: line_no,
      message: """
      Req.Test can stay shared briefly after this test exits and break the next test's stubs.
      Use `setup {#{helper}, :set_shared}`,
      which restores private mode when the test exits.
      """
    )
  end
end
