defmodule CredoSnowplow.Helpers.RandomCallTest do
  use ExUnit.Case, async: true

  alias CredoSnowplow.Helpers.RandomCall

  describe "trigger/1" do
    test "names Enum.random" do
      assert RandomCall.trigger(ast("Enum.random(list)")) == {:ok, "Enum.random"}
    end

    test "names Enum.shuffle" do
      assert RandomCall.trigger(ast("Enum.shuffle(list)")) == {:ok, "Enum.shuffle"}
    end

    test "names Enum.take_random" do
      assert RandomCall.trigger(ast("Enum.take_random(list, 2)")) == {:ok, "Enum.take_random"}
    end

    test "names :rand.uniform" do
      assert RandomCall.trigger(ast(":rand.uniform(10)")) == {:ok, ":rand.uniform"}
    end

    test "names :rand.uniform_real" do
      assert RandomCall.trigger(ast(":rand.uniform_real()")) == {:ok, ":rand.uniform_real"}
    end

    test "ignores a deterministic Enum call" do
      assert RandomCall.trigger(ast("Enum.sort(list)")) == :error
    end
  end

  describe "seeds?/1" do
    test "is true for :rand.seed with an algorithm and a seed" do
      assert RandomCall.seeds?(ast(":rand.seed(:exsss, {1, 2, 3})"))
    end

    test "is false for :rand.seed with only an algorithm" do
      refute RandomCall.seeds?(ast(":rand.seed(:exsss)"))
    end
  end

  defp ast(source) do
    Code.string_to_quoted!(source)
  end
end
