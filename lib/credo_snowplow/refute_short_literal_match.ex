defmodule CredoSnowplow.RefuteShortLiteralMatch do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [
      max_digits: 5,
      max_word_length: 4,
      max_hex_length: 6,
      max_id_length: 8,
      render_async_helper: nil
    ],
    explanations: [
      check: """
      A refute of a short literal against a whole rendered page or blob fails by chance.

          html = render_async(view)
          refute html =~ "Bob"

      A LiveView page carries random base64 tokens (`data-phx-session`, `data-phx-static`,
      CSRF tokens, phx ids), so three letters such as "Bob" turn up in them now and then.
      It also carries database sequence ids in hrefs and ids, so a number of five digits
      or fewer such as "2027" matches `/admin/accounts/2027/settings` once the account
      id sequence gets there.

      Refute something that cannot appear by chance instead:

        * an id-scoped element: `refute has_element?(view, "#user-row-\#{bob.id}")`
        * text extracted from one element first
        * a full or delimited value: `"PIN 4321"`, `">Bob<"`, `~s("Ana")` in JSON
        * a decoded field: `assert Jason.decode!(raw)["comments"] == []`

      The haystack is a call to `live`, `live_isolated`, `render`, the `render_*` event
      helpers, the project's checked render_async helper (for example `render_async!`),
      `render_isolated_component`, `html_response`, `response`, `inspect`,
      `Kernel.inspect`, `Jason.encode!` or `conn.resp_body`, or a variable bound from one of
      those in the same test, in a `for` generator over a list of them, or as the argument
      of a local helper. By default, the literal is a string or `~r` sigil of 4 or fewer base64url
      characters (letters, digits, `_`, `-`), of 6 or fewer lowercase hex characters (UUIDs),
      or of 5 or fewer digits, with or without `\\b`, digit lookarounds or `[^0-9]`/`\\D`
      around them; module attributes holding a string are resolved. An element-scoped
      `render` holds no session token, so only the digits rule applies to it.

      `inspect` and `Jason.encode!` output, a raw `response` or `resp_body`, an email
      `text_body` or `html_body` (also bound by `%{text_body: body} = email`) and a
      `capture_log` or `with_log` log also carry UUIDs, sequence ids, `System.unique_integer`
      suffixes and microsecond timestamps. By default, a literal of 8 or fewer
      characters made only of digits, lowercase a-f and dashes (`"52345"`, `"481-27"`,
      `"abc"`) is reported too. Refute the full value (`"5555550100"`), a bounded regex
      (`~r/(?<![0-9a-f.])6789(?![0-9a-f.-])/`) or the decoded field instead. A privacy
      refute needs the bounded regex: a full or quoted value misses a masked leak.

      Each limit is inclusive. A literal can match multiple shapes. For example,
      a digit string on a page can also match the word or lowercase hex limit.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#never-refute-a-short-literal-against-a-whole-page
      """,
      params: [
        max_digits: "Maximum digit count, excluding supported regex boundaries.",
        max_word_length: "Maximum length of a base64url word in characters.",
        max_hex_length: "Maximum length of a lowercase hexadecimal string in characters.",
        max_id_length: "Maximum length of an ID fragment in characters, including dashes.",
        render_async_helper: "The name of the project helper that waits on async work and raises its failures."
      ]
    ]

  use CredoSnowplow.Helpers.RequiredParams,
    optional: [
      max_digits: {:positive_integer, 5},
      max_word_length: {:positive_integer, 4},
      max_hex_length: {:positive_integer, 6},
      max_id_length: {:positive_integer, 8}
    ]

  @page_calls [
    :live,
    :live_isolated,
    :render,
    :render_async,
    :render_click,
    :render_submit,
    :render_change,
    :render_hook,
    :render_patch,
    :render_blur,
    :render_focus,
    :render_keydown,
    :render_keyup,
    :render_isolated_component,
    :live_isolated_component,
    :html_response
  ]
  @text_fields [:text_body, :html_body]
  @scopes [:test, :setup, :setup_all, :def, :defp]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    ast = SourceFile.ast(source_file)
    attributes = string_attributes(ast)
    options = Params.get(params, __MODULE__)
    page_calls = @page_calls ++ List.wrap(options.render_async_helper)
    scopes = scopes(ast)
    helper_params = helper_params(scopes, page_calls)

    scopes
    |> Enum.flat_map(&violations(&1, attributes, helper_params, page_calls, options))
    |> Enum.sort_by(fn {line, _literal} -> line end)
    |> Enum.map(fn {line, literal} -> issue(issue_meta, line, literal) end)
  end

  defp string_attributes(ast) do
    ast
    |> Macro.prewalk(%{}, fn
      {:@, _, [{name, _, [value]}]} = node, acc when is_atom(name) and is_binary(value) ->
        {node, Map.put(acc, name, value)}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  defp scopes(ast) do
    ast
    |> Macro.prewalk([], fn
      {scope, _, args} = node, acc when scope in @scopes and is_list(args) ->
        {:ok, [node | acc]}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  defp helper_params(scopes, page_calls) do
    helpers =
      scopes
      |> Enum.flat_map(&helper_head/1)
      |> MapSet.new(fn {name, args} -> {name, length(args)} end)

    Enum.reduce(scopes, %{}, fn scope, acc ->
      bindings = bindings(scope, %{}, page_calls)

      scope
      |> Macro.prewalk(acc, fn
        {name, _, args} = node, found when is_atom(name) and is_list(args) ->
          {node, record_call(found, helpers, {name, args}, bindings, page_calls)}

        node, found ->
          {node, found}
      end)
      |> elem(1)
    end)
  end

  defp record_call(found, helpers, {name, args}, bindings, page_calls) do
    if MapSet.member?(helpers, {name, length(args)}) do
      args
      |> Enum.with_index()
      |> Enum.reduce(found, fn {arg, index}, acc ->
        record_arg(acc, {name, length(args), index}, haystack_kinds(arg, bindings, page_calls))
      end)
    else
      found
    end
  end

  defp record_arg(acc, _key, []) do
    acc
  end

  defp record_arg(acc, key, kinds) do
    Map.update(acc, key, kinds, &Enum.uniq(&1 ++ kinds))
  end

  defp helper_head({scope, _, [{:when, _, [head | _]} | _]}) when scope in [:def, :defp] do
    helper_head({scope, [], [head]})
  end

  defp helper_head({scope, _, [{name, _, args} | _]})
       when scope in [:def, :defp] and is_atom(name) and is_list(args) do
    [{name, args}]
  end

  defp helper_head(_scope) do
    []
  end

  defp seed(scope, params) do
    scope
    |> helper_head()
    |> Enum.flat_map(fn {name, args} ->
      args
      |> Enum.with_index()
      |> Enum.flat_map(fn
        {{var, _, context}, index} when is_atom(var) and is_atom(context) ->
          [{var, Map.get(params, {name, length(args), index}, [])}]

        _arg ->
          []
      end)
    end)
    |> Enum.reject(fn {_var, kinds} -> kinds == [] end)
    |> Map.new()
  end

  defp violations(scope, attributes, params, page_calls, options) do
    bindings = bindings(scope, seed(scope, params), page_calls)

    scope
    |> Macro.prewalk([], fn
      {:refute, meta, [subject | _]} = node, acc ->
        {node, add_violation(acc, meta[:line], match_parts(subject), {bindings, page_calls, options}, attributes)}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  defp add_violation(acc, _line, nil, _context, _attributes) do
    acc
  end

  defp add_violation(acc, line, {haystack, needle}, {bindings, page_calls, options}, attributes) do
    kinds = haystack_kinds(haystack, bindings, page_calls)
    literal = literal(needle, attributes)

    if Enum.any?(kinds, &short?(&1, literal, options)) do
      [{line, literal} | acc]
    else
      acc
    end
  end

  defp match_parts({:=~, _, [haystack, needle]}) do
    {haystack, needle}
  end

  defp match_parts({{:., _, [{:__aliases__, _, [:String]}, :contains?]}, _, [haystack, needle]}) do
    {haystack, needle}
  end

  defp match_parts({:|>, _, [haystack, {{:., _, [{:__aliases__, _, [:String]}, :contains?]}, _, [needle]}]}) do
    {haystack, needle}
  end

  defp match_parts(_subject) do
    nil
  end

  defp bindings(scope, seed, page_calls) do
    scope
    |> Macro.prewalk(seed, fn
      {:=, _, [{result, log}, value]} = node, acc ->
        if with_log?(value) do
          {node, bind(acc, log, [:text])}
        else
          {node, bind_match(acc, {result, log}, value, page_calls)}
        end

      {:=, _, [pattern, value]} = node, acc ->
        {node, bind_match(acc, pattern, value, page_calls)}

      {:<-, _, [pattern, values]} = node, acc when is_list(values) ->
        {node, bind(acc, pattern, Enum.flat_map(values, &haystack_kinds(&1, acc, page_calls)))}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  defp bind_match(acc, pattern, value, page_calls) do
    acc
    |> bind(pattern, haystack_kinds(value, acc, page_calls))
    |> bind_text_fields(pattern)
  end

  defp bind_text_fields(acc, pattern) do
    pattern
    |> Macro.prewalk([], fn
      {:%{}, _, pairs} = node, found when is_list(pairs) ->
        {node, found ++ for({field, value} <- pairs, field in @text_fields, do: value)}

      node, found ->
        {node, found}
    end)
    |> elem(1)
    |> Enum.reduce(acc, &bind(&2, &1, [:text]))
  end

  defp with_log?({:with_log, _, args}) when is_list(args) do
    true
  end

  defp with_log?({{:., _, [_module, :with_log]}, _, args}) when is_list(args) do
    true
  end

  defp with_log?(_value) do
    false
  end

  defp bind(acc, _pattern, []) do
    acc
  end

  defp bind(acc, pattern, kinds) do
    pattern
    |> Macro.prewalk([], fn
      {name, _, context} = node, names when is_atom(name) and is_atom(context) -> {node, [name | names]}
      node, names -> {node, names}
    end)
    |> elem(1)
    |> Enum.reduce(acc, fn name, bound -> Map.update(bound, name, kinds, &Enum.uniq(&1 ++ kinds)) end)
  end

  defp haystack_kinds({name, _, context}, bindings, _page_calls) when is_atom(name) and is_atom(context) do
    Map.get(bindings, name, [])
  end

  defp haystack_kinds(expr, bindings, page_calls) do
    case haystack_kind(expr, bindings, page_calls) do
      nil -> []
      kind -> [kind]
    end
  end

  defp haystack_kind({name, _, context}, bindings, _page_calls) when is_atom(name) and is_atom(context) do
    bindings
    |> Map.get(name, [])
    |> List.first()
  end

  defp haystack_kind({:|>, _, [_input, {:render, _, []}] = pipe}, _bindings, _page_calls) do
    if element?(hd(pipe)), do: :element, else: :page
  end

  defp haystack_kind({:|>, _, [_input, call]}, bindings, page_calls) do
    haystack_kind(call, bindings, page_calls)
  end

  defp haystack_kind({:render, _, [first | _]}, _bindings, _page_calls) do
    if element?(first), do: :element, else: :page
  end

  defp haystack_kind({{:., _, [{:__aliases__, _, [:Jason]}, :encode!]}, _, _args}, _bindings, _page_calls) do
    :blob
  end

  defp haystack_kind({:inspect, _, args}, _bindings, _page_calls) when is_list(args) do
    :blob
  end

  defp haystack_kind({{:., _, [{:__aliases__, _, [:Kernel]}, :inspect]}, _, args}, _bindings, _page_calls)
       when is_list(args) do
    :blob
  end

  defp haystack_kind({:response, _, args}, _bindings, _page_calls) when is_list(args) do
    :blob
  end

  defp haystack_kind({{:., _, [_module, :response]}, _, args}, _bindings, _page_calls) when is_list(args) do
    :blob
  end

  defp haystack_kind({:capture_log, _, args}, _bindings, _page_calls) when is_list(args) do
    :text
  end

  defp haystack_kind({{:., _, [_module, :capture_log]}, _, args}, _bindings, _page_calls) when is_list(args) do
    :text
  end

  defp haystack_kind({{:., _, [_email, field]}, _, []}, _bindings, _page_calls) when field in @text_fields do
    :text
  end

  defp haystack_kind({{:., _, [_conn, :resp_body]}, _, []}, _bindings, _page_calls) do
    :blob
  end

  defp haystack_kind({{:., _, [_module, name]}, _, args}, _bindings, page_calls) when is_list(args) do
    page_kind(name, page_calls)
  end

  defp haystack_kind({name, _, args}, _bindings, page_calls) when is_list(args) do
    page_kind(name, page_calls)
  end

  defp haystack_kind(_expr, _bindings, _page_calls) do
    nil
  end

  defp page_kind(name, page_calls) do
    if name in page_calls, do: :page
  end

  defp element?({:element, _, args}) when is_list(args) do
    true
  end

  defp element?({:|>, _, [_input, call]}) do
    element?(call)
  end

  defp element?(_expr) do
    false
  end

  defp literal(value, _attributes) when is_binary(value) do
    value
  end

  defp literal({:@, _, [{name, _, _}]}, attributes) do
    Map.get(attributes, name)
  end

  defp literal({:sigil_r, _, [{:<<>>, _, [source]}, _modifiers]}, _attributes) when is_binary(source) do
    source
  end

  defp literal(_needle, _attributes) do
    nil
  end

  defp short?(_kind, nil, _options), do: false

  defp short?(:element, literal, options), do: short_number?(literal, options.max_digits)

  defp short?(:page, literal, options) do
    short_number?(literal, options.max_digits) or
      (byte_size(literal) <= options.max_word_length and Regex.match?(~r/\A[A-Za-z0-9_-]+\z/, literal)) or
      (byte_size(literal) <= options.max_hex_length and Regex.match?(~r/\A[0-9a-f]+\z/, literal))
  end

  defp short?(:blob, literal, options) do
    short?(:page, literal, options) or short?(:text, literal, options)
  end

  defp short?(:text, literal, options) do
    byte_size(literal) <= options.max_id_length and Regex.match?(~r/\A[0-9a-f-]+\z/, literal)
  end

  @number ~r/\A(?:\\b|\(\?<!\\d\)|\[\^0-9\]|\\D)?(\d+)(?:\\b|\(\?!\\d\)|\[\^0-9\]|\\D)?\z/

  defp short_number?(literal, max_digits) do
    case Regex.run(@number, literal, capture: :all_but_first) do
      [digits] -> byte_size(digits) <= max_digits
      nil -> false
    end
  end

  defp issue(issue_meta, line_no, literal) do
    format_issue(
      issue_meta,
      line_no: line_no,
      message:
        "Refuting the short literal #{inspect(literal)} against a whole page or blob can match a " <>
          "random token or a sequence id. Refute an id-scoped element or a full value instead."
    )
  end
end
