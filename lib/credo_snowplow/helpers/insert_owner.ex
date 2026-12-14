defmodule CredoSnowplow.Helpers.InsertOwner do
  @moduledoc false

  def resolve(owner, tables) do
    name = to_string(owner)
    Map.get(tables, name, name)
  end

  def bulk({table, _schema}) when is_binary(table), do: table
  def bulk(table) when is_binary(table), do: table
  def bulk(schema), do: schema(schema)

  def schema({:__aliases__, _, segments}) do
    segments
    |> List.last()
    |> Atom.to_string()
    |> Macro.underscore()
  end

  def schema(_struct_alias) do
    nil
  end
end
