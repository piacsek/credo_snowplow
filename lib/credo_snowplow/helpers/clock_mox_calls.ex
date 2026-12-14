defmodule CredoSnowplow.Helpers.ClockMoxCalls do
  @moduledoc false

  alias CredoSnowplow.Helpers.ModuleRef
  alias CredoSnowplow.Helpers.WallClock

  # Return the remainder too, so mixed-clock detection can ignore reads inside the stubs.
  def extract(ast, params) do
    mock = params[:clock_mock]
    callbacks = params[:clock_callbacks]
    {rest, stubs} = Macro.prewalk(ast, [], &walk(&1, &2, mock, callbacks))
    {rest, Enum.reverse(stubs)}
  end

  defp walk({:|>, _, _} = node, acc, mock, callbacks) do
    [{head, _} | stages] = Macro.unpipe(node)

    if alias_of?(head, mock) do
      {rest, stubs} =
        Enum.map_reduce(stages, acc, fn {stage, _}, calls ->
          walk(Macro.pipe(head, stage, 0), calls, mock, callbacks)
        end)

      {{:__block__, [], rest}, stubs}
    else
      {node, acc}
    end
  end

  defp walk({name, meta, [target, callback | args]} = node, acc, mock, callbacks)
       when is_atom(callback) and args != [] do
    if stub?(name) and alias_of?(target, mock) do
      fun = List.last(args)
      signature = {callback, arity(fun)}

      if callbacks in [nil, []] or signature in callbacks do
        {nil, [%{line: meta[:line], callback: signature, kind: classify(fun)} | acc]}
      else
        {node, acc}
      end
    else
      {node, acc}
    end
  end

  defp walk(node, acc, _mock, _callbacks), do: {node, acc}

  defp stub?({:., _, [{:__aliases__, _, [:Mox]}, name]}), do: name in [:stub, :expect]
  defp stub?(name), do: name in [:stub, :expect]

  defp arity({:fn, _, [{:->, _, [[{:when, _, guarded}], _]} | _]}), do: length(guarded) - 1
  defp arity({:fn, _, [{:->, _, [args, _]} | _]}), do: length(args)
  defp arity({:&, _, [{:/, _, [_, arity]}]}), do: arity

  defp arity({:&, _, [body]}) do
    {_body, arity} =
      Macro.prewalk(body, 0, fn
        {:&, _, [n]} = node, highest when is_integer(n) -> {node, max(n, highest)}
        node, highest -> {node, highest}
      end)

    arity
  end

  defp arity(_), do: nil

  defp classify(fun) do
    cond do
      WallClock.passthrough?(fun) -> :passthrough
      match?({:fn, _, _}, fun) and WallClock.reads(fun) == [] -> :frozen
      true -> :unknown
    end
  end

  def alias_of?({:__aliases__, _, parts}, module) when not is_nil(module) do
    segments = module |> Module.split() |> Enum.map(&String.to_atom/1)

    length(parts) >= min_segments(segments) and ModuleRef.suffix?(parts, segments)
  end

  def alias_of?(_node, _module) do
    false
  end

  defp min_segments(segments) do
    if List.last(segments) == :Mox, do: 2, else: 1
  end
end
