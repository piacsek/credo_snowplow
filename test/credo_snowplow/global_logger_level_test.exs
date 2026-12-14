defmodule CredoSnowplow.GlobalLoggerLevelTest do
  use Credo.Test.Case

  alias CredoSnowplow.GlobalLoggerLevel

  test "it should report Logger.configure with a level in an async: true test file" do
    assert [issue] =
             """
             defmodule CapturesInfoTest do
               use ExUnit.Case, async: true

               test "captures info" do
                 Logger.configure(level: :info)
               end
             end
             """
             |> to_source_file("test/captures_info_test.exs")
             |> run_check(GlobalLoggerLevel)

    assert issue.check == GlobalLoggerLevel
    assert issue.category == :warning
    assert issue.line_no == 5
    assert issue.message =~ "Logger.put_process_level"
    refute issue.message =~ "Logger.put_module_level"
  end

  test "it should report each Logger.configure with a level in lib code" do
    issues =
      """
      defmodule MyApp.Seeds.Helpers do
        def with_log_level(level, fun) do
          previous = Logger.level()
          Logger.configure(level: level)

          try do
            fun.()
          after
            Logger.configure(level: previous)
          end
        end
      end
      """
      |> to_source_file("lib/my_app/seeds/helpers.ex")
      |> run_check(GlobalLoggerLevel)

    assert [first, second] = Enum.sort_by(issues, & &1.line_no)
    assert first.line_no == 4
    assert second.line_no == 9
  end

  test "it should report a level among other Logger.configure options" do
    assert [%Credo.Issue{check: GlobalLoggerLevel}] =
             """
             defmodule Quiet do
               def run do
                 Logger.configure(truncate: 100, level: :error)
               end
             end
             """
             |> to_source_file("lib/quiet.ex")
             |> run_check(GlobalLoggerLevel)
  end

  test "it should NOT report Logger.configure with a level in a synchronous test file" do
    """
    defmodule CapturesInfoTest do
      use ExUnit.Case

      test "captures info" do
        Logger.configure(level: :info)
      end
    end
    """
    |> to_source_file("test/captures_info_test.exs")
    |> run_check(GlobalLoggerLevel)
    |> refute_issues()
  end

  test "it should NOT report Logger.configure without a level" do
    """
    defmodule Truncate do
      def run do
        Logger.configure(truncate: 100)
      end
    end
    """
    |> to_source_file("lib/truncate.ex")
    |> run_check(GlobalLoggerLevel)
    |> refute_issues()
  end

  test "reports module-level overrides in async tests even when restored on exit" do
    assert [issue] =
             """
             defmodule CapturesInfoTest do
               use ExUnit.Case, async: true

               test "captures info" do
                 Logger.put_module_level(SomeWorker, :info)
                 on_exit(fn -> Logger.delete_module_level(SomeWorker) end)
               end
             end
             """
             |> to_source_file("test/captures_info_test.exs")
             |> run_check(GlobalLoggerLevel)

    assert issue.line_no == 5
    assert issue.message =~ "Logger.put_module_level"
    assert issue.message =~ "Use Logger.put_process_level(self(), level)"
  end

  test "allows process-level overrides in async tests" do
    """
    defmodule QuietTest do
      use ExUnit.Case, async: true

      test "quiets the current process" do
        Logger.put_process_level(self(), :warning)
      end
    end
    """
    |> to_source_file("test/quiet_test.exs")
    |> run_check(GlobalLoggerLevel)
    |> refute_issues()
  end

  test "resolves aliases, imports and pipes in the async module only" do
    issues =
      """
      defmodule AsyncTest do
        use ExUnit.Case, async: true
        alias Logger, as: Log
        import Logger, only: [put_module_level: 2]
        test "changes module levels" do
          SomeWorker |> Log.put_module_level(:info)
          put_module_level(OtherWorker, :error)
        end
      end
      defmodule SyncTest do
        use ExUnit.Case, async: false
        test "changes module levels" do
          Logger.put_module_level(SomeWorker, :info)
          :logger.set_module_level(OtherWorker, :error)
        end
      end
      """
      |> to_source_file("test/levels_test.exs")
      |> run_check(GlobalLoggerLevel)

    assert [%{line_no: 6}, %{line_no: 7}] = issues
  end

  test "ignores calls to an unrelated module aliased as Logger" do
    """
    defmodule CapturesInfoTest do
      use ExUnit.Case, async: true
      alias Other.Logger

      test "captures info" do
        Logger.put_module_level(SomeWorker, :info)
        Logger.put_process_level(self(), :warning)
      end
    end
    """
    |> to_source_file("test/captures_info_test.exs")
    |> run_check(GlobalLoggerLevel)
    |> refute_issues()
  end

  test "it should report a save and restore of Logger.configure in lib code" do
    assert [issue | _] =
             """
             defmodule Some.Helper do
               def quietly(fun) do
                 previous = Logger.level()
                 Logger.configure(level: :warning)
                 fun.()
                 Logger.configure(level: previous)
               end
             end
             """
             |> to_source_file("lib/some/helper.ex")
             |> run_check(GlobalLoggerLevel)

    assert issue.check == GlobalLoggerLevel
    assert issue.category == :warning
    assert issue.line_no == 4
  end

  test "reports an Erlang per-module override even if restored" do
    """
    defmodule RaisesLevelTest do
      use ExUnit.Case, async: true

      test "captures info" do
        :logger.set_module_level(Some.Worker, :info)
        on_exit(fn -> :logger.unset_module_level(Some.Worker) end)
      end
    end
    """
    |> to_source_file("test/raises_level_test.exs")
    |> run_check(GlobalLoggerLevel)
    |> assert_issue(%{line_no: 5, message: ~r/:logger.set_module_level/})
  end

  test "allows module and process levels in lib code" do
    """
    defmodule Some.Helper do
      def quietly(fun) do
        Logger.put_module_level(SomeWorker, :warning)
        Logger.put_process_level(self(), :warning)
        fun.()
      end
    end
    """
    |> to_source_file("lib/some/helper.ex")
    |> run_check(GlobalLoggerLevel)
    |> refute_issues()
  end
end
