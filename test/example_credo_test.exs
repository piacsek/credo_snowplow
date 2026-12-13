defmodule CredoSnowplow.ExampleCredoTest do
  use ExUnit.Case, async: true

  setup_all do
    {credo, _bindings} = Code.eval_file("example.credo.exs")
    %{extra: Enum.find(credo.configs, &(&1.name == "default")).checks.extra}
  end

  test "lists every check", %{extra: extra} do
    assert check_modules() -- listed_modules(extra) == []
  end

  test "lists nothing but checks", %{extra: extra} do
    assert listed_modules(extra) -- check_modules() == []
  end

  test "lists the checks in alphabetical order", %{extra: extra} do
    assert listed_modules(extra) == Enum.sort(listed_modules(extra))
  end

  test "scopes every check to a set of files", %{extra: extra} do
    assert unscoped_modules(extra) == []
  end

  test "has a test file for every check" do
    assert Enum.reject(check_modules(), &File.regular?(test_file(&1))) == []
  end

  test "keeps every module that is not a check in the helpers namespace" do
    assert Enum.reject(helper_modules(), &helpers_namespace?/1) == []
  end

  test "hides every module that is not a check from the docs" do
    assert Enum.reject(helper_modules(), &hidden_from_docs?/1) == []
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
    |> Kernel.--(check_modules())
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
    for {module, params} <- extra, not match?(%{included: [_ | _]}, params[:files]), do: module
  end

  defp test_file(module) do
    name = module |> Module.split() |> List.last() |> Macro.underscore()
    Path.join(["test", "credo_snowplow", name <> "_test.exs"])
  end
end
