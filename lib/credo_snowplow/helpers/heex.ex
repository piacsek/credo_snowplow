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
  def init(_opts), do: []
  @impl true
  def handle_begin(_state), do: []
  @impl true
  def handle_end(state), do: handle_body(state)
  @impl true
  def handle_body(state), do: {:__block__, [], Enum.reverse(state)}
  @impl true
  def handle_expr(state, _marker, ast), do: [ast | state]

  @impl true
  def handle_text(state, meta, text), do: scan(text, meta[:line], state)

  defp scan(text, line, state) do
    case String.split(text, "{", parts: 2) do
      [prefix, rest] ->
        line = advance(line, prefix)
        expression(rest, line, state, 0)

      [_] ->
        state
    end
  end

  # Ask the Elixir parser where an expression can end. A closing brace
  # inside a map, tuple or string leaves an incomplete prefix.
  defp expression(text, line, state, offset) do
    case :binary.match(text, "}", scope: {offset, byte_size(text) - offset}) do
      {index, 1} ->
        code = binary_part(text, 0, index)
        rest = binary_part(text, index + 1, byte_size(text) - index - 1)

        case Code.string_to_quoted(code, line: line, emit_warnings: false) do
          {:ok, ast} -> scan(rest, advance(line, code), [ast | state])
          {:error, _} -> expression(text, line, state, index + 1)
        end

      :nomatch ->
        state
    end
  end

  defp advance(line, text), do: line + length(:binary.matches(text, "\n"))
end
