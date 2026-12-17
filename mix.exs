defmodule CredoSnowplow.MixProject do
  use Mix.Project

  @version "0.3.0"
  @source_url "https://github.com/piacsek/credo_snowplow"

  def project do
    [
      app: :credo_snowplow,
      version: @version,
      elixir: "~> 1.15",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      description: "Credo checks that reject known causes of flaky tests in Elixir projects.",
      source_url: @source_url,
      homepage_url: @source_url,
      package: package(),
      docs: docs()
    ]
  end

  def application do
    [extra_applications: [:logger, :eex]]
  end

  defp deps do
    [
      {:credo, "~> 1.7"},
      {:ex_doc, "~> 0.40", only: [:dev, :test], runtime: false}
    ]
  end

  defp package do
    [
      licenses: ["MIT"],
      links: %{"GitHub" => @source_url, "Changelog" => "#{@source_url}/blob/main/CHANGELOG.md"},
      files: ~w(lib guides usage-rules.md example.credo.exs README.md LICENSE CHANGELOG.md mix.exs .formatter.exs)
    ]
  end

  defp docs do
    [
      main: "readme",
      source_ref: "v#{@version}",
      extras: [
        {:"README.md", [title: "credo_snowplow"]},
        "guides/integrations.md",
        "guides/flaky-tests.md",
        "CHANGELOG.md"
      ],
      skip_code_autolink_to: ["ExUnit.OnExitHandler"]
    ]
  end
end
