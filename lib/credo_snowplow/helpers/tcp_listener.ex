defmodule CredoSnowplow.Helpers.TcpListener do
  @moduledoc false

  # Compare known binds within one address family. A wildcard can conflict with
  # either of two distinct IPs, although those IPs do not conflict with each other.
  def key(port, options) when port in 1..65_535 and is_list(options) do
    with true <- Enum.all?(options, &known_option?/1),
         family = if(:inet6 in options, do: :inet6, else: :inet),
         [address] <- addresses(options),
         bind when not is_nil(bind) <- normalize(address, family) do
      {:tcp, port, family, bind}
    else
      _ -> nil
    end
  end

  def key(_, _), do: nil

  defp known_option?(option) when is_atom(option), do: true
  defp known_option?({key, value}) when key in [:reuseport, :reuseport_lb], do: value == false
  defp known_option?({key, _}) when key in [:fd, :netns], do: false
  defp known_option?({key, _}), do: is_atom(key)
  defp known_option?(_), do: false

  defp addresses(options) do
    case for({key, value} <- options, key in [:ip, :ifaddr], do: value) do
      [] -> [:any]
      addresses -> addresses
    end
  end

  defp normalize(:any, _), do: :any
  defp normalize(:loopback, :inet), do: [127, 0, 0, 1]
  defp normalize(:loopback, :inet6), do: [0, 0, 0, 0, 0, 0, 0, 1]

  defp normalize({:{}, _, parts}, family) do
    {size, range} = if family == :inet, do: {4, 0..255}, else: {8, 0..65_535}

    if length(parts) == size and Enum.all?(parts, &(&1 in range)) do
      if Enum.all?(parts, &(&1 == 0)), do: :any, else: parts
    end
  end

  defp normalize(_, _), do: nil
end
