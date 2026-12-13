defmodule CredoSnowplow.SkipTagRequiresTicket do
  use Credo.Check,
    base_priority: :high,
    category: :warning,
    exit_status: 3,
    param_defaults: [
      ticket_pattern: "[A-Z][A-Z0-9]+-\\d+",
      ticket_example: "TICKET-123",
      quarantine_tag: :quarantine
    ],
    explanations: [
      check: """
      A skipped test never runs again, so nobody learns when it is fixed or when it rots.
      `@tag :skip`, `@tag skip: "..."`, `@moduletag` and `@describetag` skips are not allowed.

      Fix the root cause. If a genuinely flaky test cannot be fixed yet, quarantine it with a
      ticket key and nothing else in the value:

          @tag quarantine: "TICKET-123"

      Exclude quarantined tests from normal runs and run them on a schedule, so the ones that
      pass every time can leave quarantine. Delete tests that fail by design or cover removed
      behavior, and tag tests that call a third-party service `:external`.

      Guide: https://hexdocs.pm/credo_snowplow/flaky-tests.html#quarantine-with-a-ticket-instead-of-skipping
      """,
      params: [
        ticket_pattern: "Regex source a quarantine value must match in full, for example `\"[A-Z]+-\\\\d+\"`.",
        ticket_example: "The ticket key shown in issue messages.",
        quarantine_tag: "The tag that quarantines a test."
      ]
    ]

  @tag_attributes [:tag, :moduletag, :describetag]

  def run(%SourceFile{} = source_file, params \\ []) do
    issue_meta = IssueMeta.for(source_file, params)

    config = %{
      ticket_regex: Regex.compile!("\\A(?:#{Params.get(params, :ticket_pattern, __MODULE__)})\\z"),
      ticket_example: Params.get(params, :ticket_example, __MODULE__),
      quarantine_tag: Params.get(params, :quarantine_tag, __MODULE__)
    }

    source_file
    |> SourceFile.ast()
    |> Macro.prewalk([], &collect(&1, &2, config))
    |> elem(1)
    |> Enum.reverse()
    |> Enum.map(&issue(issue_meta, &1))
  end

  defp collect({:@, meta, [{attribute, _, [value]}]} = node, acc, config)
       when attribute in @tag_attributes do
    case violation(value, config) do
      nil -> {node, acc}
      message -> {node, [{meta[:line], message} | acc]}
    end
  end

  defp collect(node, acc, _config) do
    {node, acc}
  end

  defp violation(:skip, config) do
    "Do not skip tests. Fix the cause, or quarantine with #{example(config)}."
  end

  defp violation(tag, %{quarantine_tag: tag} = config) when is_atom(tag) do
    quarantine_message(config)
  end

  defp violation({:%{}, _, pairs}, config) do
    violation(pairs, config)
  end

  defp violation(pairs, config) when is_list(pairs) do
    cond do
      not Keyword.keyword?(pairs) ->
        nil

      Keyword.has_key?(pairs, :skip) ->
        violation(:skip, config)

      Keyword.has_key?(pairs, config.quarantine_tag) ->
        quarantine_violation(Keyword.fetch!(pairs, config.quarantine_tag), config)

      true ->
        nil
    end
  end

  defp violation(_value, _config) do
    nil
  end

  defp quarantine_violation(ticket, config) when is_binary(ticket) do
    if String.match?(ticket, config.ticket_regex) do
      nil
    else
      quarantine_message(config)
    end
  end

  defp quarantine_violation(_ticket, config) do
    quarantine_message(config)
  end

  defp quarantine_message(config) do
    "A quarantine value must be a ticket key and nothing else, like #{example(config)}."
  end

  defp example(config) do
    "`@tag #{config.quarantine_tag}: \"#{config.ticket_example}\"`"
  end

  defp issue(issue_meta, {line_no, message}) do
    format_issue(issue_meta, line_no: line_no, message: message)
  end
end
