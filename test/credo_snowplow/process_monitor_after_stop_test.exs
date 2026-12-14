defmodule CredoSnowplow.ProcessMonitorAfterStopTest do
  use Credo.Test.Case, async: true
  alias CredoSnowplow.Helpers.RequiredParams
  alias CredoSnowplow.ProcessMonitorAfterStop

  @stop "send(pid, :stop)"
  @monitor "ref = Process.monitor(pid)"
  @down "assert_receive {:DOWN, ^ref, :process, ^pid, :normal}, 1_000"

  test "reports a monitor installed after a configured request" do
    assert [issue] = check([@stop, @monitor, @down])
    assert issue.line_no == 2
    assert issue.message =~ ":noproc"
  end

  test "recognizes a literal shutdown reason and alias" do
    assert [_] =
             check([
               "alias Process, as: P",
               @stop,
               "ref = P.monitor(pid)",
               String.replace(@down, ":normal", "{:shutdown, :requested}")
             ])
  end

  test "ignores early monitors, different requests, references and workers" do
    for lines <- [
          [@monitor, @stop, @down],
          ["send(pid, :ping)", @monitor, @down],
          ["send(other, :stop)", @monitor, @down],
          [@stop, @monitor, String.replace(@down, "^ref", "^other")],
          [@stop, @monitor, String.replace(@down, "^pid", "^other")],
          [@stop, @monitor, String.replace(@down, "^ref", "ref")],
          [@stop, @monitor, "wait()", @down]
        ],
        do: assert([] == check(lines))
  end

  test "allows assertions accepting an already absent process" do
    for reason <- [":noproc", "_", "reason"] do
      assert [] == check([@stop, @monitor, String.replace(@down, ":normal", reason)])
    end

    guarded = "assert_receive {:DOWN, ^ref, :process, ^pid, reason} when reason in [:normal, :noproc]"
    assert [] == check([@stop, @monitor, guarded])
  end

  test "requires the project to name stop messages" do
    for options <- [[], [stop_messages: []], [stop_messages: ["stop"]]],
        do: assert([_] = RequiredParams.errors({ProcessMonitorAfterStop, options}))
  end

  defp check(lines),
    do: lines |> Enum.join("\n") |> to_source_file() |> run_check(ProcessMonitorAfterStop, stop_messages: [:stop])
end
