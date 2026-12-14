# Writing deterministic Elixir tests

Use the checks and helpers configured in the project's `.credo.exs`. Apply the guidance for
the dependencies the project uses. See the [integration guide](https://hexdocs.pm/credo_snowplow/integrations.html)
for examples and prerequisites.

## Test inputs and time

- Give every test a body that verifies observable behavior.
- Prefer explicit cases and predictable fixture defaults. When random inputs matter, make the case reproducible and record the seed.
- Pass time as an argument or use the project's controllable clock. Derive relative dates from the same instant as the code under test.
- When freezing time, cover each clock callback and arity. Avoid stubs that delegate back to the system clock.
- Sort dates and times with their comparison module, such as `Enum.sort(dates, Date)`.

## Concurrency and shared state

- Wait for a message, monitor, broadcast or other completion signal. Avoid fixed sleeps and choose timeouts that allow for contention.
- Supervise background work and await or stop it before releasing test resources.
- Keep global mutations out of async tests. In synchronous tests, restore application and system environment values, log levels and the Mix shell even if an assertion fails. Delete keys that were previously unset.
- Assert on distinctive messages or specific fields. Output captured during concurrent tests can include unrelated activity.
- Keep module replacement out of concurrent tests. With Mox, verify expectations on exit and wait for any process that must satisfy them.

## Databases, fixtures and jobs

- Keep each async test's sandbox private. Grant access only to processes that need it.
- Let the sandbox roll back its own writes. If a test must commit outside it, isolate the test and arrange cleanup for every affected row.
- Run full seeds and table-locking operations separately from concurrent tests. Use a disposable database for migration tests.
- Generate distinct values for unique columns. Avoid fixed IDs and modulo operations that collapse a unique sequence into a smaller range.
- Read shared reference data seeded before the suite. Avoid racing other tests to create the same row.
- When order matters, use a unique tie-breaker for equal timestamps and order rows inside SQL aggregates.
- Scope shared feature flags to a distinct actor when possible. Otherwise isolate changes from concurrent tests.
- For Oban Pro Smart engine conflict tests with finite uniqueness periods, give both inserts the same `inserted_at`.

## Phoenix LiveView

- Use `start_async` or `assign_async` for work owned by the view. Wait for completion and check for failures.
- Wait for the effect of a queued action before reading the database or job queue.
- After `render_patch`, assert on the rendered result. Reserve `assert_patch` for a patch triggered by the page.
- Target an element or a distinctive value when refuting content on a rendered page.
