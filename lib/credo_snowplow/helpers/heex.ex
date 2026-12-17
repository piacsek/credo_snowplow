defmodule CredoSnowplow.Helpers.HEEx do
  @moduledoc false
  @behaviour EEx.Engine

  def expand_sigils(ast), do: Macro.prewalk(ast, &expand/1)

  defp expand({:sigil_H, meta, [{:<<>>, body, [text]}, _]}) when is_binary(text) do
    line = if Keyword.has_key?(body, :indentation), do: meta[:line] + 1, else: meta[:line]
    expressions(text, line)
  end

  defp expand(node), do: node

  # Let EEx assemble complete blocks (including do/else/end) without evaluating them.
  def expressions(text, line \\ 1) do
    EEx.compile_string(text, engine: __MODULE__, line: line)
  rescue
    _ in [EEx.SyntaxError, SyntaxError, TokenMissingError] -> []
  end

  @impl true
  def init(_opts), do: {[], :body}
  @impl true
  def handle_begin({_nodes, mode}), do: {[], mode}
  @impl true
  def handle_end(state), do: handle_body(state)
  @impl true
  def handle_body({nodes, _mode}), do: {:__block__, [], Enum.reverse(nodes)}
  @impl true
  def handle_expr({nodes, mode}, _marker, ast), do: {[ast | nodes], mode}

  @impl true
  def handle_text(state, meta, text), do: scan(text, meta[:line], state)

  # Curly interpolation is disabled in quoted attributes and raw text.
  # Keep the mode across EEx tags, which can occur inside these regions.
  defp scan("", _line, state), do: state

  defp scan(text, line, {nodes, {:literal, closing, mode}} = state) do
    case String.split(text, closing, parts: 2) do
      [prefix, rest] -> scan(rest, advance(line, prefix), {nodes, mode})
      [_] -> state
    end
  end

  defp scan("<!--" <> rest, line, {nodes, :body}) do
    scan(rest, line, {nodes, {:literal, "-->", :body}})
  end

  defp scan("<" <> rest, line, {nodes, :body}) do
    [name] = Regex.run(~r/^[^\s>\/]*/, rest)
    scan(rest, line, {nodes, {:tag, name}})
  end

  defp scan(<<quote, rest::binary>>, line, {nodes, {:tag, _} = mode}) when quote in [?", ?'] do
    scan(rest, line, {nodes, {:literal, <<quote>>, mode}})
  end

  defp scan("/>" <> rest, line, {nodes, {:tag, _}}), do: scan(rest, line, {nodes, :body})

  defp scan("phx-no-curly-interpolation" <> rest, line, {nodes, {:tag, name}}) when is_binary(name) do
    scan(rest, line, {nodes, {:tag, {:raw, name}}})
  end

  defp scan(">" <> rest, line, {nodes, {:tag, tag}}) do
    mode =
      case tag do
        {:raw, name} -> {:literal, "</#{name}>", :body}
        name when name in ["script", "style"] -> {:literal, "</#{name}>", :body}
        _ -> :body
      end

    scan(rest, line, {nodes, mode})
  end

  defp scan("{" <> rest, line, state), do: expression(rest, line, state, 0)
  defp scan("\n" <> rest, line, state), do: scan(rest, line + 1, state)
  defp scan(<<_, rest::binary>>, line, state), do: scan(rest, line, state)

  # Ask the Elixir parser where an expression can end. A closing brace
  # inside a map, tuple or string leaves an incomplete prefix.
  defp expression(text, line, state, offset) do
    case :binary.match(text, "}", scope: {offset, byte_size(text) - offset}) do
      {index, 1} ->
        code = binary_part(text, 0, index)
        rest = binary_part(text, index + 1, byte_size(text) - index - 1)

        case Code.string_to_quoted(code, line: line, emit_warnings: false) do
          {:ok, ast} -> scan(rest, advance(line, code), handle_expr(state, "", ast))
          {:error, _} -> expression(text, line, state, index + 1)
        end

      :nomatch ->
        state
    end
  end

  defp advance(line, text), do: line + length(:binary.matches(text, "\n"))
end
