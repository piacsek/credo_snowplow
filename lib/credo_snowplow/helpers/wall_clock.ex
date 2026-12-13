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

  defp collect({{:., _, [{:__aliases__, _, parts}, name]}, meta, _} = node, acc)
       when {parts, name} in @calls do
    {node, [{meta[:line], Enum.join(parts ++ [name], ".")} | acc]}
  end

  defp collect(node, acc), do: {node, acc}

  def passthrough?({:&, _, [{:/, _, [call, _arity]}]}), do: direct?(call)
  def passthrough?({:&, _, [call]}), do: direct?(call)
  def passthrough?({:fn, _, [{:->, _, [_params, body]}]}), do: direct?(body)
  def passthrough?(_), do: false

  defp direct?({{:., _, [{:__aliases__, _, parts}, name]}, _, _}), do: {parts, name} in @calls
  defp direct?(_), do: false
end
