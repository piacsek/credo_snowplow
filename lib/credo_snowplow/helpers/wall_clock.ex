defmodule CredoSnowplow.Helpers.WallClock do
  @moduledoc false

  @calls [
    {[:DateTime], :utc_now},
    {[:Date], :utc_today},
    {[:DateTime], :now},
    {[:DateTime], :now!},
    {[:Calendar, :DateTime], :now!},
    {[:NaiveDateTime], :utc_now},
    {[:NaiveDateTime], :local_now},
    {[:System], :system_time},
    {[:System], :os_time},
    {[:Timex], :now},
    {[:Timex], :today}
  ]

  def reads(ast) do
    ast
    |> Macro.prewalk([], &collect/2)
    |> elem(1)
    |> Enum.reverse()
  end

  defp collect(node, acc) do
    case read(node) do
      nil -> {node, acc}
      found -> {node, [found | acc]}
    end
  end

  defp read({{:., _, [{:__aliases__, _, parts}, name]}, meta, _}) when {parts, name} in @calls do
    {meta[:line], Enum.join(parts ++ [name], ".")}
  end

  defp read({{:., _, [module, :system_time]}, meta, args}) when module in [:erlang, :os] and length(args) in [0, 1] do
    {meta[:line], "#{inspect(module)}.system_time"}
  end

  defp read(_), do: nil

  def passthrough?({:&, _, [{:/, _, [call, _arity]}]}), do: direct?(call)
  def passthrough?({:&, _, [call]}), do: direct?(call)
  def passthrough?({:fn, _, [{:->, _, [_params, body]}]}), do: direct?(body)
  def passthrough?(_), do: false

  defp direct?({:|>, _, [arg, {{:., _, [_, _]}, _, args} = call]}) when is_list(args) do
    direct?(Macro.pipe(arg, call, 0))
  end

  defp direct?(call), do: read(call) != nil
end
