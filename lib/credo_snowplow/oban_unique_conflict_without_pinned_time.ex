defmodule CredoSnowplow.ObanUniqueConflictWithoutPinnedTime do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [clock_mock: MyApp.Clock.Mox],
    explanations: [
      check: """
      Oban Pro's Smart engine builds a finite-period unique key from an
      epoch-aligned time bucket of the job's `inserted_at`. When `inserted_at`
      is not set it reads `DateTime.utc_now()`. Two inserts that land on
      either side of a bucket boundary get different keys, so a test that
      expects the second insert to conflict fails whenever the clock ticks
      over the boundary between them.

      A test that matches `conflict?: true` or asserts `job.conflict?` must pin the bucket time: put
      `:inserted_at` on the job changesets (`put_change` or `force_change`),
      directly or in a helper the test calls, or stub `utc_now` on the clock mock
      (by default `MyApp.Clock.Mox`) when the worker pins `inserted_at` from the
      clock module.

      The check cannot see the worker's `unique` options. A worker with
      `period: :infinity` has no bucket; list such test files in this check's
      `files: %{excluded: [...]}`.

      The mock is matched when the written alias is a trailing part of the configured module,
      so `Clock.Mox` counts as `MyApp.Clock.Mox` and `ClockMock` counts as `MyApp.ClockMock`.
      A mock whose last segment is `Mox` needs at least two segments, so a bare `Mox` is the
      Mox library, not the mock.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#pin-the-time-behind-unique-job-conflicts
      """,
      params: [
        clock_mock: "The Mox mock of the clock module."
      ]
    ]

  alias CredoSnowplow.Helpers.ClockMoxCalls

  @pin_calls [:put_change, :force_change]
  @clock_stubs [:stub, :expect]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    clock_mock = Params.get(params, :clock_mock, __MODULE__)
    ast = SourceFile.ast(source_file)
    helpers = pinning_helpers(ast, clock_mock)

    if setup_pins?(ast, helpers, clock_mock) do
      []
    else
      ast
      |> test_blocks()
      |> Enum.reject(&pins?(&1, helpers, clock_mock))
      |> Enum.flat_map(&conflict_lines/1)
      |> Enum.map(&issue(issue_meta, params[:clock_mock], &1))
    end
  end

  defp pinning_helpers(ast, clock_mock) do
    definitions = definitions(ast)
    grow_helpers(definitions, MapSet.new(), clock_mock)
  end

  defp grow_helpers(definitions, helpers, clock_mock) do
    grown =
      definitions
      |> Enum.filter(fn {_name, body} -> pins?(body, helpers, clock_mock) end)
      |> MapSet.new(fn {name, _body} -> name end)
      |> MapSet.union(helpers)

    if MapSet.equal?(grown, helpers) do
      helpers
    else
      grow_helpers(definitions, grown, clock_mock)
    end
  end

  defp definitions(ast) do
    ast
    |> Macro.prewalk([], fn
      {kind, _, [head, body]} = node, acc when kind in [:def, :defp] ->
        {node, [{definition_name(head), body} | acc]}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  defp definition_name({:when, _, [head | _]}), do: definition_name(head)
  defp definition_name({name, _, _}), do: name

  defp setup_pins?(ast, helpers, clock_mock) do
    ast
    |> Macro.prewalk(false, fn
      {:setup, _, args} = node, acc when is_list(args) ->
        {node, acc or pins?(args, helpers, clock_mock)}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  defp test_blocks(ast) do
    ast
    |> Macro.prewalk([], fn
      {:test, _, [_name | _]} = node, acc ->
        {node, [node | acc]}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
    |> Enum.reverse()
  end

  defp pins?(ast, helpers, clock_mock) do
    ast
    |> Macro.prewalk(false, fn node, acc -> {node, acc or pin?(node, helpers, clock_mock)} end)
    |> elem(1)
  end

  defp pin?({{:., _, [_module, fun]}, _, args}, _helpers, clock_mock) when is_list(args) do
    pin_call?(fun, args) or clock_stub?(fun, args, clock_mock)
  end

  defp pin?({fun, _, args}, helpers, clock_mock) when is_atom(fun) and is_list(args) do
    pin_call?(fun, args) or clock_stub?(fun, args, clock_mock) or MapSet.member?(helpers, fun)
  end

  defp pin?(_node, _helpers, _clock_mock), do: false

  defp pin_call?(fun, args) do
    fun in @pin_calls and :inserted_at in args
  end

  defp clock_stub?(fun, [mock, :utc_now | _], clock_mock) when fun in @clock_stubs do
    ClockMoxCalls.alias_of?(mock, clock_mock)
  end

  defp clock_stub?(_fun, _args, _clock_mock), do: false

  defp conflict_lines(test_block) do
    test_block
    |> Macro.prewalk([], fn
      {:=, meta, [pattern, _value]} = node, acc ->
        if conflict_pattern?(pattern) do
          {node, [Keyword.get(meta, :line, 1) | acc]}
        else
          {node, acc}
        end

      {:assert, meta, [expression]} = node, acc ->
        if conflict_field?(expression) do
          {node, [Keyword.get(meta, :line, 1) | acc]}
        else
          {node, acc}
        end

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
    |> Enum.reverse()
  end

  defp conflict_field?({:==, _, [left, true]}) do
    conflict_field?(left)
  end

  defp conflict_field?({{:., _, [_job, :conflict?]}, _, []}) do
    true
  end

  defp conflict_field?(_expression) do
    false
  end

  defp conflict_pattern?(pattern) do
    pattern
    |> Macro.prewalk(false, fn node, acc -> {node, acc or node == {:conflict?, true}} end)
    |> elem(1)
  end

  defp issue(issue_meta, clock_mock, line_no) do
    freeze = if clock_mock, do: " or freeze #{inspect(clock_mock)}", else: ""

    format_issue(
      issue_meta,
      line_no: line_no,
      message: "Job inserts can fall in different uniqueness buckets. Pin the same :inserted_at on both jobs#{freeze}."
    )
  end
end
