defmodule CredoSnowplow.PutEnvWithAsyncTest do
  use Credo.Test.Case

  alias CredoSnowplow.PutEnvWithAsync

  test "reports a test that calls Application.put_env and is async: true" do
    assert [issue] =
             """
             defmodule PutEnvTest do
               use ExUnit.Case, async: true

               test "mutates global env" do
                 Application.put_env(:my_app, :feature_enabled, false)
               end
             end
             """
             |> to_source_file()
             |> run_check(PutEnvWithAsync)

    assert issue.check == PutEnvWithAsync
    assert issue.category == :warning

    assert issue.message ==
             "Tests that call Application.put_env cannot run asynchronously since it mutates global state."
  end

  test "reports when async: true is present alongside other opts" do
    assert [issue] =
             """
             defmodule PutEnvTest do
               use ExUnit.Case, some_random_opt: :value, async: true

               test "mutates global env" do
                 Application.put_env(:my_app, :feature_enabled, false)
               end
             end
             """
             |> to_source_file()
             |> run_check(PutEnvWithAsync)

    assert issue.check == PutEnvWithAsync
  end

  test "does not report when Application.put_env is not called at all" do
    """
    defmodule NoPutEnvTest do
      use ExUnit.Case, async: true

      test "does not touch global env" do
        assert 1 + 1 == 2
      end
    end
    """
    |> to_source_file()
    |> run_check(PutEnvWithAsync)
    |> refute_issues()
  end

  test "does not report put_env in an implicitly sync test" do
    """
    defmodule PutEnvSyncTest do
      use ExUnit.Case

      test "mutates global env" do
        Application.put_env(:my_app, :feature_enabled, false)
      end
    end
    """
    |> to_source_file()
    |> run_check(PutEnvWithAsync)
    |> refute_issues()
  end

  test "does not report put_env in an explicitly sync test" do
    """
    defmodule PutEnvSyncTest do
      use ExUnit.Case, async: false

      test "mutates global env" do
        Application.put_env(:my_app, :feature_enabled, false)
      end
    end
    """
    |> to_source_file()
    |> run_check(PutEnvWithAsync)
    |> refute_issues()
  end
end
