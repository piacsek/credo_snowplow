defmodule CredoSnowplow.MoxWithoutVerificationTest do
  use Credo.Test.Case, async: true

  alias CredoSnowplow.MoxWithoutVerification

  test "does not report when Mox is not imported at all" do
    """
    defmodule NonMockTest do
      def ok, do: :ok
    end
    """
    |> to_source_file()
    |> run_check(MoxWithoutVerification)
    |> refute_issues()
  end

  test "does not report when Mox is imported and setup :verify_on_exit! is called" do
    """
    defmodule NonMockTest do
      import Mox
      setup :verify_on_exit!
    end
    """
    |> to_source_file()
    |> run_check(MoxWithoutVerification)
    |> refute_issues()
  end

  test "reports when the test imports Mox but does not call setup :verify_on_exit!" do
    assert [issue] =
             """
             defmodule TestModuleThatImportsMox do
               import Mox
             end
             """
             |> to_source_file()
             |> run_check(MoxWithoutVerification)

    assert issue.check == MoxWithoutVerification
    assert issue.category == :warning

    assert issue.message ==
             "When importing Mox, you should add `setup :verify_on_exit!` to ensure expectations are enforced"
  end
end
