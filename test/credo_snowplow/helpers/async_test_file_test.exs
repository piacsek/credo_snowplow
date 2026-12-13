defmodule CredoSnowplow.Helpers.AsyncTestFileTest do
  use ExUnit.Case, async: true

  alias CredoSnowplow.Helpers.AsyncTestFile

  describe "async_true?/1" do
    test "is true for a case used with async: true" do
      assert AsyncTestFile.async_true?(ast("use MyApp.DataCase, async: true"))
    end

    test "is true when async: true sits among other options" do
      assert AsyncTestFile.async_true?(ast("use ExUnit.Case, async: true, group: :db"))
    end

    test "is false for async: false" do
      refute AsyncTestFile.async_true?(ast("use ExUnit.Case, async: false"))
    end

    test "is false for a case used without options" do
      refute AsyncTestFile.async_true?(ast("use ExUnit.Case"))
    end
  end

  describe "async_true_module_bodies/1" do
    test "returns the body of each async module" do
      source = """
      defmodule MyApp.AsyncTest do
        use ExUnit.Case, async: true
        @marker :async
      end

      defmodule MyApp.SyncTest do
        use ExUnit.Case
        @marker :sync
      end
      """

      assert [body] = AsyncTestFile.async_true_module_bodies(ast(source))
      assert Macro.to_string(body) =~ ":async"
      refute Macro.to_string(body) =~ ":sync"
    end

    test "leaves nested modules out of the outer body" do
      source = """
      defmodule MyApp.OuterTest do
        use ExUnit.Case

        defmodule Inner do
          use ExUnit.Case, async: true
          @marker :inner
        end
      end
      """

      assert [body] = AsyncTestFile.async_true_module_bodies(ast(source))
      assert Macro.to_string(body) =~ ":inner"
    end
  end

  defp ast(source) do
    Code.string_to_quoted!(source)
  end
end
