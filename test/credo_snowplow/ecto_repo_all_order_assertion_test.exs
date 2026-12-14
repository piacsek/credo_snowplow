defmodule CredoSnowplow.EctoRepoAllOrderAssertionTest do
  use Credo.Test.Case, async: true
  alias CredoSnowplow.EctoRepoAllOrderAssertion
  alias CredoSnowplow.Helpers.RequiredParams

  test "reports a pinned positional match on a visible query" do
    assert [issue] =
             check("""
             alias Acme.Repo
             assert [^a, ^b] = Repo.all(from i in Invoice, where: i.account_id == ^account.id)
             """)

    assert issue.line_no == 2
    assert issue.message =~ "order_by"
  end

  test "recognizes pipelines and reversed comparisons" do
    assert [_, _] =
             check("""
             assert [a,b] == (Ecto.Query.from(i in Invoice) |> Acme.Repo.all())
             assert Acme.Repo.all(from i in "invoices") === [a,b]
             """)
  end

  test "skips opaque sources, explicit order, other repos and cardinality checks" do
    assert [] ==
             check("""
             assert [a,b] = Acme.Repo.all(from i in Invoice)
             assert [_,_] = Acme.Repo.all(from i in Invoice)
             assert [^a] = Acme.Repo.all(from i in Invoice)
             assert [^a,^b] = Other.Repo.all(from i in Invoice)
             assert [^a,^b] = Acme.Repo.all(from i in Invoice, order_by: i.id)
             assert [^a,^b] = Acme.Repo.all(query)
             assert [^a,^b] = Acme.Repo.all(from i in ordered())
             assert [^a,^b] = Acme.Repo.all(from i in query)
             assert [^a,^b] = Enum.sort(Acme.Repo.all(from i in Invoice))
             """)
  end

  test "requires explicit repos" do
    assert [_] = RequiredParams.errors({EctoRepoAllOrderAssertion, []})
  end

  defp check(code), do: code |> to_source_file() |> run_check(EctoRepoAllOrderAssertion, repo_modules: [Acme.Repo])
end
