defmodule CredoSnowplow.GlobalStateWithAsyncTest do
  use Credo.Test.Case, async: true

  alias CredoSnowplow.GlobalStateWithAsync

  @sync_only [sync_only: [{MyApp.FeatureTestHelpers, :enable_feature!, 0}]]
  @setup_sync_only [
    sync_only: [
      {MyApp.MixShellHelpers, :use_process, 1},
      {MyApp.MoxModeHelpers, :set_global, 1},
      {MyApp.ReqTestModeHelpers, :set_shared, 1}
    ]
  ]

  test "reports System.put_env/2 in an async file" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               test "sets env" do
                 System.put_env("FOO", "bar")
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync)

    assert issue.line_no == 5
  end

  test "reports Application.delete_env/2 in an async file" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               test "deletes env" do
                 Application.delete_env(:my_app, :key)
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync)

    assert issue.line_no == 5
  end

  test "reports :persistent_term.put/2 in an async file" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               test "puts a term" do
                 :persistent_term.put(:key, 1)
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync)

    assert issue.line_no == 5
  end

  test "reports :application.set_env/3 in an async file" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               test "sets env" do
                 :application.set_env(:my_app, :key, 1)
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync)

    assert issue.line_no == 5
  end

  test "reports Calendar.put_time_zone_database/1 in an async file" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               setup do
                 Calendar.put_time_zone_database(Tz.TimeZoneDatabase)
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync)

    assert issue.line_no == 5
  end

  test "reports an imported sync-only helper in an async file" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               import MyApp.FeatureTestHelpers

               test "turns the feature on" do
                 enable_feature!()
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync, @sync_only)

    assert issue.line_no == 7
  end

  test "reports an aliased sync-only helper in an async file" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               alias MyApp.FeatureTestHelpers, as: Helpers

               test "turns the feature on" do
                 Helpers.enable_feature!()
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync, @sync_only)

    assert issue.line_no == 7
  end

  test "reports a fully qualified sync-only helper in an async file" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               test "turns the feature on" do
                 MyApp.FeatureTestHelpers.enable_feature!()
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync, @sync_only)

    assert issue.line_no == 5
  end

  test "reports a sync-only helper passed to setup as a module and function tuple" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               setup {MyApp.MixShellHelpers, :use_process}

               test "runs the task" do
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync, @setup_sync_only)

    assert issue.line_no == 4
  end

  test "reports an aliased sync-only helper inside a setup list" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               alias MyApp.MoxModeHelpers

               setup [:build_user, {MoxModeHelpers, :set_global}]

               test "stubs" do
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync, @setup_sync_only)

    assert issue.line_no == 6
  end

  test "reports a sync-only helper passed to setup_all" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               setup_all {MyApp.ReqTestModeHelpers, :set_shared}

               test "requests" do
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync, @setup_sync_only)

    assert issue.line_no == 4
  end

  test "reports an imported sync-only helper passed to setup as an atom" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               import MyApp.MixShellHelpers

               setup :use_process

               test "runs the task" do
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync, @setup_sync_only)

    assert issue.line_no == 6
  end

  test "reports an imported sync-only helper inside a setup atom list" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               import MyApp.MixShellHelpers

               setup [:build_user, :use_process]

               test "runs the task" do
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync, @setup_sync_only)

    assert issue.line_no == 6
  end

  test "reports an imported sync-only helper passed to setup_all as an atom" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               import MyApp.ReqTestModeHelpers

               setup_all :set_shared

               test "requests" do
                 :ok
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync, @setup_sync_only)

    assert issue.line_no == 6
  end

  test "does not report a setup atom that is not imported from a sync-only module" do
    """
    defmodule SomeTest do
      use ExUnit.Case, async: true

      setup :use_process

      test "runs the task" do
        :ok
      end
    end
    """
    |> to_source_file()
    |> run_check(GlobalStateWithAsync, @setup_sync_only)
    |> refute_issues()
  end

  test "does not report a setup tuple whose helper is not sync-only" do
    """
    defmodule SomeTest do
      use ExUnit.Case, async: true

      setup {MyApp.MixShellHelpers, :other}

      test "runs the task" do
        :ok
      end
    end
    """
    |> to_source_file()
    |> run_check(GlobalStateWithAsync, @setup_sync_only)
    |> refute_issues()
  end

  test "names the call in its message" do
    assert [issue] =
             """
             defmodule SomeTest do
               use ExUnit.Case, async: true

               test "sets env" do
                 System.put_env("FOO", "bar")
               end
             end
             """
             |> to_source_file()
             |> run_check(GlobalStateWithAsync)

    assert issue.message ==
             "System.put_env changes global state that concurrent async tests share. Move the test to a sync module or pass the value in explicitly."
  end

  test "does not report a helper with the same name from another module" do
    """
    defmodule SomeTest do
      use ExUnit.Case, async: true

      import Other.Helpers

      test "turns the feature on" do
        enable_feature!()
      end
    end
    """
    |> to_source_file()
    |> run_check(GlobalStateWithAsync, @sync_only)
    |> refute_issues()
  end

  test "does not report a sync-only helper with a different arity" do
    """
    defmodule SomeTest do
      use ExUnit.Case, async: true

      import MyApp.FeatureTestHelpers

      test "turns the feature on" do
        enable_feature!(:other)
      end
    end
    """
    |> to_source_file()
    |> run_check(GlobalStateWithAsync, @sync_only)
    |> refute_issues()
  end

  test "does not report global setters in a sync file" do
    """
    defmodule SomeTest do
      use ExUnit.Case, async: false

      import MyApp.FeatureTestHelpers

      test "sets env" do
        System.put_env("FOO", "bar")
        enable_feature!()
      end
    end
    """
    |> to_source_file()
    |> run_check(GlobalStateWithAsync, @sync_only)
    |> refute_issues()
  end

  test "does not report reads in an async file" do
    """
    defmodule SomeTest do
      use ExUnit.Case, async: true

      test "reads env" do
        System.get_env("FOO")
        :persistent_term.get(:key, nil)
      end
    end
    """
    |> to_source_file()
    |> run_check(GlobalStateWithAsync)
    |> refute_issues()
  end

  test "does not report a helper while sync_only is left at its empty default" do
    """
    defmodule SomeTest do
      use ExUnit.Case, async: true

      import MyApp.FeatureTestHelpers

      test "turns the feature on" do
        enable_feature!()
      end
    end
    """
    |> to_source_file()
    |> run_check(GlobalStateWithAsync)
    |> refute_issues()
  end

  describe "working directory" do
    test "reports changes even when a callback restores the directory" do
      issues =
        """
        defmodule ChangesDirectory do
          use ExUnit.Case, async: true
          alias File, as: Files
          import File, only: [cd!: 2]
          test "changes directory" do
            File.cd("fixtures")
            Files.cd!("fixtures")
            File.cd!("fixtures", fn -> :ok end)
            "fixtures" |> cd!(fn -> :ok end)
          end
        end
        """
        |> to_source_file()
        |> run_check(GlobalStateWithAsync)

      assert Enum.map(issues, & &1.line_no) == [6, 7, 8, 9]
      assert Enum.all?(issues, &(&1.message =~ "System.cmd"))
    end

    test "allows reads, command-local directories and synchronous siblings" do
      """
      defmodule Reads do
        use ExUnit.Case, async: true
        test "reads" do
          File.cwd!()
          System.cmd("ls", [], cd: "fixtures")
          alias Other.File
          File.cd!("fixtures")
        end
      end

      defmodule Changes do
        use ExUnit.Case
        test "changes" do
          File.cd!("fixtures")
          System.put_env("FOO", "bar")
        end
      end
      """
      |> to_source_file()
      |> run_check(GlobalStateWithAsync)
      |> refute_issues()
    end
  end

  describe "shared fixture names" do
    test "reports private named ETS tables in concurrent files" do
      files = [
        fixture("Prices", ":ets.new(:prices, [:private, :named_table])"),
        fixture("Quotes", ":prices |> :ets.new([:named_table])")
      ]

      issues = run_check(files, GlobalStateWithAsync)
      assert Enum.sort(Enum.map(issues, & &1.filename)) == ["Prices.exs", "Quotes.exs"]
      assert Enum.all?(issues, &(&1.message =~ ":prices" and &1.message =~ "table ID"))
    end

    test "matches a shared local name across Agent and GenServer in the same file" do
      issues =
        """
        defmodule First do
          use ExUnit.Case, async: true
          alias MyApp.PriceCache
          test "agent", do: Agent.start_link(fn -> %{} end, name: PriceCache)
        end
        defmodule Second do
          use ExUnit.Case, async: true
          test "worker", do: GenServer.start(Worker, [], name: MyApp.PriceCache)
        end
        """
        |> to_source_file()
        |> run_check(GlobalStateWithAsync)

      assert Enum.map(issues, & &1.line_no) == [4, 8]
      assert Enum.all?(issues, &(&1.message =~ "MyApp.PriceCache" and &1.message =~ "PID"))
    end

    test "one literal can conflict with itself across parameter sets" do
      issues =
        fixture(
          "Locales",
          """
          :ets.new(:prices, [:named_table])
          Agent.start(fn -> %{} end, name: :prices)
          """,
          "async: true, parameterize: [%{lang: :en}, %{lang: :fr}]"
        )
        |> run_check(GlobalStateWithAsync)

      assert length(issues) == 2
    end

    test "allows unrelated calls, distinct namespaces and dynamic names" do
      files = [
        fixture("First", """
        :ets.new(:cache, [:private])
        :ets.new(:prices, [:named_table])
        Agent.start_link(fn -> %{} end, name: :cache)
        GenServer.start_link(Worker, [name: :other])
        """),
        fixture("Second", """
        :ets.new(:cache, [:named_table])
        :ets.new(dynamic, [:named_table])
        GenServer.start_link(Worker, [], name: :prices)
        Agent.start(fn -> %{} end)
        Agent.start(fn -> %{} end, name: {:via, Registry, {Registry, make_ref()}})
        Other.start_link(fn -> %{} end, name: :cache)
        Agent.start(fn -> %{} end, name: :other)
        """)
      ]

      files |> run_check(GlobalStateWithAsync) |> refute_issues()
    end

    test "allows serial reuse including groups and sync modules" do
      body = """
      :ets.new(:prices, [:named_table])
      GenServer.start_link(Worker, [], name: Prices)
      """

      [
        fixture("Prices", body <> body, "async: true, group: :prices"),
        fixture("Quotes", body, "async: true, group: :prices"),
        fixture("Serial", body, "async: false")
      ]
      |> run_check(GlobalStateWithAsync)
      |> refute_issues()
    end
  end

  describe "temporary files" do
    test "matches a bound temporary path against an inline write" do
      files = [
        fixture("First", """
        path = Path.join(System.tmp_dir!(), "report.csv")
        :ok = File.write(path, content)
        File.read!(path)
        """),
        fixture("Second", ~s[System.tmp_dir!() |> Path.join("report.csv") |> File.write!("data")])
      ]

      assert [first, second] = run_check(files, GlobalStateWithAsync)
      assert first.line_no == 5
      assert second.line_no == 4
      assert first.message =~ "report.csv"
      assert first.message =~ "@tag :tmp_dir"
    end

    test "ignores reads, distinct files, dynamic paths and rebound variables" do
      body = """
      path = Path.join(System.tmp_dir!(), "shared.txt")
      File.read!(path)
      path = Path.join(context.tmp_dir, "shared.txt")
      File.write!(path, "data")
      File.write!(Path.join(System.tmp_dir!(), name), "data")
      """

      [
        fixture("First", body <> ~s[File.write!(Path.join(System.tmp_dir!(), "first"), "a")]),
        fixture("Second", body <> ~s[File.write!(Path.join(System.tmp_dir!(), "second"), "b")])
      ]
      |> run_check(GlobalStateWithAsync)
      |> refute_issues()
    end

    test "does not carry a binding into a sibling test" do
      source = """
      defmodule First do
        use ExUnit.Case, async: true
        test "reads" do
          path = Path.join(System.tmp_dir!(), "report.csv")
          File.read!(path)
        end
        test "writes", %{path: path}, do: File.write!(path, "data")
      end
      """

      [
        to_source_file(source, "first.exs"),
        fixture("Second", ~s[File.write!(Path.join(System.tmp_dir!(), "report.csv"), "data")])
      ]
      |> run_check(GlobalStateWithAsync)
      |> refute_issues()
    end
  end

  describe "TCP listeners" do
    test "compares each address to a concurrent peer on the same port" do
      files = [
        fixture("First", ":gen_tcp.listen(4040, [:binary, active: false])", "async: true, group: :local"),
        fixture("Second", ":gen_tcp.listen(4040, ip: {127, 0, 0, 1})"),
        fixture("Third", ":gen_tcp.listen(4040, ip: {127, 0, 0, 2})", "async: true, group: :local")
      ]

      issues = run_check(files, GlobalStateWithAsync)
      assert Enum.map(issues, & &1.filename) == ["First.exs", "Second.exs"]
      assert Enum.all?(issues, &(&1.message =~ "4040" and &1.message =~ ":inet.sockname/1"))
    end

    test "matches loopback and literal addresses even with socket cleanup" do
      files = [
        fixture("First", """
        {:ok, socket} = :gen_tcp.listen(4040, ip: :loopback)
        :gen_tcp.close(socket)
        """),
        fixture("Second", "4040 |> :gen_tcp.listen(ifaddr: {127, 0, 0, 1})")
      ]

      assert [_, _] = run_check(files, GlobalStateWithAsync)
    end

    test "ignores ephemeral ports, outbound connections, dynamic binds and disjoint addresses" do
      body = """
      :gen_tcp.listen(0, [])
      :gen_tcp.connect(host, 4040, [])
      :gen_tcp.listen(port, [])
      :gen_tcp.listen(4040, options)
      :gen_tcp.listen(4040, ip: host)
      :gen_tcp.listen(4040, reuseport: true)
      """

      [
        fixture("First", body <> ":gen_tcp.listen(4040, ip: {127, 0, 0, 1})"),
        fixture("Second", body <> ":gen_tcp.listen(4040, ip: {127, 0, 0, 2})"),
        fixture("Third", body <> ":gen_tcp.listen(4040, [:inet6])")
      ]
      |> run_check(GlobalStateWithAsync)
      |> refute_issues()
    end
  end

  describe "Telemetry handler IDs" do
    test "compares IDs across attach and attach_many even when on_exit detaches" do
      files = [
        fixture("First", """
        :ok = :telemetry.attach("billing-test", [:billing], &handle/4, self())
        on_exit(fn -> :telemetry.detach("billing-test") end)
        """),
        fixture("Second", ~s|:telemetry.attach_many("billing-test", [[:other]], &handle/4, self())|)
      ]

      assert [_, _] = issues = run_check(files, GlobalStateWithAsync)
      assert Enum.all?(issues, &(&1.message =~ "billing-test" and &1.message =~ "make_ref()"))
    end

    test "ignores dynamic and distinct IDs" do
      body = """
      :telemetry.attach({:billing, make_ref()}, [:billing], &handle/4, self())
      :telemetry.attach(id, [:billing], &handle/4, self())
      :telemetry.detach("billing")
      """

      [
        fixture("First", body <> ":telemetry.attach(:billing, [:billing], &handle/4, self())"),
        fixture("Second", body <> ~s|:telemetry.attach("billing", [:billing], &handle/4, self())|)
      ]
      |> run_check(GlobalStateWithAsync)
      |> refute_issues()
    end
  end

  test "concurrent parameter sets can repeat each shared resource" do
    body = """
    :telemetry.attach({:billing, 1}, [:billing], &handle/4, self())
    :gen_tcp.listen(4040, [])
    File.write!(Path.join(System.tmp_dir!(), "report.csv"), "data")
    """

    source = fixture("First", body, "async: true, parameterize: [%{lang: :en}, %{lang: :fr}]")
    assert [_, _, _] = run_check(source, GlobalStateWithAsync)

    [
      fixture("First", body <> body, "async: true, group: :shared"),
      fixture("Second", body, "async: true, group: :shared"),
      fixture("Third", body, "async: false")
    ]
    |> run_check(GlobalStateWithAsync)
    |> refute_issues()
  end

  defp fixture(name, body, options \\ "async: true") do
    """
    defmodule #{name} do
      use ExUnit.Case, #{options}
      test "creates fixture" do
        #{body}
      end
    end
    """
    |> to_source_file("#{name}.exs")
  end
end
