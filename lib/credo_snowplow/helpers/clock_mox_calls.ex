defmodule CredoSnowplow.Helpers.ClockMoxCalls do
  @moduledoc false

  alias CredoSnowplow.Helpers.ModuleRef

  @mox_functions [:stub, :expect, :stub_with]

  def collect(ast, clock_mock) do
    ast
    |> Macro.prewalk([], &walk(&1, &2, clock_mock))
    |> elem(1)
    |> Enum.reverse()
  end

  defp walk({:|>, _meta, _args} = node, acc, clock_mock) do
    [head | stages] = pipe_stages(node)

    if alias_of?(head, clock_mock) do
      calls =
        stages
        |> Enum.map(&piped_call(head, &1))
        |> Enum.reject(&is_nil/1)

      {{:__block__, [], Enum.map(stages, &stage_args/1)}, Enum.reverse(calls) ++ acc}
    else
      {node, acc}
    end
  end

  defp walk(node, acc, clock_mock) do
    case call(node, clock_mock) do
      nil -> {node, acc}
      call -> {node, [call | acc]}
    end
  end

  defp pipe_stages({:|>, _meta, [left, right]}) do
    pipe_stages(left) ++ [right]
  end

  defp pipe_stages(node) do
    [node]
  end

  defp stage_args({_fun, _meta, args}) when is_list(args) do
    {:__block__, [], args}
  end

  defp stage_args(_stage) do
    nil
  end

  defp piped_call(mock, {{:., _, [{:__aliases__, _, [:Mox]}, fun]}, meta, args})
       when fun in @mox_functions and is_list(args) do
    %{fun: fun, line: meta[:line], args: [mock | args]}
  end

  defp piped_call(mock, {fun, meta, args}) when fun in @mox_functions and is_list(args) do
    %{fun: fun, line: meta[:line], args: [mock | args]}
  end

  defp piped_call(_mock, _stage) do
    nil
  end

  defp call({{:., _, [{:__aliases__, _, [:Mox]}, fun]}, meta, [mock | _rest] = args}, clock_mock)
       when fun in @mox_functions do
    clock_call(fun, meta, mock, args, clock_mock)
  end

  defp call({fun, meta, [mock | _rest] = args}, clock_mock) when fun in @mox_functions do
    clock_call(fun, meta, mock, args, clock_mock)
  end

  defp call(_node, _clock_mock) do
    nil
  end

  defp clock_call(fun, meta, mock, args, clock_mock) do
    if alias_of?(mock, clock_mock) do
      %{fun: fun, line: meta[:line], args: args}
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
