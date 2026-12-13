defmodule CredoSnowplow.ConfirmFormWithoutBarrier do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [
      confirm_selector: "#confirm-dialog-form",
      redirect_helper: :await_redirect,
      patch_helper: :await_patch,
      render_async_helper: nil
    ],
    explanations: [
      check: """
      Some confirm dialogs do not run their action in the submit handler. The
      component handles the confirm form's submit by sending the LiveView a message
      (`send(self(), {:confirmed, payload})`), and the action runs later, in the
      LiveView's `handle_info/2`. `render_submit/1` returns as soon as the
      component acknowledges the event, before the action, its side effects and
      its redirect have happened.

      Anything that does not go through the LiveView after the submit races that
      handler: a `Repo` read, `assert_enqueued`, or a fresh `live(conn, path)` (a new
      process that does not drain the old one's mailbox). A bare `assert_redirect` or
      `assert_patch` only waits for its timeout, so a slow action fails it.

      Follow every confirm form submit (for example on `#confirm-dialog-form`) with a
      barrier on the view:

          view |> form("#confirm-dialog-form", params) |> render_submit()
          await_redirect(view, ~p"/admin/users")

      The redirect and patch helpers (for example `await_redirect/1,2` and
      `await_patch/1,2`) are project test helpers that ping the LiveView
      behind the queued action before asserting the navigation. When the action
      stays on the page, `render(view)` or `has_element?/2,3` is the barrier.
      `element/2` alone only builds a selector and does not wait.

      Same-file helpers are resolved: a call to a local function whose body ends in
      a confirm submit is checked like the submit itself, and a call to a local
      function that renders, and does not call `live/2`, counts as a barrier.
      A submit that ends a `do` block or a `fn` must be followed by a barrier
      after that block.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#wait-for-a-confirmed-action-before-reading-its-effects
      """,
      params: [
        confirm_selector: "The selector of the confirm form whose submit only queues the action.",
        redirect_helper: "The name of the helper that waits for the queued action, then asserts a redirect.",
        patch_helper: "The name of the helper that waits for the queued action, then asserts a patch.",
        render_async_helper: "The name of the project helper that waits on async work and raises its failures."
      ]
    ]

  @barriers [
    :render,
    :has_element?,
    :render_async,
    :render_click,
    :render_submit,
    :render_change,
    :render_hook,
    :render_blur,
    :render_focus,
    :render_keydown,
    :render_keyup
  ]
  @navigation_asserts [:assert_redirect, :assert_patch]
  @remounts [:live, :live_isolated]
  @test_blocks [:test, :setup]
  @definitions [:def, :defp]
  @scopes [:def, :defp, :defmacro, :defmacrop, :defmodule, :describe, :test, :setup, :setup_all]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)
    ast = SourceFile.ast(source_file)
    config = config(params)

    ast
    |> scan(local_helpers(ast, config), [])
    |> Enum.reverse()
    |> Enum.map(&issue(issue_meta, &1, config))
  end

  defp config(params) do
    redirect_helper = Params.get(params, :redirect_helper, __MODULE__)
    patch_helper = Params.get(params, :patch_helper, __MODULE__)

    %{
      selector: Params.get(params, :confirm_selector, __MODULE__),
      redirect_helper: params[:redirect_helper],
      patch_helper: params[:patch_helper],
      barriers:
        [redirect_helper, patch_helper | @barriers] ++ List.wrap(Params.get(params, :render_async_helper, __MODULE__))
    }
  end

  defp local_helpers(ast, config) do
    bodies =
      ast
      |> Macro.prewalk([], fn
        {definition, _meta, [head, body_kw]} = node, acc
        when definition in @definitions and is_list(body_kw) ->
          {node, [{helper_name(head), Keyword.get(body_kw, :do)} | acc]}

        node, acc ->
          {node, acc}
      end)
      |> elem(1)
      |> Enum.reject(fn {name, _body} -> is_nil(name) end)

    empty = %{submits: [], barriers: [], form_vars: [], config: config}
    direct = classify(bodies, empty)

    classify(bodies, direct)
  end

  defp helper_name({:when, _meta, [head | _guards]}) do
    helper_name(head)
  end

  defp helper_name({name, _meta, args}) when is_atom(name) and is_list(args) do
    name
  end

  defp helper_name({name, _meta, context}) when is_atom(name) and is_atom(context) do
    name
  end

  defp helper_name(_head) do
    nil
  end

  defp classify(bodies, helpers) do
    %{
      submits: for({name, body} <- bodies, tail_submit?(exprs(body), helpers), uniq: true, do: name),
      barriers: for({name, body} <- bodies, barrier_helper?(body, helpers), uniq: true, do: name),
      form_vars: [],
      config: helpers.config
    }
  end

  defp tail_submit?([], _helpers) do
    false
  end

  defp tail_submit?(statements, helpers) do
    {init, [last]} = Enum.split(statements, -1)
    submit?(last, Enum.reduce(init, helpers, &track_form_var/2))
  end

  defp scan({definition, _meta, [_head, body_kw]}, helpers, acc)
       when definition in @definitions and is_list(body_kw) do
    scan_body(Keyword.get(body_kw, :do), true, helpers, acc)
  end

  defp scan({block, _meta, args} = node, helpers, acc) when block in @test_blocks and is_list(args) do
    case do_body(node) do
      {:ok, body} -> scan_body(body, false, helpers, acc)
      :error -> scan(args, helpers, acc)
    end
  end

  defp scan({:->, _meta, [_args, body]}, helpers, acc) do
    scan_body(body, true, helpers, acc)
  end

  defp scan({:__block__, _meta, _exprs} = block, helpers, acc) do
    scan_body(block, true, helpers, acc)
  end

  defp scan({form, _meta, args}, helpers, acc) when is_list(args) do
    scan(args, helpers, scan(form, helpers, acc))
  end

  defp scan({left, right}, helpers, acc) do
    scan(right, helpers, scan(left, helpers, acc))
  end

  defp scan(nodes, helpers, acc) when is_list(nodes) do
    Enum.reduce(nodes, acc, &scan(&1, helpers, &2))
  end

  defp scan(_node, _helpers, acc) do
    acc
  end

  defp scan_body(body, tail_allowed?, helpers, acc) do
    statements = exprs(body)
    nexts = statements |> Enum.drop(1) |> Kernel.++([:end_of_body])

    statements
    |> Enum.zip(nexts)
    |> Enum.reduce({acc, helpers}, fn {statement, next}, {acc, helpers} ->
      acc =
        statement
        |> tail_submits(helpers)
        |> Enum.reduce(acc, &check_next(&1, next, tail_allowed?, helpers, &2))

      {scan(statement, helpers, acc), track_form_var(statement, helpers)}
    end)
    |> elem(0)
  end

  defp track_form_var({:=, _meta, [{var, _var_meta, context}, value]}, helpers)
       when is_atom(var) and is_atom(context) do
    form_vars = List.delete(helpers.form_vars, var)

    if form?(value, helpers) and not calls?(value, [:render_submit]) do
      %{helpers | form_vars: [var | form_vars]}
    else
      %{helpers | form_vars: form_vars}
    end
  end

  defp track_form_var(_statement, helpers) do
    helpers
  end

  defp tail_submits(statement, helpers) do
    cond do
      submit_statement?(statement, helpers) -> [statement]
      definition?(statement) -> []
      match?({:ok, _body}, do_body(statement)) -> block_tail_submits(statement, helpers)
      true -> fn_tail_submits(statement, helpers)
    end
  end

  defp definition?({call, _meta, _args}) do
    call in @scopes
  end

  defp definition?(_statement) do
    false
  end

  defp block_tail_submits({_call, _meta, args}, helpers) do
    args
    |> List.last()
    |> Enum.flat_map(fn {_key, body} -> body_tail_submits(body, helpers) end)
  end

  defp fn_tail_submits({:=, _meta, [_pattern, {:fn, _fn_meta, _clauses}]}, _helpers) do
    []
  end

  defp fn_tail_submits({:fn, _meta, _clauses}, _helpers) do
    []
  end

  defp fn_tail_submits(statement, helpers) do
    statement
    |> Macro.prewalk([], fn
      {:fn, _meta, clauses}, acc -> {:fn_clauses, [clauses | acc]}
      node, acc -> {node, acc}
    end)
    |> elem(1)
    |> Enum.flat_map(&body_tail_submits(&1, helpers))
  end

  defp body_tail_submits([{:->, _meta, _clause} | _rest] = clauses, helpers) do
    Enum.flat_map(clauses, fn {:->, _meta, [_args, body]} -> body_tail_submits(body, helpers) end)
  end

  defp body_tail_submits(body, helpers) do
    case List.last(exprs(body)) do
      nil -> []
      last -> tail_submits(last, helpers)
    end
  end

  defp check_next(_statement, :end_of_body, true, _helpers, acc) do
    acc
  end

  defp check_next(statement, :end_of_body, false, _helpers, acc) do
    [{:ends_test, first_line(statement)} | acc]
  end

  defp check_next(statement, next, _tail_allowed?, helpers, acc) do
    cond do
      barrier?(next, helpers) -> acc
      calls?(next, @navigation_asserts) -> [{:bare_navigation, first_line(statement)} | acc]
      true -> [{:unguarded, first_line(statement)} | acc]
    end
  end

  defp exprs({:__block__, _meta, exprs}) do
    exprs
  end

  defp exprs(nil) do
    []
  end

  defp exprs(expr) do
    [expr]
  end

  defp do_body({_call, _meta, args}) when is_list(args) do
    case List.last(args) do
      [{:do, body} | _rest] -> {:ok, body}
      _other -> :error
    end
  end

  defp do_body(_node) do
    :error
  end

  defp submit_statement?(statement, helpers) do
    do_body(statement) == :error and not contains_fn?(statement) and submit?(statement, helpers)
  end

  defp submit?(nil, _helpers) do
    false
  end

  defp submit?(expr, helpers) do
    (contains_selector?(expr, helpers.config.selector) and calls?(expr, [:render_submit])) or
      submits_var?(expr, helpers.form_vars) or calls?(expr, helpers.submits)
  end

  defp form?(expr, helpers) do
    contains_selector?(expr, helpers.config.selector) or contains_var?(expr, helpers.form_vars)
  end

  defp contains_var?(_expr, []) do
    false
  end

  defp contains_var?(expr, vars) do
    expr
    |> Macro.prewalk(false, fn
      node, true -> {node, true}
      {var, _meta, context} = node, _acc when is_atom(var) and is_atom(context) -> {node, var in vars}
      node, acc -> {node, acc}
    end)
    |> elem(1)
  end

  defp submits_var?(_expr, []) do
    false
  end

  defp submits_var?(expr, vars) do
    expr
    |> Macro.prewalk(false, fn
      node, true ->
        {node, true}

      {:render_submit, _meta, [{var, _var_meta, context} | _rest]} = node, _acc when is_atom(context) ->
        {node, var in vars}

      {:|>, _meta, [{var, _var_meta, context}, {:render_submit, _call_meta, _args}]} = node, _acc
      when is_atom(context) ->
        {node, var in vars}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  defp barrier?(expr, helpers) do
    calls?(expr, helpers.config.barriers ++ helpers.barriers)
  end

  defp barrier_helper?(body, helpers) do
    barrier?(body, helpers) and not calls?(body, @remounts)
  end

  defp contains_selector?(expr, selector) do
    expr
    |> Macro.prewalk(false, fn
      node, true -> {node, true}
      ^selector = node, _acc -> {node, true}
      node, acc -> {node, acc}
    end)
    |> elem(1)
  end

  defp contains_fn?(expr) do
    expr
    |> Macro.prewalk(false, fn
      node, true -> {node, true}
      {:fn, _meta, _clauses} = node, _acc -> {node, true}
      node, acc -> {node, acc}
    end)
    |> elem(1)
  end

  defp calls?(_expr, []) do
    false
  end

  defp calls?(expr, names) do
    expr
    |> Macro.prewalk(false, fn
      node, true ->
        {node, true}

      {{:., _dot_meta, [_module, name]}, _meta, args} = node, _acc when is_list(args) ->
        {node, name in names}

      {name, _meta, args} = node, _acc when is_atom(name) and is_list(args) ->
        {node, name in names}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  defp first_line(expr) do
    expr
    |> Macro.prewalk(nil, fn
      {_form, meta, _args} = node, acc when is_list(meta) ->
        {node, min_line(acc, meta[:line])}

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
  end

  defp min_line(nil, line) do
    line
  end

  defp min_line(acc, nil) do
    acc
  end

  defp min_line(acc, line) do
    min(acc, line)
  end

  defp issue(issue_meta, {kind, line_no}, config) do
    format_issue(issue_meta, line_no: line_no, message: message(kind, config))
  end

  defp message(:bare_navigation, %{redirect_helper: redirect, patch_helper: patch})
       when is_nil(redirect) or is_nil(patch) do
    "Wait for the queued action to finish before calling `assert_redirect` or `assert_patch`."
  end

  defp message(_kind, %{redirect_helper: nil, selector: selector}) do
    "A `#{selector}` submit only queues the action. Wait for it with `render(view)` before continuing."
  end

  defp message(:unguarded, config) do
    "A `#{config.selector}` submit only queues the action. Call `#{config.redirect_helper}(view)` " <>
      "or `render(view)` before reading the database, asserting jobs or remounting."
  end

  defp message(:bare_navigation, config) do
    "A bare `assert_redirect`/`assert_patch` after a `#{config.selector}` submit only waits for its timeout. " <>
      "Use `#{config.redirect_helper}` or `#{config.patch_helper}`."
  end

  defp message(:ends_test, config) do
    "The test ends on a `#{config.selector}` submit, so the action runs after the test. " <>
      "Call `#{config.redirect_helper}(view)` or `render(view)` first."
  end
end
