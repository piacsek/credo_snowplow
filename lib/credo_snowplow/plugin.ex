defmodule CredoSnowplow.Plugin do
  @moduledoc """
  Validates required Snowplow options before Credo scans the project's source files.
  Routes standalone `.heex` globs to DirectWallClockRead during `mix credo`.

  Add `plugins: [{CredoSnowplow.Plugin, []}]` alongside `checks:` in the Credo config.
  """

  use Credo.Execution.Task

  alias Credo.CLI.Command.Suggest.SuggestCommand
  alias CredoSnowplow.Helpers.HEExTemplates
  alias CredoSnowplow.Helpers.RequiredParams

  def init(exec) do
    exec
    |> Credo.Plugin.append_task(:validate_config, __MODULE__)
    |> Credo.Plugin.prepend_task(SuggestCommand, :load_and_validate_source_files, {HEExTemplates, [:separate]})
    |> Credo.Plugin.append_task(SuggestCommand, :run_analysis, {HEExTemplates, [:check]})
  end

  @impl true
  def call(exec) do
    {checks, _, _} = Execution.checks(exec)

    case Enum.flat_map(checks, &RequiredParams.errors/1) do
      [] ->
        exec

      errors ->
        exec
        |> Execution.put_exit_status(1)
        |> Execution.halt("Invalid Snowplow configuration in .credo.exs\n" <> Enum.join(errors, "\n"))
    end
  end
end
