defmodule CredoSnowplow.NoRandomFactoryValuesTest do
  use Credo.Test.Case

  alias CredoSnowplow.NoRandomFactoryValues

  test "reports Enum.random in a factory default" do
    assert [issue] =
             """
             defmodule MyApp.Factory do
               def account_factory do
                 %Account{plan: Enum.random(["free", "paid"])}
               end
             end
             """
             |> to_source_file()
             |> run_check(NoRandomFactoryValues)

    assert issue.check == NoRandomFactoryValues
    assert issue.category == :warning
    assert issue.line_no == 3
    assert issue.trigger == "Enum.random"

    assert issue.message ==
             "Enum.random in a factory or test support module. Use a fixed default or a deterministic sequence."
  end

  test "reports :rand.uniform" do
    assert [issue] =
             """
             defmodule MyApp.Factory do
               def comment_factory do
                 %Comment{likes: :rand.uniform(10)}
               end
             end
             """
             |> to_source_file()
             |> run_check(NoRandomFactoryValues)

    assert issue.trigger == ":rand.uniform"
  end

  test "reports the piped form of Enum.take_random" do
    assert [issue] =
             """
             defmodule MyApp.Factory do
               def post_factory do
                 %Post{tags: ~w(news tech) |> Enum.take_random(1)}
               end
             end
             """
             |> to_source_file()
             |> run_check(NoRandomFactoryValues)

    assert issue.trigger == "Enum.take_random"
  end

  test "reports Enum.shuffle and :rand.uniform_real" do
    issues =
      """
      defmodule MyApp.Factory do
        def a_factory, do: %A{list: Enum.shuffle([1, 2])}
        def b_factory, do: %B{ratio: :rand.uniform_real()}
      end
      """
      |> to_source_file()
      |> run_check(NoRandomFactoryValues)

    assert [first, second] = Enum.sort_by(issues, & &1.line_no)
    assert first.trigger == "Enum.shuffle"
    assert second.trigger == ":rand.uniform_real"
  end

  test "does not report fixed defaults or sequences" do
    """
    defmodule MyApp.Factory do
      def account_factory do
        %Account{
          plan: "free",
          phone: sequence(:phone, &"+1555000\#{String.pad_leading(to_string(&1), 4, "0")}"),
          id: System.unique_integer([:positive])
        }
      end
    end
    """
    |> to_source_file()
    |> run_check(NoRandomFactoryValues)
    |> refute_issues()
  end
end
