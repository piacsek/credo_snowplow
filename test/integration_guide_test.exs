defmodule CredoSnowplow.IntegrationGuideTest do
  use ExUnit.Case, async: true

  alias CredoSnowplow.Helpers.RequiredParams

  @guide "guides/integrations.md"

  test "the published integration guide links each public check to its own troubleshooting section" do
    assert @guide in Mix.Project.config()[:docs][:extras]

    checks =
      for module <- Application.spec(:credo_snowplow, :modules),
          Code.ensure_loaded?(module),
          function_exported?(module, :run, 2),
          into: %{},
          do: {List.last(Module.split(module)), module}

    links = Regex.scan(~r/\[`(\w+)`\]\(flaky-tests\.md#([\w-]+)\).*/, File.read!(@guide))
    assert Enum.sort(for [_, name, _] <- links, do: name) == Enum.sort(Map.keys(checks))

    sections =
      for [_, title, body] <- Regex.scan(~r/^### (.+?)\n(.*?)(?=^##|\z)/ms, File.read!("guides/flaky-tests.md")),
          into: %{},
          do: {ExDoc.Utils.text_to_id(title), body}

    for [row, name, anchor] <- links do
      needs_config = RequiredParams.errors({Map.fetch!(checks, name), []}) != []
      assert row =~ "**Configure**" == needs_config, name
      assert Map.fetch!(sections, anchor) =~ "`CredoSnowplow.#{name}`"
    end
  end

  test "the example CI, ticket and quarantine policies are separate from synced agent guidance" do
    rules = File.read!("usage-rules.md")
    guide = File.read!("guides/flaky-tests.md")
    assert [_, policies] = String.split(guide, "## Optional team policies")
    assert policies =~ "TICKET-123"
    assert policies =~ "mix test --only quarantine"
    refute rules =~ "TICKET-123"
    refute rules =~ "mix test --only quarantine"
    refute rules =~ "repeat-until-failure"
  end
end
