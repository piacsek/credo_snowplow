defmodule CredoSnowplow.NoNewMockImportTest do
  use Credo.Test.Case

  alias CredoSnowplow.NoNewMockImport

  test "reports import Mock" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case
               import Mock
             end
             """
             |> to_source_file()
             |> run_check(NoNewMockImport)

    assert issue.check == NoNewMockImport
    assert issue.category == :warning
    assert issue.line_no == 3
    assert issue.message =~ "Mox"
  end

  test "reports import Mock with options" do
    assert [%Credo.Issue{check: NoNewMockImport}] =
             """
             defmodule SomeTest do
               use ExUnit.Case
               import Mock, only: [with_mock: 3]
             end
             """
             |> to_source_file()
             |> run_check(NoNewMockImport)
  end

  test "reports a remote Mock call" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case
               test "x" do
                 Mock.with_mock(Foo, [bar: fn -> :ok end], do: Foo.bar())
               end
             end
             """
             |> to_source_file()
             |> run_check(NoNewMockImport)

    assert issue.check == NoNewMockImport
    assert issue.line_no == 4
  end

  test "reports a :meck call" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case
               setup_all do: :meck.new(Date, [:passthrough])
             end
             """
             |> to_source_file()
             |> run_check(NoNewMockImport)

    assert issue.check == NoNewMockImport
    assert issue.line_no == 3
  end

  test "reports with_mocks provided by a case template without an import" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.CaseThatImportsMock
               test "x" do
                 with_mocks [{Foo, [], bar: fn -> :ok end}] do
                   Foo.bar()
                 end
               end
             end
             """
             |> to_source_file()
             |> run_check(NoNewMockImport)

    assert issue.check == NoNewMockImport
    assert issue.line_no == 4
  end

  test "reports every bare Mock macro" do
    issues =
      """
      defmodule SomeTest do
        use MyApp.CaseThatImportsMock
        setup_with_mocks([{Foo, [], bar: fn -> :ok end}]) do
          :ok
        end
        test_with_mock "x", Foo, [bar: fn -> :ok end] do
          Foo.bar()
        end
        test "y" do
          with_mock Foo, [bar: fn -> :ok end] do
            Foo.bar()
            assert_called Foo.bar()
            assert_called_exactly Foo.bar(), 1
            assert_called_at_least Foo.bar(), 1
            assert_not_called Foo.baz()
          end
        end
      end
      """
      |> to_source_file()
      |> run_check(NoNewMockImport)

    assert length(issues) == 7
  end

  test "reports test_with_mocks provided by a case template without an import" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.CaseThatImportsMock
               test_with_mocks "x", [{Foo, [], bar: fn -> :ok end}] do
                 Foo.bar()
               end
             end
             """
             |> to_source_file()
             |> run_check(NoNewMockImport)

    assert issue.check == NoNewMockImport
    assert issue.line_no == 3
  end

  test "reports test_with_mocks with a context" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.CaseThatImportsMock
               test_with_mocks "x", %{conn: conn}, [{Foo, [], bar: fn -> conn end}] do
                 Foo.bar()
               end
             end
             """
             |> to_source_file()
             |> run_check(NoNewMockImport)

    assert issue.check == NoNewMockImport
    assert issue.line_no == 3
  end

  test "reports called" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.CaseThatImportsMock
               test "x" do
                 assert called(Foo.bar())
               end
             end
             """
             |> to_source_file()
             |> run_check(NoNewMockImport)

    assert issue.check == NoNewMockImport
    assert issue.line_no == 4
  end

  test "reports passthrough" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.CaseThatImportsMock
               def stubs, do: [bar: fn x -> passthrough([x]) end]
             end
             """
             |> to_source_file()
             |> run_check(NoNewMockImport)

    assert issue.check == NoNewMockImport
    assert issue.line_no == 3
  end

  test "reports call_history" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.CaseThatImportsMock
               test "x" do
                 assert call_history(Foo) == []
               end
             end
             """
             |> to_source_file()
             |> run_check(NoNewMockImport)

    assert issue.check == NoNewMockImport
    assert issue.line_no == 4
  end

  test "reports in_series" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.CaseThatImportsMock
               def stubs, do: [bar: in_series([], [1, 2])]
             end
             """
             |> to_source_file()
             |> run_check(NoNewMockImport)

    assert issue.check == NoNewMockImport
    assert issue.line_no == 3
  end

  test "reports mock_modules" do
    assert [issue] =
             """
             defmodule SomeTest do
               use MyApp.CaseThatImportsMock
               setup do: mock_modules([{Foo, [], bar: fn -> :ok end}])
             end
             """
             |> to_source_file()
             |> run_check(NoNewMockImport)

    assert issue.check == NoNewMockImport
    assert issue.line_no == 3
  end

  test "does not report Mox" do
    """
    defmodule SomeTest do
      use ExUnit.Case, async: true
      import Mox
      setup :verify_on_exit!
      test "x" do
        expect(Foo.Mox, :bar, fn -> :ok end)
        stub(Foo.Mox, :baz, fn -> :ok end)
      end
    end
    """
    |> to_source_file()
    |> run_check(NoNewMockImport)
    |> refute_issues()
  end

  test "does not report a variable named like a Mock macro" do
    """
    defmodule SomeTest do
      use ExUnit.Case, async: true
      test "x" do
        with_mock = 1
        assert with_mock == 1
      end
    end
    """
    |> to_source_file()
    |> run_check(NoNewMockImport)
    |> refute_issues()
  end

  test "does not report a module whose name only ends in Mock" do
    """
    defmodule SomeTest do
      use ExUnit.Case, async: true
      import MyApp.Clients.Storage.Mock
      test "x" do
        MyApp.Clients.Storage.Mock.get("a", "b")
      end
    end
    """
    |> to_source_file()
    |> run_check(NoNewMockImport)
    |> refute_issues()
  end

  test "does not report calls to an aliased in-memory client fake named Mock" do
    """
    defmodule SomeTest do
      use ExUnit.Case, async: true
      alias MyApp.Clients.Search.Mock
      test "x" do
        Mock.execute_query("q", [])
      end
    end
    """
    |> to_source_file()
    |> run_check(NoNewMockImport)
    |> refute_issues()
  end

  test "does not report calls to a fake aliased as Mock" do
    """
    defmodule SomeTest do
      use ExUnit.Case, async: true
      alias MyApp.Clients.Search.Fake, as: Mock
      test "x" do
        Mock.execute_query("q", [])
      end
    end
    """
    |> to_source_file()
    |> run_check(NoNewMockImport)
    |> refute_issues()
  end

  test "does not report calls to a fake aliased from a multi-alias" do
    """
    defmodule SomeTest do
      use ExUnit.Case, async: true
      alias MyApp.Clients.Payments.{Mock, Live}
      test "x" do
        Mock.get_balance("acct", [])
      end
    end
    """
    |> to_source_file()
    |> run_check(NoNewMockImport)
    |> refute_issues()
  end

  test "still reports import Mock in a file that aliases a fake named Mock" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case
               alias MyApp.Clients.Search.Mock, as: SearchMock
               import Mock
             end
             """
             |> to_source_file()
             |> run_check(NoNewMockImport)

    assert issue.check == NoNewMockImport
    assert issue.line_no == 4
  end
end
