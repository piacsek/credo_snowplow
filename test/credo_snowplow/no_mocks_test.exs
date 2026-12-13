defmodule CredoSnowplow.NoMocksTest do
  use Credo.Test.Case

  alias CredoSnowplow.NoMocks

  test "reports a Mock module referenced in a config file" do
    assert [issue] =
             """
             import Config

             config :my_app, :mailer, MyApp.Mailer.Mock
             """
             |> to_source_file("config/config.exs")
             |> run_check(NoMocks)

    assert issue.check == NoMocks
    assert issue.message == "Mock modules should not be referenced in config files"
    assert issue.line_no == 3
  end

  test "reports a Mox module referenced in a config file" do
    assert [issue] =
             """
             import Config

             config :my_app, :clock, MyApp.Clock.Mox
             """
             |> to_source_file("config/config.exs")
             |> run_check(NoMocks)

    assert issue.check == NoMocks
  end

  test "reports a Mock module in any file the check is given" do
    assert [issue] =
             """
             import Config

             config :my_app, :mailer, MyApp.Mailer.Mock
             """
             |> to_source_file("config/runtime.exs")
             |> run_check(NoMocks)

    assert issue.line_no == 3
  end

  test "reports issues in the warning category" do
    assert [issue] =
             """
             import Config

             config :my_app, :mailer, MyApp.Mailer.Mock
             """
             |> to_source_file("config/config.exs")
             |> run_check(NoMocks)

    assert issue.category == :warning
  end

  test "does not report a config file without mock modules" do
    """
    import Config

    config :my_app, :mailer, MyApp.Mailer.HTTP
    """
    |> to_source_file("config/config.exs")
    |> run_check(NoMocks)
    |> refute_issues()
  end
end
