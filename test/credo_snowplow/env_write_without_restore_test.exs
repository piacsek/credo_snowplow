defmodule CredoSnowplow.EnvWriteWithoutRestoreTest do
  use Credo.Test.Case, async: true

  alias CredoSnowplow.EnvWriteWithoutRestore

  test "reports Application.put_env/3 in a file with no restore" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               test "sets env" do
                 Application.put_env(:my_app, :key, 1)
                 assert true
               end
             end
             """
             |> to_source_file()
             |> run_check(EnvWriteWithoutRestore)

    assert issue.line_no == 5
  end

  test "reports Application.delete_env/2 and System.put_env/2 in a file with no restore" do
    issues =
      """
      defmodule SomeTest do
        use ExUnit.Case

        test "changes env" do
          Application.delete_env(:my_app, :key)
          System.put_env("FOO", "bar")
        end
      end
      """
      |> to_source_file()
      |> run_check(EnvWriteWithoutRestore)

    assert [first, second] = Enum.sort_by(issues, & &1.line_no)
    assert first.line_no == 5
    assert second.line_no == 6
  end

  test "points to on_exit in its message" do
    assert [issue] =
             """
             defmodule SomeTest do
               test "sets env" do
                 Application.put_env(:my_app, :key, 1)
               end
             end
             """
             |> to_source_file()
             |> run_check(EnvWriteWithoutRestore)

    assert issue.message ==
             "This changes Application or System env and does not restore it in on_exit or in the after of a try. Save the previous value and put it back in on_exit, so a failed assertion does not leak it into the next test file."
  end

  test "does not report a file that restores in on_exit" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      setup do
        previous = Application.get_env(:my_app, :key)
        Application.put_env(:my_app, :key, 1)
        on_exit(fn -> Application.put_env(:my_app, :key, previous) end)
      end
    end
    """
    |> to_source_file()
    |> run_check(EnvWriteWithoutRestore)
    |> refute_issues()
  end

  test "does not report a file that restores in try/after" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      test "sets env" do
        previous = Application.get_env(:my_app, :key)

        try do
          Application.put_env(:my_app, :key, 1)
        after
          Application.put_env(:my_app, :key, previous)
        end
      end
    end
    """
    |> to_source_file()
    |> run_check(EnvWriteWithoutRestore)
    |> refute_issues()
  end

  test "does not report a file that only reads env" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      test "reads env" do
        Application.get_env(:my_app, :key)
      end
    end
    """
    |> to_source_file()
    |> run_check(EnvWriteWithoutRestore)
    |> refute_issues()
  end

  test "does not report a file that uses a listed helper that restores env on exit" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      setup {Some.Helper, :with_handler}

      test "fails the hand-off" do
        Application.put_env(:my_app, :flaky_handoff, {:error, :boom})
      end
    end
    """
    |> to_source_file()
    |> run_check(EnvWriteWithoutRestore, restoring_helpers: [Some.Helper])
    |> refute_issues()
  end

  test "reports a file that uses a helper that is not listed" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               setup {Other.Helper, :with_handler}

               test "fails the hand-off" do
                 Application.put_env(:my_app, :flaky_handoff, {:error, :boom})
               end
             end
             """
             |> to_source_file()
             |> run_check(EnvWriteWithoutRestore, restoring_helpers: [Some.Helper])

    assert issue.line_no == 7
  end

  test "reports a write restored only after the assertions when the file has an unrelated on_exit" do
    issues =
      """
      defmodule SomeTest do
        use ExUnit.Case

        setup do
          on_exit(fn -> File.rm("x") end)
        end

        test "sets env" do
          previous = Application.get_env(:my_app, :key)
          Application.put_env(:my_app, :key, 1)
          assert true
          Application.put_env(:my_app, :key, previous)
        end
      end
      """
      |> to_source_file()
      |> run_check(EnvWriteWithoutRestore)

    assert [first, second] = Enum.sort_by(issues, & &1.line_no)
    assert first.line_no == 10
    assert second.line_no == 12
  end

  test "reports a write when on_exit restores a different key" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               setup do
                 previous = Application.get_env(:my_app, :other)
                 on_exit(fn -> Application.put_env(:my_app, :other, previous) end)
               end

               test "sets env" do
                 Application.put_env(:my_app, :key, 1)
               end
             end
             """
             |> to_source_file()
             |> run_check(EnvWriteWithoutRestore)

    assert issue.line_no == 10
  end

  test "does not report a test write whose key a setup on_exit restores" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      setup do
        previous = Application.get_env(:my_app, :key)
        on_exit(fn -> Application.put_env(:my_app, :key, previous) end)
      end

      test "sets env" do
        Application.put_env(:my_app, :key, 1)
      end
    end
    """
    |> to_source_file()
    |> run_check(EnvWriteWithoutRestore)
    |> refute_issues()
  end

  test "does not report a test write when on_exit restores all Application env" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      setup do
        previous = Application.get_all_env(:my_app)
        on_exit(fn -> Application.put_all_env(my_app: previous) end)
      end

      test "sets env" do
        Application.put_env(:my_app, :key, 1)
      end
    end
    """
    |> to_source_file()
    |> run_check(EnvWriteWithoutRestore)
    |> refute_issues()
  end

  test "does not report a write in a helper that registers its own on_exit" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      test "sets env" do
        put_key(1)
      end

      defp put_key(value) do
        previous = Application.get_env(:my_app, :key)
        Application.put_env(:my_app, :key, value)
        on_exit(fn -> Application.put_env(:my_app, :key, previous) end)
      end
    end
    """
    |> to_source_file()
    |> run_check(EnvWriteWithoutRestore)
    |> refute_issues()
  end

  test "does not report a write whose key a helper called from on_exit restores" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      setup do
        previous = System.get_env("FOO")
        on_exit(fn -> restore_foo(previous) end)
      end

      test "sets env" do
        System.put_env("FOO", "bar")
      end

      defp restore_foo(nil) do
        System.delete_env("FOO")
      end

      defp restore_foo(value) do
        System.put_env("FOO", value)
      end
    end
    """
    |> to_source_file()
    |> run_check(EnvWriteWithoutRestore)
    |> refute_issues()
  end

  test "does not report a test write when on_exit restores keys from a list" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      setup do
        saved = Enum.map([:key, :other], &{&1, Application.fetch_env(:my_app, &1)})

        on_exit(fn ->
          Enum.each(saved, fn
            {key, {:ok, value}} -> Application.put_env(:my_app, key, value)
            {key, :error} -> Application.delete_env(:my_app, key)
          end)
        end)
      end

      test "sets env" do
        Application.put_env(:my_app, :key, 1)
      end
    end
    """
    |> to_source_file()
    |> run_check(EnvWriteWithoutRestore)
    |> refute_issues()
  end

  test "does not report a write in a test with an implicit after" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      setup do
        on_exit(fn -> File.rm("x") end)
      end

      test "sets env" do
        Application.put_env(:my_app, :key, 1)
        assert true
      after
        Application.delete_env(:my_app, :key)
      end
    end
    """
    |> to_source_file()
    |> run_check(EnvWriteWithoutRestore)
    |> refute_issues()
  end

  test "reports a write in a setup whose on_exit restores something else" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               setup do
                 Application.put_env(:my_app, :leaky, 1)
                 on_exit(fn -> File.rm_rf!("dir") end)
               end
             end
             """
             |> to_source_file()
             |> run_check(EnvWriteWithoutRestore)

    assert issue.line_no == 5
  end

  test "reports a write in a try whose after restores something else" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               test "sets env" do
                 try do
                   Application.put_env(:my_app, :leaky, 1)
                 after
                   File.rm("x")
                 end
               end
             end
             """
             |> to_source_file()
             |> run_check(EnvWriteWithoutRestore)

    assert issue.line_no == 6
  end

  test "reports a write in a test whose implicit after restores a different key" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               test "sets env" do
                 Application.put_env(:my_app, :leaky, 1)
               after
                 Application.delete_env(:my_app, :key)
               end
             end
             """
             |> to_source_file()
             |> run_check(EnvWriteWithoutRestore)

    assert issue.line_no == 5
  end

  test "reports a write whose key a restore helper with a variable key is never called with" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               setup do
                 prior = Application.get_env(:my_app, :environment)
                 on_exit(fn -> restore_env(:environment, prior) end)
               end

               test "sets env" do
                 Application.put_env(:my_app, :environment, :prod)
                 Application.put_env(:my_app, :some_other_key, :leak)
               end

               defp restore_env(key, value) do
                 Application.put_env(:my_app, key, value)
               end
             end
             """
             |> to_source_file()
             |> run_check(EnvWriteWithoutRestore)

    assert issue.line_no == 11
  end

  test "does not report a write in a helper whose own on_exit restores the same variable key" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      test "sets env" do
        put_env(:key, 1)
      end

      defp put_env(key, value) do
        previous = Application.get_env(:my_app, key)
        Application.put_env(:my_app, key, value)
        on_exit(fn -> Application.put_env(:my_app, key, previous) end)
      end
    end
    """
    |> to_source_file()
    |> run_check(EnvWriteWithoutRestore)
    |> refute_issues()
  end

  test "reports a write to another key when a helper's own on_exit restores a variable key" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               test "sets env" do
                 put_env(:key, 1)
               end

               test "leaks env" do
                 Application.put_env(:my_app, :leak, 1)
               end

               defp put_env(key, value) do
                 previous = Application.get_env(:my_app, key)
                 Application.put_env(:my_app, key, value)
                 on_exit(fn -> Application.put_env(:my_app, key, previous) end)
               end
             end
             """
             |> to_source_file()
             |> run_check(EnvWriteWithoutRestore)

    assert issue.line_no == 9
  end

  test "reports a write to a key missing from the list an on_exit restores" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               setup do
                 saved = Enum.map([:key, :other], &{&1, Application.fetch_env(:my_app, &1)})

                 on_exit(fn ->
                   Enum.each(saved, fn {key, value} -> Application.put_env(:my_app, key, value) end)
                 end)
               end

               test "sets env" do
                 Application.put_env(:my_app, :key, 1)
                 Application.put_env(:my_app, :unlisted, 1)
               end
             end
             """
             |> to_source_file()
             |> run_check(EnvWriteWithoutRestore)

    assert issue.line_no == 14
  end

  test "reports a write to another key when a helper called from on_exit gets a variable key" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               setup do
                 key = :environment
                 on_exit(fn -> reset_env(key) end)
               end

               test "sets env" do
                 Application.put_env(:my_app, :environment, :prod)
                 Application.put_env(:my_app, :leak, 1)
               end

               defp reset_env(key) do
                 Application.delete_env(:my_app, key)
               end
             end
             """
             |> to_source_file()
             |> run_check(EnvWriteWithoutRestore)

    assert issue.line_no == 11
  end

  test "reports a write to another app when on_exit restores all env of one app" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               setup do
                 previous = Application.get_all_env(:my_app)
                 on_exit(fn -> Application.put_all_env(my_app: previous) end)
               end

               test "sets env" do
                 Application.put_env(:my_app, :key, 1)
                 Application.put_env(:other_app, :key, 1)
               end
             end
             """
             |> to_source_file()
             |> run_check(EnvWriteWithoutRestore)

    assert issue.line_no == 11
  end

  test "reports a System write to another variable when on_exit restores a variable name" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               setup do
                 on_exit(fn -> Enum.each(["FOO"], &System.delete_env/1) end)
                 on_exit(fn -> for name <- ["BAR"], do: System.delete_env(name) end)
               end

               test "sets env" do
                 System.put_env("FOO", "1")
                 System.put_env("BAR", "1")
                 System.put_env("LEAK", "1")
               end
             end
             """
             |> to_source_file()
             |> run_check(EnvWriteWithoutRestore)

    assert issue.line_no == 12
  end

  test "does not report a write to a module key that on_exit restores from a list" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      alias Some.Adapter

      setup do
        keys = [:key, Adapter]
        previous = Enum.map(keys, &{&1, Application.fetch_env(:my_app, &1)})

        on_exit(fn ->
          Enum.each(previous, fn {key, value} -> Application.put_env(:my_app, key, value) end)
        end)
      end

      test "sets env" do
        Application.put_env(:my_app, Adapter, api_version: "1")
      end
    end
    """
    |> to_source_file()
    |> run_check(EnvWriteWithoutRestore)
    |> refute_issues()
  end

  test "does not report a write to a key listed in a module attribute that on_exit restores" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      @settings [:key, :other]

      setup do
        previous = Map.new(@settings, &{&1, Application.fetch_env(:my_app, &1)})

        on_exit(fn ->
          for {key, value} <- previous do
            Application.put_env(:my_app, key, value)
          end
        end)
      end

      test "sets env" do
        Application.put_env(:my_app, :other, 1)
      end
    end
    """
    |> to_source_file()
    |> run_check(EnvWriteWithoutRestore)
    |> refute_issues()
  end

  test "does not report a write to variable keys that an on_exit in the same test restores" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      test "sets env" do
        config = Map.new([:url, :token], &{&1, Application.get_env(:my_app, &1)})
        Enum.each(Map.keys(config), &Application.put_env(:my_app, &1, ""))

        on_exit(fn ->
          Enum.each(config, fn {key, value} -> Application.put_env(:my_app, key, value) end)
        end)
      end
    end
    """
    |> to_source_file()
    |> run_check(EnvWriteWithoutRestore)
    |> refute_issues()
  end

  test "reports a write in a setup to a key missing from the collection its on_exit restores" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               setup do
                 previous = Map.new([:a], &{&1, Application.get_env(:my_app, &1)})

                 on_exit(fn ->
                   Enum.each(previous, fn {k, v} -> Application.put_env(:my_app, k, v) end)
                 end)

                 Application.put_env(:my_app, :a, 1)
                 Application.put_env(:my_app, :b, 2)
               end
             end
             """
             |> to_source_file()
             |> run_check(EnvWriteWithoutRestore)

    assert issue.line_no == 12
  end

  test "reports a write in a test to a key missing from the collection its on_exit restores" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               test "sets env" do
                 keys = [:a]
                 previous = Map.new(keys, &{&1, Application.get_env(:my_app, &1)})
                 Application.put_env(:my_app, :a, 1)
                 Application.put_env(:my_app, :b, 2)

                 on_exit(fn ->
                   for {k, v} <- previous, do: Application.put_env(:my_app, k, v)
                 end)
               end
             end
             """
             |> to_source_file()
             |> run_check(EnvWriteWithoutRestore)

    assert issue.line_no == 8
  end

  test "reports a write to a key missing from the collection a helper called from on_exit restores" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               test "sets env" do
                 previous = Map.new([:a], &{&1, Application.get_env(:my_app, &1)})
                 on_exit(fn -> restore(previous) end)
                 Application.put_env(:my_app, :a, 1)
                 Application.put_env(:my_app, :b, 2)
               end

               defp restore(saved) do
                 Enum.each(saved, fn {k, v} -> Application.put_env(:my_app, k, v) end)
               end
             end
             """
             |> to_source_file()
             |> run_check(EnvWriteWithoutRestore)

    assert issue.line_no == 8
  end

  test "does not report a write to a key whose restore collection comes from the test context" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      test "sets env", %{previous: previous} do
        Application.put_env(:my_app, :a, 1)

        on_exit(fn ->
          Enum.each(previous, fn {k, v} -> Application.put_env(:my_app, k, v) end)
        end)
      end
    end
    """
    |> to_source_file()
    |> run_check(EnvWriteWithoutRestore)
    |> refute_issues()
  end

  test "reports a write to variable keys when only another test restores variable keys" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               test "sets env" do
                 Enum.each([:url], &Application.put_env(:my_app, &1, ""))
               end

               test "restores env" do
                 config = Map.new([:token], &{&1, Application.get_env(:my_app, &1)})

                 on_exit(fn ->
                   Enum.each(config, fn {key, value} -> Application.put_env(:my_app, key, value) end)
                 end)
               end
             end
             """
             |> to_source_file()
             |> run_check(EnvWriteWithoutRestore)

    assert issue.line_no == 5
  end

  test "does not report a write to a key a setup passes to a helper whose on_exit restores it" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      setup do
        put_env(:token, "configured")
      end

      test "clears env" do
        Application.delete_env(:my_app, :token)
      end

      defp put_env(key, value) do
        old = Application.get_env(:my_app, key)
        Application.put_env(:my_app, key, value)
        on_exit(fn -> restore_env(key, old) end)
      end

      defp restore_env(key, nil) do
        Application.delete_env(:my_app, key)
      end

      defp restore_env(key, value) do
        Application.put_env(:my_app, key, value)
      end
    end
    """
    |> to_source_file()
    |> run_check(EnvWriteWithoutRestore)
    |> refute_issues()
  end

  test "reports a write to another key through a helper that on_exit also uses to restore" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               setup do
                 old = Application.get_env(:my_app, :a)
                 on_exit(fn -> set(:a, old) end)
               end

               test "sets env" do
                 set(:leak, 1)
               end

               defp set(key, value) do
                 Application.put_env(:my_app, key, value)
               end
             end
             """
             |> to_source_file()
             |> run_check(EnvWriteWithoutRestore)

    assert issue.line_no == 10
  end

  test "does not report a write to the key a helper restores when on_exit also calls it" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      setup do
        old = Application.get_env(:my_app, :a)
        set(:a, 1)
        on_exit(fn -> set(:a, old) end)
      end

      defp set(key, value) do
        Application.put_env(:my_app, key, value)
      end
    end
    """
    |> to_source_file()
    |> run_check(EnvWriteWithoutRestore)
    |> refute_issues()
  end

  test "does not report a write that on_exit restores through a captured function" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      setup do
        Application.put_env(:my_app, :a, 1)
        on_exit(&restore/0)
      end

      defp restore do
        Application.delete_env(:my_app, :a)
      end
    end
    """
    |> to_source_file()
    |> run_check(EnvWriteWithoutRestore)
    |> refute_issues()
  end

  test "does not report a write that on_exit restores through chained helpers" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      setup do
        prev = Application.get_env(:my_app, :a)
        Application.put_env(:my_app, :a, 1)
        on_exit(fn -> restore_all(prev) end)
      end

      defp restore_all(prev) do
        restore(:a, prev)
      end

      defp restore(key, value) do
        Application.put_env(:my_app, key, value)
      end
    end
    """
    |> to_source_file()
    |> run_check(EnvWriteWithoutRestore)
    |> refute_issues()
  end

  test "reports a write to another key when on_exit restores through chained helpers" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               setup do
                 prev = Application.get_env(:my_app, :a)
                 Application.put_env(:my_app, :leak, 1)
                 on_exit(fn -> restore_all(prev) end)
               end

               defp restore_all(prev) do
                 restore(:a, prev)
               end

               defp restore(key, value) do
                 Application.put_env(:my_app, key, value)
               end
             end
             """
             |> to_source_file()
             |> run_check(EnvWriteWithoutRestore)

    assert issue.line_no == 6
  end

  test "does not report a write that on_exit restores through a public function" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      setup do
        prev = Application.get_env(:my_app, :a)
        Application.put_env(:my_app, :a, 1)
        on_exit(fn -> restore(:a, prev) end)
      end

      def restore(key, value) do
        Application.put_env(:my_app, key, value)
      end
    end
    """
    |> to_source_file()
    |> run_check(EnvWriteWithoutRestore)
    |> refute_issues()
  end

  test "does not report a piped write that on_exit restores" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      setup do
        :my_app |> Application.put_env(:a, 1)
        on_exit(fn -> Application.delete_env(:my_app, :a) end)
      end
    end
    """
    |> to_source_file()
    |> run_check(EnvWriteWithoutRestore)
    |> refute_issues()
  end

  test "does not report the map form of System.put_env when on_exit restores each key" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      test "sets env" do
        System.put_env(%{"FOO" => "1", "BAR" => "2"})
        on_exit(fn -> System.delete_env("FOO") end)
        on_exit(fn -> System.delete_env("BAR") end)
      end
    end
    """
    |> to_source_file()
    |> run_check(EnvWriteWithoutRestore)
    |> refute_issues()
  end

  test "reports the map form of System.put_env when a key is not restored" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               test "sets env" do
                 System.put_env(%{"FOO" => "1", "BAR" => "2"})
                 on_exit(fn -> System.delete_env("FOO") end)
               end
             end
             """
             |> to_source_file()
             |> run_check(EnvWriteWithoutRestore)

    assert issue.line_no == 5
  end

  test "reports the map update form of System.put_env" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               test "sets env" do
                 System.put_env(%{base() | "A" => "1"})
               end
             end
             """
             |> to_source_file()
             |> run_check(EnvWriteWithoutRestore)

    assert issue.line_no == 5
  end

  test "does not report a file that references a listed helper through a multi-alias" do
    """
    defmodule SomeTest do
      use ExUnit.Case

      alias Acme.{EnvHelper}

      setup {EnvHelper, :with_env}

      test "sets env" do
        Application.put_env(:my_app, :key, 1)
      end
    end
    """
    |> to_source_file()
    |> run_check(EnvWriteWithoutRestore, restoring_helpers: [Acme.EnvHelper])
    |> refute_issues()
  end

  test "reports a write when the file aliases a different module with the helper's short name" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case

               alias Other.EnvHelper

               test "sets env" do
                 EnvHelper.noop()
                 System.put_env("A", "1")
               end
             end
             """
             |> to_source_file()
             |> run_check(EnvWriteWithoutRestore, restoring_helpers: [Acme.EnvHelper])

    assert issue.line_no == 8
  end

  describe "cleanup scope" do
    test "restores in a sibling test do not cover Application or System writes" do
      source = """
      defmodule EnvTest do
        test "cleans up" do
          Application.put_env(:app, :mode, :offline)
          on_exit(fn -> Application.delete_env(:app, :mode) end)

          try do
            System.put_env("MODE", "offline")
          after
            System.delete_env("MODE")
          end
        end

        test "leaks" do
          Application.put_env(:app, :mode, :online)
          System.put_env("MODE", "online")
        end
      end
      """

      assert [%{line_no: 14}, %{line_no: 15}] = source |> to_source_file() |> run_check(EnvWriteWithoutRestore)
    end

    test "module and describe setups apply only to their own tests" do
      source = """
      defmodule EnvTest do
        setup do
          on_exit(fn -> System.delete_env("SHARED") end)
        end
        describe "one" do
          setup do
            on_exit(fn -> System.delete_env("LOCAL") end)
          end
          test "covered" do
            System.put_env("SHARED", "1")
            System.put_env("LOCAL", "1")
          end
        end
        describe "two" do
          test "partially covered" do
            System.put_env("SHARED", "2")
            System.put_env("LOCAL", "2")
          end
        end
      end

      defmodule OtherTest do
        test "leaks" do
          System.put_env("SHARED", "3")
        end
      end
      """

      assert [%{line_no: 17}, %{line_no: 24}] = source |> to_source_file() |> run_check(EnvWriteWithoutRestore)
    end

    test "setup_all cleanup cannot isolate a change between individual tests" do
      source = """
      setup_all do
        System.put_env("A", "1")
        on_exit(fn -> System.delete_env("A") end)
      end
      test "leaks" do
        System.put_env("A", "2")
      end
      """

      assert [%{line_no: 6}] = source |> to_source_file() |> run_check(EnvWriteWithoutRestore)
    end

    test "a local setup callback only restores the describe that uses it" do
      source = """
      defmodule EnvTest do
        describe "one" do
          setup :restore_mode
          test "covered", do: Application.put_env(:app, :mode, 1)
        end
        test "leaks", do: Application.put_env(:app, :mode, 2)
        defp restore_mode(_) do
          on_exit(fn -> Application.delete_env(:app, :mode) end)
        end
      end
      """

      assert [%{line_no: 6}] = source |> to_source_file() |> run_check(EnvWriteWithoutRestore)
    end
  end

  describe "named cleanup" do
    test "reports only the write whose cleanup is overwritten" do
      source = """
      test "two settings" do
        Application.put_env(:app, :language, :en)
        on_exit(:restore, fn -> Application.delete_env(:app, :language) end)
        Application.put_env(:app, :currency, :usd)
        ExUnit.Callbacks.on_exit(:restore, fn -> Application.delete_env(:app, :currency) end)
      end
      """

      assert [%{line_no: 2, message: message}] = source |> to_source_file() |> run_check(EnvWriteWithoutRestore)
      assert message =~ "distinct"
      assert message =~ "on_exit/1"
    end

    test "reports a setup restore displaced in one test, including a captured helper" do
      source = """
      defmodule EnvTest do
        setup do
          on_exit(:cleanup, &restore/0)
        end
        defp restore, do: System.delete_env("A")
        test "safe", do: System.put_env("A", "a")
        test "overrides" do
          System.put_env("A", "b")
          on_exit(:cleanup, fn -> :ok end)
        end
      end
      """

      assert [%{line_no: 8}] = source |> to_source_file() |> run_check(EnvWriteWithoutRestore)
    end

    test "allows replacement when a surviving callback restores each key" do
      """
      test "replaces both" do
        System.put_env(%{"A" => "1", "B" => "2"})
        on_exit(:restore, fn -> System.delete_env("A") end)
        on_exit(:restore, fn ->
          System.delete_env("A")
          System.delete_env("B")
        end)
      end

      test "another restore survives" do
        System.put_env("A", "3")
        on_exit(:restore, fn -> System.delete_env("A") end)
        on_exit(:restore, fn -> :ok end)
        on_exit(fn -> System.delete_env("A") end)
      end
      """
      |> to_source_file()
      |> run_check(EnvWriteWithoutRestore)
      |> refute_issues()
    end

    test "allows reuse in different tests and mutually exclusive branches" do
      """
      test "branches" do
        if enabled?() do
          System.put_env("A", "1")
          on_exit(:restore, fn -> System.delete_env("A") end)
        else
          System.put_env("B", "2")
          on_exit(:restore, fn -> System.delete_env("B") end)
        end
      end

      test "one" do
        System.put_env("C", "3")
        on_exit(:restore, fn -> System.delete_env("C") end)
      end

      test "two" do
        System.put_env("D", "4")
        on_exit(:restore, fn -> System.delete_env("D") end)
      end
      """
      |> to_source_file()
      |> run_check(EnvWriteWithoutRestore)
      |> refute_issues()
    end
  end
end
