defmodule CredoSnowplow.Plugin do
  @moduledoc """
  Validates required Snowplow options before Credo scans the project's source files.

  Add `plugins: [{CredoSnowplow.Plugin, []}]` alongside `checks:` in the Credo config.
  """

  use Credo.Execution.Task

  alias CredoSnowplow.Helpers.RequiredParams

  def init(exec) do
    Credo.Plugin.append_task(exec, :validate_config, __MODULE__)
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
