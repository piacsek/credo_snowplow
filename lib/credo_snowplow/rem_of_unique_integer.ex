defmodule CredoSnowplow.RemOfUniqueInteger do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    explanations: [
      check: """
      `System.unique_integer/1` is one counter for the whole VM. `rem(System.unique_integer(...), n)`
      folds it into a small range that other async files also draw from, and that overlaps literal
      values other tests insert. On a unique column the two inserts collide: the second waits for
      the first file's transaction or deadlocks. Base-36 of the full counter grows past a fixed
      width (for example a `varchar(5)` code column) and fails with 22001 once the counter is large.

      Use the whole unique integer, a factory sequence, or a shared helper with a reserved range
      and its own counter.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#never-fold-a-unique-integer-into-a-small-range
      """
    ]

  @scopes [:def, :defp, :defmacro, :defmacrop, :test, :setup, :setup_all]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)

    source_file
    |> SourceFile.ast()
    |> Macro.prewalk([], fn
      {scope, _, [_ | _]} = node, acc when scope in @scopes ->
        {node, scope_issues(node, issue_meta) ++ acc}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
    |> Enum.uniq_by(&{&1.line_no, &1.message})
    |> Enum.sort_by(& &1.line_no)
  end

  defp scope_issues(scope, issue_meta) do
    vars = unique_vars(scope)

    scope
    |> Macro.prewalk([], fn node, acc ->
      case violation(node, vars) do
        nil -> {node, acc}
        {kind, line} -> {node, [issue(issue_meta, kind, line) | acc]}
      end
    end)
    |> elem(1)
  end

  defp unique_vars(scope) do
    scope
    |> Macro.prewalk(MapSet.new(), fn
      {:=, _, [{var, _, context}, value]} = node, acc when is_atom(var) and is_atom(context) ->
        if unique_call?(value), do: {node, MapSet.put(acc, var)}, else: {node, acc}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  defp violation({:rem, meta, [value, _divisor]}, vars) do
    if unique?(value, vars), do: {:rem, meta[:line]}
  end

  defp violation({:|>, meta, [value, {:rem, _, [_divisor]}]}, vars) do
    if unique?(value, vars), do: {:rem, meta[:line]}
  end

  defp violation({{:., meta, [{:__aliases__, _, [:Integer]}, :to_string]}, _, [value, 36]}, vars) do
    if unique?(value, vars), do: {:base36, meta[:line]}
  end

  defp violation({:|>, meta, [value, {{:., _, [{:__aliases__, _, [:Integer]}, :to_string]}, _, [36]}]}, vars) do
    if unique?(value, vars), do: {:base36, meta[:line]}
  end

  defp violation(_node, _vars) do
    nil
  end

  defp unique?({var, _, context}, vars) when is_atom(var) and is_atom(context) do
    MapSet.member?(vars, var)
  end

  defp unique?(node, _vars) do
    unique_call?(node)
  end

  defp unique_call?({{:., _, [{:__aliases__, _, [:System]}, :unique_integer]}, _, _args}) do
    true
  end

  defp unique_call?(_node) do
    false
  end

  defp issue(issue_meta, :rem, line_no) do
    format_issue(
      issue_meta,
      line_no: line_no,
      message:
        "Do not rem System.unique_integer: the folded range collides across async files. Use the whole value or a reserved-range helper."
    )
  end

  defp issue(issue_meta, :base36, line_no) do
    format_issue(
      issue_meta,
      line_no: line_no,
      message:
        "Do not pad base-36 of System.unique_integer into a fixed width: it overflows. Use a reserved-range helper with its own counter."
    )
  end
end
