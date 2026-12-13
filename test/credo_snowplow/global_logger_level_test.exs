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
    assert issue.message =~ "Logger.put_module_level"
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

  test "it should NOT report module or process levels" do
    """
    defmodule CapturesInfoTest do
      use ExUnit.Case, async: true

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

  test "it should NOT report an Erlang per-module level in an async test file" do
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
    |> refute_issues()
  end

  test "it should NOT report a per-process level in lib code" do
    """
    defmodule Some.Helper do
      def quietly(fun) do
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
