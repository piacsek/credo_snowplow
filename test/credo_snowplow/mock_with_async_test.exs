defmodule CredoSnowplow.MockWithAsyncTest do
  use Credo.Test.Case

  alias CredoSnowplow.MockWithAsync

  test "reports a test that imports Mock and is async: true" do
    assert [issue] =
             """
             defmodule MockTest do
               use ExUnit.Case, async: true
               import Mock
             end
             """
             |> to_source_file()
             |> run_check(MockWithAsync)

    assert issue.check == MockWithAsync
    assert issue.category == :warning

    assert issue.message ==
             "Tests that import Mock cannot run asynchronously since this library alters global state."
  end

  test "reports when async: true is not the only opt" do
    assert [issue] =
             """
             defmodule MockTest do
               use ExUnit.Case, some_random_opt: :value, async: true
               import Mock
             end
             """
             |> to_source_file()
             |> run_check(MockWithAsync)

    assert issue.check == MockWithAsync
  end

  test "does not report when Mock is not imported at all" do
    """
    defmodule NoMockTest do
      use ExUnit.Case, async: true
    end
    """
    |> to_source_file()
    |> run_check(MockWithAsync)
    |> refute_issues()
  end

  test "does not report Mock in an implicitly sync test" do
    """
    defmodule MockSyncTest do
      use ExUnit.Case
      import Mock
    end
    """
    |> to_source_file()
    |> run_check(MockWithAsync)
    |> refute_issues()
  end

  test "does not report Mock in an explicitly sync test" do
    """
    defmodule MockSyncTest do
      use ExUnit.Case, async: false
      import Mock
    end
    """
    |> to_source_file()
    |> run_check(MockWithAsync)
    |> refute_issues()
  end
end
