defmodule CredoSnowplow.GetOrInsertCatalogRow do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [
      catalog_schemas: [MyApp.Geo.Country, MyApp.Billing.Currency, MyApp.Accounts.Role]
    ],
    explanations: [
      check: """
      Catalog rows (by default `MyApp.Geo.Country`, `MyApp.Billing.Currency` and
      `MyApp.Accounts.Role`) are shared by every test file. A get-or-insert such as
      `Repo.get_by(Role, key: key) || insert(:role, key: key)` inserts the row inside the
      test's sandbox transaction when it is missing. Two async files that both miss insert the
      same unique key, so the second waits for the first file's whole transaction (a convoy,
      57014), and files that need two keys in opposite order deadlock (40P01).

      Seed the row once before the suite starts (for example from `test/test_helper.exs`,
      outside the sandbox) and read it with `Repo.get_by!`, which fails loudly when the seed
      is missing.

      Schemas are matched by their full name, through `alias`, `alias ..., as:` and
      multi-alias forms.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#seed-shared-catalog-rows-once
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
    catalog_modules = params |> Params.get(:catalog_schemas, __MODULE__) |> Enum.map(&module_parts/1)

    ast
    |> Macro.prewalk([], fn
      {:||, meta, [left, right]} = node, acc ->
        if catalog_get_by?(left, aliases, catalog_modules) and writer?(right) do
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

  defp catalog_get_by?(
         {{:., _, [_repo, :get_by]}, _, [{:__aliases__, _, [first | rest]} | _]},
         aliases,
         catalog_modules
       ) do
    (Map.get(aliases, first, [first]) ++ rest) in catalog_modules
  end

  defp catalog_get_by?(_node, _aliases, _catalog_modules) do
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
        "Do not get-or-insert a shared catalog row. Seed it before the suite starts and read it with Repo.get_by!."
    )
  end
end
