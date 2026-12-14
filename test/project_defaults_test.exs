defmodule CredoSnowplow.ProjectDefaultsTest do
  use Credo.Test.Case, async: true

  alias CredoSnowplow.NoBareTaskInLiveView
  alias CredoSnowplow.OnExitDb
  alias CredoSnowplow.SeedsInAsyncTest

  @project_defaults [
    catalog_schemas: [],
    clock_module: nil,
    clock_mock: nil,
    clock_real: nil,
    commit_helper_module: nil,
    commit_helpers: [],
    freeze_helper: nil,
    freeze_helper_module: nil,
    mix_shell_helper_module: nil,
    owner_tables: %{},
    render_async_helper: nil,
    seed_function: nil,
    seeds_module: nil,
    sequence_fields: %{},
    task_helper: nil,
    task_helper_module: nil,
    task_helpers: [],
    unique_fields: %{}
  ]

  test "project modules, helper names and schema mappings are opt-in" do
    for check <- Application.spec(:credo_snowplow, :modules),
        Code.ensure_loaded?(check),
        function_exported?(check, :param_defaults, 0),
        {key, value} <- check.param_defaults() || [],
        Keyword.has_key?(@project_defaults, key) do
      assert value == @project_defaults[key], "unexpected default for #{inspect(check)}.#{key}: #{inspect(value)}"
    end
  end

  test "seed scripts are checked without assuming a seed module" do
    issues =
      """
      defmodule SomeTest do
        use ExUnit.Case, async: true
        MyApp.Seeds.seed!()
        Code.eval_file("priv/repo/seeds.exs")
      end
      """
      |> to_source_file()
      |> run_check(SeedsInAsyncTest)

    assert [%{line_no: 4}] = issues
  end

  test "a helper named committed does not exempt an on_exit callback by default" do
    "on_exit(fn -> MyApp.CommitHelpers.committed(fn -> Repo.delete!(row) end) end)"
    |> to_source_file()
    |> run_check(OnExitDb)
    |> assert_issue()
  end

  test "standard task calls are checked without treating start_background as a task helper" do
    issues =
      """
      defmodule ExampleLive do
        use Phoenix.LiveView
        def run(fun) do
          Workers.start_background(fun)
          Task.start(fun)
        end
      end
      """
      |> to_source_file()
      |> run_check(NoBareTaskInLiveView)

    assert [%{line_no: 5}] = issues
  end
end
