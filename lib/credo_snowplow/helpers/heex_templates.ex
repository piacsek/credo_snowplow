defmodule CredoSnowplow.Helpers.HEExTemplates do
  @moduledoc false
  use Credo.Execution.Task

  alias Credo.Check.Params
  alias Credo.SourceFile
  alias Credo.Sources
  alias CredoSnowplow.DirectWallClockRead

  @key "snowplow.heex"

  # Credo drops files that don't parse as Elixir. Keep template globs separate
  # until the Elixir checks have finished, then include sources for verbose output.
  @impl true
  def call(%{read_from_stdin: true} = exec, _opts), do: exec

  def call(exec, [:separate]) do
    {templates, elixir} = Enum.split_with(exec.files.included, &String.ends_with?(&1, ".heex"))
    put_assign(%{exec | files: %{exec.files | included: elixir}}, @key, templates)
  end

  def call(exec, [:check]) do
    case get_assign(exec, @key, []) do
      [] -> exec
      patterns -> check_templates(exec, patterns)
    end
  end

  defp check_templates(exec, patterns) do
    {checks, _, _} = Execution.checks(exec)

    templates =
      for {DirectWallClockRead, params} <- checks,
          path <- paths(exec, patterns, params) do
        source = SourceFile.parse(File.read!(path), path)
        DirectWallClockRead.run_on_source_file(exec, source, params)
        source
      end

    put_source_files(exec, get_source_files(exec) ++ templates)
  end

  defp paths(exec, patterns, params) do
    dir = working_dir(exec)
    included = Params.files_included(params, DirectWallClockRead, patterns)
    excluded = exec.files.excluded ++ Params.files_excluded(params, DirectWallClockRead)

    global = Sources.find_in_dir(dir, patterns, template_globs(dir, excluded))

    if included == patterns do
      global
    else
      scoped = Sources.find_in_dir(dir, template_globs(dir, included), []) |> MapSet.new()
      Enum.filter(global, &MapSet.member?(scoped, &1))
    end
  end

  defp template_globs(dir, patterns) do
    Enum.map(patterns, fn
      path when is_binary(path) ->
        if File.dir?(Path.expand(path, dir)), do: Path.join(path, "**/*.heex"), else: path

      regex ->
        regex
    end)
  end
end
