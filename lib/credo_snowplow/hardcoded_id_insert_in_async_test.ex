defmodule CredoSnowplow.HardcodedIdInsertInAsyncTest do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    explanations: [
      check: """
      An async test that inserts a row with a fixed non-negative integer id, such as
      `insert(:user, id: 1)`, can collide with the id a bigserial sequence hands to a
      concurrent test. Sequences never roll back, so the clash depends on how far the
      sequence has moved, and the waiting insert can time out (57014) or fail on the
      primary key.

      Let the factory or the database pick the id and read it from the inserted struct.
      If a test needs a stable id, use a negative integer, which sequences never produce,
      and keep it unique to the execution. CrossFileHardcodedUniqueValue reports ids
      shared across concurrent modules or parameter sets.
      The check also reads literal lists of maps or keyword rows in `Repo.insert_all`.
      In-memory structs that are never inserted are not reported.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#never-insert-a-fixed-id-in-an-async-test
      """
    ]

  alias CredoSnowplow.Helpers.AsyncTestFile

  @factory_insert_calls [:insert, :insert!]
  @list_insert_calls [:insert_list]
  @repo_insert_calls [:insert, :insert!, :insert_or_update, :insert_or_update!]
  @nested_build_calls [:build, :build_list]

  def run(%SourceFile{} = source_file, params \\ []) do
    ast = SourceFile.ast(source_file)

    if AsyncTestFile.async_true?(ast) do
      issue_meta = IssueMeta.for(source_file, params)

      ast
      |> Macro.prewalk([], fn node, acc ->
        call = unpipe(node)
        {call, insert_lines(call) ++ acc}
      end)
      |> elem(1)
      |> Enum.uniq()
      |> Enum.sort()
      |> Enum.map(&issue(issue_meta, &1))
    else
      []
    end
  end

  defp unpipe({:|>, _, [left, {call, meta, args}]}) when is_list(args) do
    {call, meta, [left | args]}
  end

  defp unpipe(node) do
    node
  end

  defp insert_lines({call, meta, args}) when is_list(args) do
    if insert_with_fixed_id?(call_name(call), args) do
      [meta[:line]]
    else
      []
    end
  end

  defp insert_lines(_node) do
    []
  end

  defp call_name({:., _, [_module, name]}) when is_atom(name) do
    name
  end

  defp call_name(name) when is_atom(name) do
    name
  end

  defp call_name(_call) do
    nil
  end

  defp insert_with_fixed_id?(:insert_all, [_destination, rows | _]) when is_list(rows) do
    Enum.any?(rows, &attrs_have_fixed_id?/1)
  end

  defp insert_with_fixed_id?(name, [factory, attrs | _])
       when name in @factory_insert_calls and is_atom(factory) do
    attrs_have_fixed_id?(attrs)
  end

  defp insert_with_fixed_id?(name, [_count, factory, attrs | _])
       when name in @list_insert_calls and is_atom(factory) do
    attrs_have_fixed_id?(attrs)
  end

  defp insert_with_fixed_id?(name, [{:%, _, [_struct_alias, fields]} | _]) when name in @repo_insert_calls do
    attrs_have_fixed_id?(fields)
  end

  defp insert_with_fixed_id?(name, [built]) when name in @factory_insert_calls do
    nested_build_with_fixed_id?(built)
  end

  defp insert_with_fixed_id?(_name, _args) do
    false
  end

  defp attrs_have_fixed_id?({:%{}, _, fields}) do
    attrs_have_fixed_id?(fields)
  end

  defp attrs_have_fixed_id?(fields) when is_list(fields) do
    Enum.any?(fields, fn
      {:id, id} when is_integer(id) -> id >= 0
      {_field, value} -> nested_build_with_fixed_id?(value)
      _field -> false
    end)
  end

  defp attrs_have_fixed_id?(_attrs) do
    false
  end

  defp nested_build_with_fixed_id?({call, _, [factory, attrs | _]}) when is_atom(factory) do
    call_name(call) in @nested_build_calls and attrs_have_fixed_id?(attrs)
  end

  defp nested_build_with_fixed_id?(_value) do
    false
  end

  defp issue(issue_meta, line) do
    format_issue(issue_meta,
      line_no: line,
      message:
        "Async tests must not insert a fixed non-negative integer id; it can collide with ids the sequence " <>
          "gives concurrent tests. Read the generated id from the inserted struct."
    )
  end
end
