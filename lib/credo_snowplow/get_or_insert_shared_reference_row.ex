defmodule CredoSnowplow.GetOrInsertSharedReferenceRow do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [
      catalog_schemas: []
    ],
    explanations: [
      check: """
      Shared reference rows, such as countries or roles, are read across test files.
      Set `catalog_schemas` to a non-empty list of the project's shared schemas.
      The check assumes no schemas by default.

      A fallback like `Repo.get_by(Role, key: key) || insert(:role, key: key)` inserts
      a missing row in the test's sandbox transaction. If two async files try to insert
      the same unique key, one waits for the other's transaction to end. Tests that
      need two keys in opposite order can deadlock.

      Seed the row once before the suite starts (for example from `test/test_helper.exs`,
      outside the sandbox) and read it with `Repo.get_by!`, which fails loudly when the seed
      is missing.

      Schemas are matched by their full name, through `alias`, `alias ..., as:` and
      multi-alias forms.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#seed-shared-reference-rows-once
      """,
      params: [
        catalog_schemas: "The schemas whose rows are shared by every test file and seeded before the suite."
      ]
    ]

  use CredoSnowplow.Helpers.RequiredParams, required: [catalog_schemas: {:module_list, [Acme.Role]}]

  @writers [:insert, :insert!, :build]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    ast = SourceFile.ast(source_file)
    aliases = aliases(ast)
    reference_modules = params |> Params.get(:catalog_schemas, __MODULE__) |> Enum.map(&module_parts/1)

    ast
    |> Macro.prewalk([], fn
      {:||, meta, [left, right]} = node, acc ->
        if reference_get_by?(left, aliases, reference_modules) and writer?(right) do
          {node, [issue(issue_meta, meta[:line]) | acc]}
        else
          {node, acc}
        end

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
    |> Enum.reverse()
  end

  defp aliases(ast) do
    ast
    |> Macro.prewalk(%{}, fn
      {:alias, _, [{{:., _, [{:__aliases__, _, base}, :{}]}, _, members}]} = node, acc ->
        {node, Enum.reduce(members, acc, &put_member_alias(&1, base, &2))}

      {:alias, _, [{:__aliases__, _, parts}, opts]} = node, acc when is_list(opts) ->
        {node, Map.put(acc, alias_name(opts, parts), parts)}

      {:alias, _, [{:__aliases__, _, parts}]} = node, acc ->
        {node, Map.put(acc, List.last(parts), parts)}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  defp put_member_alias({:__aliases__, _, parts}, base, acc) do
    Map.put(acc, List.last(parts), base ++ parts)
  end

  defp put_member_alias(_member, _base, acc) do
    acc
  end

  defp alias_name(opts, parts) do
    case Keyword.get(opts, :as) do
      {:__aliases__, _, [name]} -> name
      _other -> List.last(parts)
    end
  end

  defp module_parts(module) do
    module
    |> Module.split()
    |> Enum.map(&String.to_atom/1)
  end

  defp reference_get_by?(
         {{:., _, [_repo, :get_by]}, _, [{:__aliases__, _, [first | rest]} | _]},
         aliases,
         reference_modules
       ) do
    (Map.get(aliases, first, [first]) ++ rest) in reference_modules
  end

  defp reference_get_by?(_node, _aliases, _reference_modules) do
    false
  end

  defp writer?({{:., _, [_module, name]}, _, args}) when is_list(args) do
    name in @writers
  end

  defp writer?({name, _, args}) when is_atom(name) and is_list(args) do
    name in @writers
  end

  defp writer?(_node) do
    false
  end

  defp issue(issue_meta, line_no) do
    format_issue(
      issue_meta,
      line_no: line_no,
      message:
        "Do not get-or-insert a shared reference row. Seed it before the suite starts and read it with Repo.get_by!."
    )
  end
end
