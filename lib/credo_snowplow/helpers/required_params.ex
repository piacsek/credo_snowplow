defmodule CredoSnowplow.Helpers.RequiredParams do
  @moduledoc false

  alias Credo.Execution.ExecutionIssues

  defmacro __using__(rules) do
    quote do
      @doc false
      def snowplow_required_params, do: unquote(rules)

      # Existing users may have configured individual tuples without the plugin.
      # Check once per configured check in that case, even for an empty file list.
      @impl true
      def run_on_all_source_files(exec, files, params) do
        case unquote(__MODULE__).errors({__MODULE__, params}) do
          [] -> super(exec, files, params)
          _ when is_nil(exec.checks) -> super(exec, files, params)
          errors -> unquote(__MODULE__).report(exec, __MODULE__, errors)
        end
      end
    end
  end

  def errors({_check, false}), do: []

  def errors({check, params}) do
    if Code.ensure_loaded?(check) and function_exported?(check, :snowplow_required_params, 0) do
      rules = check.snowplow_required_params()
      alternatives = Keyword.get(rules, :one_of, [])

      one_of_errors(check, params, alternatives) ++
        for {key, {type, example}} <- required(rules, params),
            not valid?(type, params[key]) do
          "#{inspect(check)} requires #{key} (#{description(type)}). Example: #{key}: #{inspect(example)}"
        end
    else
      []
    end
  end

  defp one_of_errors(_check, _params, []), do: []

  defp one_of_errors(check, params, alternatives) do
    if Enum.any?(alternatives, fn {key, _} -> Keyword.has_key?(params, key) end) do
      []
    else
      examples = Enum.map_join(alternatives, " or ", fn {key, {_, example}} -> "#{key}: #{inspect(example)}" end)
      ["#{inspect(check)} requires at least one option. Supply #{examples}."]
    end
  end

  defp required(rules, params) do
    together = Keyword.get(rules, :together, [])
    optional = Keyword.get(rules, :optional, []) ++ Keyword.get(rules, :one_of, [])
    supplied = Enum.filter(optional, fn {key, _} -> Keyword.has_key?(params, key) end)
    required = Keyword.get(rules, :required, []) ++ supplied

    if Enum.any?(together, fn {key, _} -> Keyword.has_key?(params, key) end) do
      required ++ together
    else
      required
    end
  end

  def report(exec, check, errors) do
    ExecutionIssues.append(exec, %Credo.Issue{
      check: check,
      category: :warning,
      priority: Credo.Priority.to_integer(:high),
      exit_status: 1,
      filename: ".credo.exs",
      message: Enum.join(errors, "\n")
    })

    :ok
  end

  defp valid?(:reply_tags, [_ | _] = pairs), do: valid_list?(:tag_pair, pairs)
  defp valid?(:tag_pair, {cast, reply}), do: valid?(:field, cast) and valid?(:field, reply)
  defp valid?(:ets_write_tags, [_ | _] = tags), do: valid_list?(:field, tags)

  defp valid?(:callbacks, [_ | _] = callbacks), do: valid_list?(:callback, callbacks)
  defp valid?(:callback, {name, arity}), do: valid?(:function, name) and is_integer(arity) and arity in 0..255

  defp valid?(:module_list, [_ | _] = modules), do: valid_list?(:module, modules)
  defp valid?(:function_list, [_ | _] = functions), do: valid_list?(:function, functions)

  defp valid?(:module, module) when is_atom(module) do
    Regex.match?(~r/\AElixir(\.[A-Z][a-zA-Z_0-9]*)+\z/, Atom.to_string(module))
  end

  defp valid?(:function, name) when is_atom(name) and name not in [nil, true, false] do
    Regex.match?(~r/\A[a-z_][a-zA-Z_0-9]*[?!]?\z/, Atom.to_string(name))
  end

  defp valid?(:field_map, owners) when is_map(owners) and map_size(owners) > 0 do
    Enum.all?(owners, fn {owner, fields} ->
      valid?(:string, owner) and match?([_ | _], fields) and valid_list?(:field, fields)
    end)
  end

  defp valid?(:field, field) when is_atom(field) and field not in [nil, true, false],
    do: valid?(:string, Atom.to_string(field))

  defp valid?(:string_list, [_ | _] = keys), do: valid_list?(:string, keys)
  defp valid?(:string, value), do: is_binary(value) and String.trim(value) != ""

  defp valid?(:stop_messages, [_ | _] = tags), do: valid_list?(:field, tags)
  defp valid?(:writers, [_ | _] = writers), do: valid_list?(:writer, writers)

  defp valid?(:writer, {module, name, arity}),
    do: valid?(:module, module) and valid?(:function, name) and is_integer(arity) and arity in 1..255

  defp valid?(:positive_integer, value), do: is_integer(value) and value > 0
  defp valid?(:regex, value), do: is_struct(value, Regex)
  defp valid?(_type, _value), do: false

  defp valid_list?(_type, []), do: true
  defp valid_list?(type, [value | rest]), do: valid?(type, value) and valid_list?(type, rest)
  defp valid_list?(_type, _invalid), do: false

  defp description(:reply_tags), do: "a non-empty list of cast and reply atom pairs"
  defp description(:ets_write_tags), do: "a non-empty list of cast tags"
  defp description(:callbacks), do: "a non-empty list of callback names and arities"
  defp description(:function_list), do: "a non-empty list of function name atoms"
  defp description(:module_list), do: "a non-empty list of Elixir modules"
  defp description(:positive_integer), do: "a positive integer"
  defp description(:field_map), do: "a non-empty map of owner strings to non-empty lists of field atoms"
  defp description(:string_list), do: "a non-empty list of non-blank strings"
  defp description(:stop_messages), do: "a non-empty list of stop message atoms"
  defp description(:writers), do: "a non-empty list of module, function and positive arity tuples"
  defp description(:regex), do: "a regular expression"
  defp description(:module), do: "an Elixir module"
  defp description(:function), do: "a function name atom"
end
