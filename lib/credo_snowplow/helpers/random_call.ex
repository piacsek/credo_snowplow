defmodule CredoSnowplow.Helpers.RandomCall do
  @moduledoc false

  @enum_functions [:random, :shuffle, :take_random]
  @rand_functions [:uniform, :uniform_real]

  def trigger({{:., _, [{:__aliases__, _, [:Enum]}, function]}, _meta, args})
      when function in @enum_functions and is_list(args) do
    {:ok, "Enum." <> Atom.to_string(function)}
  end

  def trigger({{:., _, [:rand, function]}, _meta, args}) when function in @rand_functions and is_list(args) do
    {:ok, ":rand." <> Atom.to_string(function)}
  end

  def trigger(_node) do
    :error
  end

  def seeds?({{:., _, [:rand, :seed]}, _meta, [_algorithm, _seed]}) do
    true
  end

  def seeds?(_node) do
    false
  end
end
