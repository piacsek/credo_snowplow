# Rules against flaky tests

These rules keep the suite deterministic. Each one comes from a real cause of random failures. The
full guide, with symptoms, causes and bad/good examples, is
https://hexdocs.pm/credo_snowplow/flaky-tests.html. An exception needs a `# TICKET-123: reason`
comment on the line above it.

## CI and guardrails

- Wire every custom lint check into the lint config; CI fails on an unwired check.
- Never add a file to a check's exclusion list; the lists only shrink.
- Add `async: false`, a test file without `async: true`, a skip or timeout tag, a sleep or a lint-disable comment only with a ticket comment above it.
- Expect CI to repeat each changed test file many times (`mix test --repeat-until-failure`); a job that cannot run them fails.
- Record how often a flaky test failed on its report; retries are scripted, never hand-edited.
- Never run or load a migration in a test; test the migrated schema through normal inserts and queries.

## Time and clocks

- Read now and today only through the app's clock module (for example `MyApp.Clock`), never `DateTime.utc_now`, `Date.utc_today` or `Timex.now`, in code, factories and test support.
- Never use a literal date as "the future"; build dates relative to the frozen clock.
- Make every function named like `today` or `local_date` get its instant from the clock module.
- Freeze time only through the one freeze helper that sets every clock function from one instant; never stub a single clock function or stub it with the wall clock.
- In a file that freezes the clock, derive every time from the frozen instant; never read the wall clock there.
- In a test that expects an Oban unique-job conflict (Oban Pro Smart engine, finite period), put the same `inserted_at` on both job changesets so they cannot straddle a time bucket boundary.

## Shared rows and database locks

Sandbox transactions hold locks until the test ends, so a shared key or table makes another test wait and time out (57014) or deadlock (40P01).

- Run full seeds only in `async: false` files.
- Never run `ALTER`, `TRUNCATE`, `LOCK TABLE`, `DROP` or other table-wide SQL in `async: true` files.
- Derive `pg_advisory_xact_lock` keys from the record, never a constant.
- Commit outside the sandbox only through the one helper that deletes what it committed; never call `unboxed_run` directly.
- Generate values for unique columns per test (`System.unique_integer([:positive])`); never share a literal email, slug or subdomain across files.
- Never insert a row with a fixed id in an async test.
- Never write `rem(System.unique_integer(), n)`; a small range collides.
- Seed shared reference rows (countries, plans, roles) once before the suite and read them with `Repo.get_by!` in tests.
- Never call `Sandbox.checkout` or `Sandbox.mode` in an async file; the case template does it, other processes use `allow` or `$callers`.
- Never use `Task.start` or `spawn`; run background work under a task supervisor that tests drain before they end.

## Assertions that match by accident

- Never refute a short word or number against a whole page, `inspect` output, email body or log; refute a specific element (`has_element?`) or a distinctive value.

## LiveView waits and background work

- Wait for async assigns through the project's checked helper, never bare `render_async` (100 ms default, ignores failed async work).
- Never pass a timeout under 1,000 ms to `assert_receive`, `assert_redirect`, `assert_patch` or `render_async`.
- After submitting a confirm form, wait on a barrier (redirect, broadcast, `render_async`) before reading the database or the job queue.
- Never `assert_patch` after `render_patch`; its own patch message makes the assertion pass. Assert patches the page pushes after an event.
- In a LiveView, run background work with `start_async` or `assign_async`, never a bare `Task`.
- Never sleep in a test; wait on a message, broadcast, monitor, redirect or `render_async`.

## Ordering and randomness

- Add a tie-breaker (such as `id`) to every `order_by` on a timestamp.
- Sort dates with their module (`Enum.sort(dates, Date)`, `Enum.sort_by(xs, & &1.at, DateTime)`); a hand-written sorter calls `compare`, `before?` or `after?`.
- Put an `ORDER BY` inside every `array_agg`, `string_agg` and `json_agg`.
- Order a query by time and then id before picking a row by position.
- Never pick random values in factories or test support; set fixed defaults and override in the test.
- Never pick test data at random unless the test pins the seed; prefer one explicit test per case.

## Global state

- In async files, never assert a log capture is empty or has exactly N lines; match a message distinctive to the test.
- Never call `Logger.configure(level: ...)`; use `Logger.put_process_level` or a module level that `on_exit` deletes.
- Never add `Mock`, `with_mock` or `:meck`; put a behaviour in front of the dependency and use Mox.
- Never write application env, system env, `:persistent_term` or registered names in async files; pass the value as an argument.
- In every test file, restore each application or system env write in `on_exit`, deleting keys that were unset.
- Set `Mix.shell` only through the helper that restores the previous shell.
- Keep nimble_ownership at 1.0.3 or later so Mox leaves global mode before the next test; after `Req.Test.set_req_test_to_shared`, set private mode again in `on_exit`.
- Use `setup :set_mox_from_context` and `Req.Test`'s `set_req_test_from_context`.
- Never call the database or feature flags in `on_exit`; it runs in another process after the test process exits, which raises `DBConnection.OwnershipError` in async files, and the rollback already undid the writes.

## Skipped and quarantined tests

- Never commit a test without a body; write it or delete it.
- Never use skip tags or "flaky" as a reason; fix the cause or park the test with `@tag quarantine: "TICKET-123"` alone.
- Quarantined tests run nightly with `mix test --only quarantine`; keep their ticket current.
- After setting a Mox `expect` and mounting a LiveView, wait for the expected call before the test ends.
