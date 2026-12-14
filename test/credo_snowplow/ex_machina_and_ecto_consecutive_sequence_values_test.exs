defmodule CredoSnowplow.ExMachinaAndEctoConsecutiveSequenceValuesTest do
  use Credo.Test.Case, async: true
  alias CredoSnowplow.ExMachinaAndEctoConsecutiveSequenceValues
  alias CredoSnowplow.Helpers.RequiredParams

  @options [sequence_fields: %{"invoice" => [:id]}, repo_modules: [Acme.Repo]]
  @compare "assert b.id == a.id + 1"
  test "tracks factory values and reports at the comparison" do
    assert [issue] = check("a = insert(:invoice)\nb = insert(:invoice, total: 20)\n" <> @compare)
    assert issue.line_no == 3
  end

  test "recognizes a configured repo and reversed equality" do
    assert [_] =
             check("""
             alias Acme.Repo
             a = Repo.insert!(%Billing.Invoice{})
             b = %Billing.Invoice{} |> Repo.insert!()
             assert a.id + 1 === b.id
             """)
  end

  test "skips explicit values, unrelated sources, counters and rebinding" do
    for assignments <- [
          "a = insert(:invoice, id: 1)\nb = insert(:invoice)",
          "a = insert(:invoice)\nb = insert(:invoice, attrs)",
          "a = insert(:invoice)\nb = insert(:user)",
          "a = insert(:other)\nb = insert(:other)",
          "a = insert(:invoice)\nb = insert(:invoice)\na = counter()",
          "a = insert(:invoice)\nb = insert(:invoice)\nassert {:ok, a} = read()",
          "a = Other.Repo.insert!(%Invoice{})\nb = Other.Repo.insert!(%Invoice{})",
          "a = Acme.Repo.insert!(%Invoice{})\nb = Acme.Repo.insert!(%Other.Invoice{})"
        ],
        do: assert([] == check(assignments <> "\n" <> @compare))

    assert [] ==
             check("""
             a = insert(:invoice)
             b = insert(:invoice)
             assert b.position == a.position + 1
             assert b.id == a.id + 2
             assert b.id == a.position + 1
             """)
  end

  test "supports successful Repo.insert matches and configured non-id sequences" do
    source = """
    {:ok, first} = Acme.Repo.insert(%Billing.Invoice{})
    {:ok, second} = Acme.Repo.insert(%Billing.Invoice{})
    assert second.serial == first.serial + 1
    """

    assert [] == check(source)

    assert [_] =
             source
             |> to_source_file()
             |> run_check(ExMachinaAndEctoConsecutiveSequenceValues,
               sequence_fields: %{"invoice" => [:serial]},
               repo_modules: [Acme.Repo]
             )
  end

  test "requires explicit sequence fields" do
    assert [_] = RequiredParams.errors({ExMachinaAndEctoConsecutiveSequenceValues, []})

    assert [] ==
             RequiredParams.errors(
               {ExMachinaAndEctoConsecutiveSequenceValues, [sequence_fields: %{"invoice" => [:id]}]}
             )
  end

  defp check(code), do: code |> to_source_file() |> run_check(ExMachinaAndEctoConsecutiveSequenceValues, @options)
end
