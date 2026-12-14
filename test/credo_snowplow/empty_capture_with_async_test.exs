defmodule CredoSnowplow.EmptyCaptureWithAsyncTest do
  use Credo.Test.Case

  alias CredoSnowplow.EmptyCaptureWithAsync

  test "reports an inline capture_log compared to an empty string in an async file" do
    assert [issue] =
             """
             defmodule EmptyCaptureTest do
               use ExUnit.Case, async: true
               import ExUnit.CaptureLog

               test "logs nothing" do
                 assert capture_log(fn -> :ok end) == ""
               end
             end
             """
             |> to_source_file()
             |> run_check(EmptyCaptureWithAsync)

    assert issue.check == EmptyCaptureWithAsync
    assert issue.category == :warning
    assert issue.line_no == 6
  end

  test "reports a fully qualified capture_log with the empty string first" do
    assert [%Credo.Issue{check: EmptyCaptureWithAsync}] =
             """
             defmodule EmptyCaptureTest do
               use ExUnit.Case, async: true

               test "logs nothing" do
                 assert "" == ExUnit.CaptureLog.capture_log(fn -> :ok end)
               end
             end
             """
             |> to_source_file()
             |> run_check(EmptyCaptureWithAsync)
  end

  test "reports exact nonempty log and stderr captures in either operand order" do
    issues =
      """
      defmodule ExactCaptureTest do
        use ExUnit.Case, async: true
        test "checks output" do
          assert capture_log([format: "$message"], fn -> Invoice.run() end) == "paid"
          assert "paid" == ExUnit.CaptureLog.capture_log(fn -> Invoice.run() end)
          log = capture_log(fn -> Invoice.run() end)
          assert "paid" == log
          assert log === "paid", "unexpected output"
          {result, text} = with_log(fn -> Invoice.run() end)
          refute text != "paid"
          assert result == "ok"
          assert capture_io(:stderr, fn -> Invoice.warn() end) == "warning"
        end
      end
      """
      |> to_source_file()
      |> run_check(EmptyCaptureWithAsync)

    assert Enum.map(issues, & &1.line_no) == [4, 5, 7, 8, 10, 12]
  end

  test "allows substring matches, stdout and exact text in a synchronous sibling module" do
    """
    defmodule AsyncTest do
      use ExUnit.Case, async: true
      test "checks output" do
        log = capture_log(fn -> Invoice.run() end)
        assert log =~ "invoice 42 paid"
        refute log == "unrelated"
        assert capture_io(fn -> IO.write("paid") end) == "paid"
      end
    end
    defmodule SyncTest do
      use ExUnit.Case
      test "checks output" do
        assert capture_log(fn -> Invoice.run() end) == "paid"
      end
    end
    """
    |> to_source_file()
    |> run_check(EmptyCaptureWithAsync)
    |> refute_issues()
  end

  test "reports a variable bound from capture_log" do
    assert [issue] =
             """
             defmodule EmptyCaptureTest do
               use ExUnit.Case, async: true

               test "logs nothing" do
                 log = capture_log(fn -> :ok end)
                 assert log == ""
               end
             end
             """
             |> to_source_file()
             |> run_check(EmptyCaptureWithAsync)

    assert issue.check == EmptyCaptureWithAsync
    assert issue.line_no == 6
  end

  test "reports the log half of with_log" do
    assert [%Credo.Issue{check: EmptyCaptureWithAsync}] =
             """
             defmodule EmptyCaptureTest do
               use ExUnit.Case, async: true

               test "logs nothing" do
                 {:ok, log} = ExUnit.CaptureLog.with_log(fn -> :ok end)
                 assert log == ""
               end
             end
             """
             |> to_source_file()
             |> run_check(EmptyCaptureWithAsync)
  end

  test "reports refute != on a capture" do
    assert [%Credo.Issue{check: EmptyCaptureWithAsync}] =
             """
             defmodule EmptyCaptureTest do
               use ExUnit.Case, async: true

               test "logs nothing" do
                 refute capture_log(fn -> :ok end) != ""
               end
             end
             """
             |> to_source_file()
             |> run_check(EmptyCaptureWithAsync)
  end

  test "reports capture_io on stderr" do
    assert [%Credo.Issue{check: EmptyCaptureWithAsync}] =
             """
             defmodule EmptyCaptureTest do
               use ExUnit.Case, async: true

               test "warns nothing" do
                 assert capture_io(:stderr, fn -> :ok end) == ""
               end
             end
             """
             |> to_source_file()
             |> run_check(EmptyCaptureWithAsync)
  end

  test "reports a line count of a captured log" do
    assert [%Credo.Issue{check: EmptyCaptureWithAsync}] =
             """
             defmodule EmptyCaptureTest do
               use ExUnit.Case, async: true

               test "logs once" do
                 log = capture_log(fn -> :ok end)
                 assert length(String.split(log, "\\n", trim: true)) == 1
               end
             end
             """
             |> to_source_file()
             |> run_check(EmptyCaptureWithAsync)
  end

  test "reports a single-line match on a piped split of a captured log" do
    assert [%Credo.Issue{check: EmptyCaptureWithAsync}] =
             """
             defmodule EmptyCaptureTest do
               use ExUnit.Case, async: true

               test "logs once" do
                 log = capture_log(fn -> :ok end)
                 assert [_line] = log |> String.split("\\n", trim: true)
               end
             end
             """
             |> to_source_file()
             |> run_check(EmptyCaptureWithAsync)
  end

  test "does not report plain capture_io, which only sees the test's own group leader" do
    """
    defmodule EmptyCaptureTest do
      use ExUnit.Case, async: true

      test "prints nothing" do
        assert capture_io(fn -> :ok end) == ""
      end
    end
    """
    |> to_source_file()
    |> run_check(EmptyCaptureWithAsync)
    |> refute_issues()
  end

  test "does not report a variable of the same name bound in another test" do
    """
    defmodule EmptyCaptureTest do
      use ExUnit.Case, async: true

      test "captures" do
        log = capture_log(fn -> :ok end)
        assert log =~ "ok"
      end

      test "builds a string" do
        log = Enum.join([])
        assert log == ""
      end
    end
    """
    |> to_source_file()
    |> run_check(EmptyCaptureWithAsync)
    |> refute_issues()
  end

  test "does not report a capture matched against the test's own text" do
    """
    defmodule EmptyCaptureTest do
      use ExUnit.Case, async: true

      test "logs the id" do
        log = capture_log(fn -> :ok end)
        refute log =~ "job 42 failed"
      end
    end
    """
    |> to_source_file()
    |> run_check(EmptyCaptureWithAsync)
    |> refute_issues()
  end

  test "does not report an empty capture in a sync file" do
    """
    defmodule EmptyCaptureTest do
      use ExUnit.Case, async: false

      test "logs nothing" do
        assert capture_log(fn -> :ok end) == ""
      end
    end
    """
    |> to_source_file()
    |> run_check(EmptyCaptureWithAsync)
    |> refute_issues()
  end
end
