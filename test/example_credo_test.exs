defmodule CredoSnowplow.ExampleCredoTest do
  use ExUnit.Case, async: true

  alias CredoSnowplow.Helpers.RequiredParams

  @policies [
    CredoSnowplow.ArrayAggWithoutOrder,
    CredoSnowplow.ConstantAdvisoryLock,
    CredoSnowplow.NoNewMockImport,
    CredoSnowplow.NoRandomFactoryValues,
    CredoSnowplow.ObanUniqueConflictWithoutPinnedTime,
    CredoSnowplow.OrderByWithoutTieBreaker,
    CredoSnowplow.RefuteShortLiteralMatch,
    CredoSnowplow.SetupAllSharedAgent
  ]

  setup_all do
    example = File.read!("example.credo.exs")
    baseline = default_config(example)
    configured = example |> String.replace(~r/^ *# (\{CredoSnowplow\.)/m, "\\1") |> default_config()

    %{baseline: baseline.checks.extra, plugins: baseline.plugins, extra: configured.checks.extra}
  end

  test "the baseline includes only runnable general checks", %{baseline: baseline, plugins: plugins} do
    assert {CredoSnowplow.Plugin, []} in plugins
    assert listed_modules(baseline) == check_modules() -- (@policies ++ configuration_required())
    assert Enum.flat_map(baseline, &RequiredParams.errors/1) == []
  end

  test "the README command extracts the baseline as pasteable tuples", %{baseline: baseline} do
    script = ~S|/^ *{CredoSnowplow\./s/},*$/},/p|
    assert File.read!("README.md") =~ "sed -n '#{script}' deps/credo_snowplow/example.credo.exs"
    {output, 0} = System.cmd("sed", ["-n", script, "example.credo.exs"])
    {entries, _} = Code.eval_string("[" <> output <> "{ExistingCheck, []}]")
    assert entries == baseline ++ [{ExistingCheck, []}]
  end

  test "retired checks are absent from the package and example configuration", %{extra: extra} do
    retired = [
      CredoSnowplow.AssertPatchAfterRenderPatch,
      CredoSnowplow.ConfirmFormWithoutBarrier,
      CredoSnowplow.EmptyOrUnimplementedTest,
      CredoSnowplow.MoxWithoutVerification,
      CredoSnowplow.NoMigrationTests,
      CredoSnowplow.NoMocks,
      CredoSnowplow.SkipTagRequiresTicket
    ]

    for check <- retired do
      refute check in Application.spec(:credo_snowplow, :modules)
      refute check in listed_modules(extra)
    end
  end

  test "uncommenting the opt-ins lists every check once, in sorted groups", %{extra: extra, baseline: baseline} do
    assert listed_modules(extra) == @policies ++ configuration_required() ++ listed_modules(baseline)
    assert Enum.sort(listed_modules(extra)) == check_modules()
  end

  test "all examples have valid options and file scopes, including the opt-ins", %{extra: extra} do
    assert Enum.flat_map(extra, &RequiredParams.errors/1) == []
    assert unscoped_modules(extra) == []
  end

  test "has a test file for every check" do
    assert Enum.reject(check_modules(), &File.regular?(test_file(&1))) == []
  end

  test "keeps every internal helper in the helpers namespace" do
    assert Enum.reject(helper_modules(), &helpers_namespace?/1) == []
  end

  test "hides every internal helper from the docs" do
    assert Enum.reject(helper_modules(), &hidden_from_docs?/1) == []
  end

  defp default_config(example) do
    {credo, _bindings} = Code.eval_string(example)
    Enum.find(credo.configs, &(&1.name == "default"))
  end

  defp configuration_required do
    Enum.reject(check_modules(), &(RequiredParams.errors({&1, []}) == []))
  end

  defp check_modules do
    :credo_snowplow
    |> Application.spec(:modules)
    |> Enum.filter(&(Code.ensure_loaded?(&1) and function_exported?(&1, :run, 2)))
    |> Enum.sort()
  end

  defp helper_modules do
    :credo_snowplow
    |> Application.spec(:modules)
    |> Kernel.--([CredoSnowplow.Plugin | check_modules()])
    |> Enum.sort()
  end

  defp helpers_namespace?(module) do
    match?(["CredoSnowplow", "Helpers", _], Module.split(module))
  end

  defp hidden_from_docs?(module) do
    match?({:docs_v1, _, _, _, :hidden, _, _}, Code.fetch_docs(module))
  end

  defp listed_modules(extra) do
    Enum.map(extra, fn {module, _params} -> module end)
  end

  defp unscoped_modules(extra) do
    for {module, params} <- extra, params == false or not match?(%{included: [_ | _]}, params[:files]), do: module
  end

  defp test_file(module) do
    name = module |> Module.split() |> List.last() |> Macro.underscore()
    Path.join(["test", "credo_snowplow", name <> "_test.exs"])
  end
end
