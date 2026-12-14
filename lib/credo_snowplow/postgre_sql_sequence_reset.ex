defmodule CredoSnowplow.PostgreSQLSequenceReset do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [repo_modules: []],
    explanations: [
      check: """
      PostgreSQL makes setval changes visible to other sessions immediately and
      keeps them after rollback. Rewinding a shared sequence can make a later insert
      reuse an existing ID. Use IDs returned by inserts. Test sequence resets in an
      isolated database.

      Scope this check to tests using the configured PostgreSQL repos. It reads
      literal SQL in query and query! calls in both sync and async tests.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#keep-sequence-resets-out-of-shared-databases
      """,
      params: [repo_modules: "Ecto repos using PostgreSQL in the test suite."]
    ]

  use CredoSnowplow.Helpers.RequiredParams, required: [repo_modules: {:module_list, [Acme.Repo]}]

  alias CredoSnowplow.Helpers.PostgresQuery

  @names ~w(setval)

  def run(%SourceFile{} = source_file, params \\ []) do
    meta = IssueMeta.for(source_file, params)
    repos = Params.get(params, :repo_modules, __MODULE__)

    for {line, name} <- PostgresQuery.calls(SourceFile.ast(source_file), repos, @names) do
      format_issue(meta,
        line_no: line,
        message:
          "#{name} changes a sequence even after rollback. Use IDs returned by inserts. Test sequence resets in an isolated database."
      )
    end
  end
end
