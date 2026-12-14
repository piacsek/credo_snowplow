defmodule CredoSnowplow.PostgreSQLSessionAdvisoryLock do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [repo_modules: []],
    explanations: [
      check: """
      A PostgreSQL session advisory lock can survive sandbox rollback on a pooled
      connection. Another session can block even after the acquiring test has ended.
      Use a transaction advisory lock when appropriate or guarantee release on the
      acquiring session.

      Scope this check to tests using the configured PostgreSQL repos. It reads
      literal SQL in query and query! calls in both sync and async tests.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#keep-session-advisory-locks-out-of-pooled-connections
      """,
      params: [repo_modules: "Ecto repos using PostgreSQL in the test suite."]
    ]

  use CredoSnowplow.Helpers.RequiredParams, required: [repo_modules: {:module_list, [Acme.Repo]}]

  alias CredoSnowplow.Helpers.PostgresQuery

  @names ~w(pg_advisory_lock pg_advisory_lock_shared pg_try_advisory_lock pg_try_advisory_lock_shared)

  def run(%SourceFile{} = source_file, params \\ []) do
    meta = IssueMeta.for(source_file, params)
    repos = Params.get(params, :repo_modules, __MODULE__)

    for {line, name} <- PostgresQuery.calls(SourceFile.ast(source_file), repos, @names) do
      format_issue(meta,
        line_no: line,
        message:
          "#{name} can hold a session lock beyond sandbox rollback. Use a transaction advisory lock when appropriate or guarantee release on the acquiring session."
      )
    end
  end
end
