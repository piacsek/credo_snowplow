defmodule CredoSnowplow.PostgreSQLSequenceResetTest do
  use Credo.Test.Case, async: true

  alias CredoSnowplow.PostgreSQLSequenceReset

  test "reports setval on a shared sequence regardless of the reset value" do
    assert [first, second] =
             check("""
             alias Acme.Repo
             Repo.query!("SELECT setval('invoices_id_seq', 1, false)")
             Ecto.Adapters.SQL.query(Repo, "SELECT pg_catalog.SETVAL ($1, $2)", [sequence, value])
             """)

    assert [first.line_no, second.line_no] == [2, 3]
    assert first.message =~ "setval"
    assert first.message =~ "isolated database"
  end

  test "recognizes quoted catalog names, comments and calls nested within a query" do
    assert [_, _] =
             check(~S"""
             Acme.Repo.query!("SELECT \"pg_catalog\".\"setval\" /* reset */ ('seq', 5)")
             "SELECT coalesce(setval('seq', 1), 0)" |> Acme.Repo.query!()
             """)
  end

  test "resolves imports with arity filters" do
    assert [issue] =
             check("""
             import Acme.Repo, only: [query!: 1]
             query!("SELECT setval('seq', 1)")
             query!("SELECT setval('seq', $1)", [value])
             """)

    assert issue.line_no == 2
  end

  test "EXPLAIN ANALYZE executes a reset unless ANALYZE is disabled" do
    issues =
      check("""
      Acme.Repo.query!("EXPLAIN ANALYZE SELECT setval('seq', 1)")
      Acme.Repo.query!("EXPLAIN (ANALYZE FALSE) SELECT setval('seq', 1)")
      Acme.Repo.query!("EXPLAIN (VERBOSE, ANALYZE) SELECT setval('seq', 1)")
      """)

    assert Enum.map(issues, & &1.line_no) == [1, 3]
  end

  test "skips reads, increments, non-executed plans and unrelated identifiers" do
    check("""
    Acme.Repo.query!("SELECT currval('seq'), nextval('seq')")
    Acme.Repo.query!("SELECT resetval(1), setvalue(2), custom.setval(1), setval FROM report")
    Acme.Repo.query!("EXPLAIN SELECT setval('seq', 1)")
    Acme.Repo.query!("PREPARE reset AS SELECT setval('seq', 1)")
    Acme.Repo.query!("CREATE TABLE setval(id int)")
    """)
    |> refute_issues()
  end

  test "skips comments, quoted data and unrelated quoted identifiers" do
    check(~S"""
    Acme.Repo.query!("SELECT 1 -- setval('seq', 1)")
    Acme.Repo.query!("SELECT /* outer /* inner */ setval('seq', 1) */ 1")
    Acme.Repo.query!("SELECT 'don''t setval(''seq'', 1)'")
    Acme.Repo.query!("SELECT E'can\\'t setval(1)'")
    Acme.Repo.query!("SELECT $$setval('seq', 1)$$, $tag$setval('seq', 1)$tag$")
    Acme.Repo.query!("SELECT \"setval(1)\", \"SETVAL\"(1)")
    """)
    |> refute_issues()
  end

  test "skips dynamic SQL, unknown receivers and unconfigured repos" do
    check(~S"""
    Acme.Repo.query!(sql)
    Acme.Repo.query!("SELECT setval('seq', #{id})")
    Other.Repo.query!("SELECT setval('seq', 1)")
    Other.SQL.query!(Acme.Repo, "SELECT setval('seq', 1)")
    Ecto.Adapters.SQL.query!(repo, "SELECT setval('seq', 1)")
    """)
    |> refute_issues()
  end

  defp check(source) do
    source |> to_source_file() |> run_check(PostgreSQLSequenceReset, repo_modules: [Acme.Repo])
  end
end
