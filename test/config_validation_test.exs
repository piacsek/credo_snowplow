defmodule CredoSnowplow.ConfigValidationTest do
  use ExUnit.Case, async: true

  alias CredoSnowplow.DirectWallClockRead
  alias CredoSnowplow.ExMachinaAndEctoFixedSequenceValue
  alias CredoSnowplow.ExMachinaAndEctoUniqueValueCollision
  alias CredoSnowplow.GetOrInsertSharedReferenceRow
  alias CredoSnowplow.MixedFrozenAndWallClock
  alias CredoSnowplow.NoRawUnboxedRun
  alias CredoSnowplow.PartialClockStub
  alias CredoSnowplow.PassthroughClockStub
  alias CredoSnowplow.SandboxModeInAsyncTest
  alias CredoSnowplow.SeedsInAsyncTest

  @moduletag :tmp_dir

  test "insert checks require explicit fields even without the plugin", %{tmp_dir: dir} do
    for plugins <- [[], [{CredoSnowplow.Plugin, []}]] do
      {output, status} =
        credo(dir, [{ExMachinaAndEctoFixedSequenceValue, []}, {ExMachinaAndEctoUniqueValueCollision, []}], plugins)

      assert status != 0
      assert output =~ "sequence_fields"
      assert output =~ "unique_fields"
      assert output =~ "param_map_fields"
    end
  end

  test "insert checks reject malformed field lists", %{tmp_dir: dir} do
    {output, status} =
      credo(dir, [
        {ExMachinaAndEctoFixedSequenceValue, [sequence_fields: %{"user" => []}]},
        {ExMachinaAndEctoUniqueValueCollision, [unique_fields: %{"user" => ["email"]}, param_map_fields: [" "]]}
      ])

    assert status != 0
    for key <- ~w(sequence_fields unique_fields param_map_fields), do: assert(output =~ key)
  end

  test "fails before scanning and reports all missing arguments once, even without matching files", %{tmp_dir: dir} do
    {output, status} =
      credo(dir, [
        {GetOrInsertSharedReferenceRow, [files: %{included: ["unmatched/"]}]},
        {PartialClockStub, [clock_callbacks: [instant: 0]]},
        {MixedFrozenAndWallClock, []},
        {PassthroughClockStub, [clock_mock: "Acme.Clock.Mock"]}
      ])

    assert status != 0
    assert output =~ "catalog_schemas: [Acme.Role]"
    assert output =~ "clock_mock: Acme.Clock.Mock"
    assert output =~ "freeze_helper: :freeze_clock!"

    for check <- [
          GetOrInsertSharedReferenceRow,
          PartialClockStub,
          MixedFrozenAndWallClock,
          PassthroughClockStub
        ] do
      assert length(String.split(output, inspect(check))) == 2, output
    end

    refute output =~ "Checking"
    refute output =~ "stacktrace"
  end

  test "rejects malformed or empty required values", %{tmp_dir: dir} do
    for schemas <- [[], Acme.Role, [Acme.Role, nil], [:role], [:"Elixir.Bad."]] do
      {output, status} =
        credo(dir, [
          {GetOrInsertSharedReferenceRow, [catalog_schemas: schemas]},
          {PartialClockStub, [clock_mock: :mock]},
          {MixedFrozenAndWallClock, [freeze_helper: Acme.Clock]}
        ])

      assert status != 0
      assert output =~ "catalog_schemas"
      assert output =~ "clock_mock"
      assert output =~ "freeze_helper"
    end
  end

  test "rejects missing and malformed clock callback specifications", %{tmp_dir: dir} do
    {output, status} =
      credo(dir, [
        {PartialClockStub, [clock_mock: Acme.Mock]},
        {MixedFrozenAndWallClock, [clock_mock: Acme.Mock, clock_callbacks: [instant: -1]]},
        {PassthroughClockStub, [clock_mock: Acme.Mock, clock_callbacks: [:utc_today]]}
      ])

    assert status != 0
    assert output =~ "PartialClockStub requires clock_callbacks"
    assert output =~ "MixedFrozenAndWallClock requires clock_callbacks"
    assert output =~ "PassthroughClockStub requires clock_callbacks"
  end

  test "rejects partial or malformed optional helper pairs", %{tmp_dir: dir} do
    {output, status} =
      credo(dir, [
        {SeedsInAsyncTest, [seeds_module: Acme.Seeds]},
        {NoRawUnboxedRun, [commit_helpers: [:save!]]},
        {SandboxModeInAsyncTest, [commit_helper_module: Acme.DB, commit_helpers: [:save!, nil]]}
      ])

    assert status != 0
    assert output =~ "SeedsInAsyncTest requires seed_function"
    assert output =~ "NoRawUnboxedRun requires commit_helper_module"
    assert output =~ "SandboxModeInAsyncTest requires commit_helpers"
  end

  test "rejects invalid thresholds and field patterns before scanning", %{tmp_dir: dir} do
    {output, status} =
      credo(dir, [
        {CredoSnowplow.ShortBarrierTimeout, [min_timeout: 0]},
        {CredoSnowplow.RefuteShortLiteralMatch,
         [max_digits: -1, max_word_length: 1.5, max_hex_length: nil, max_id_length: "5"]},
        {CredoSnowplow.OrderByWithoutTieBreaker, [date_field_pattern: :timestamp]},
        {CredoSnowplow.StructTermSort, [date_field_pattern: "date"]}
      ])

    assert status != 0

    for key <- ~w(min_timeout max_digits max_word_length max_hex_length max_id_length) do
      assert output =~ "#{key} (a positive integer)"
    end

    assert output =~ "OrderByWithoutTieBreaker requires date_field_pattern"
    assert output =~ "StructTermSort requires date_field_pattern"
    refute output =~ "Checking"
  end

  test "accepts optional thresholds and field regexes", %{tmp_dir: dir} do
    {output, status} =
      credo(dir, [
        {CredoSnowplow.ShortBarrierTimeout, [min_timeout: 1]},
        {CredoSnowplow.RefuteShortLiteralMatch, [max_word_length: 2]},
        {CredoSnowplow.OrderByWithoutTieBreaker, [date_field_pattern: ~r/deadline$/]},
        {CredoSnowplow.StructTermSort, []}
      ])

    assert status == 0, output
  end

  test "rejects an empty list of custom wrappers", %{tmp_dir: dir} do
    {output, status} = credo(dir, [{NoRawUnboxedRun, [commit_helper_module: Acme.DB, commit_helpers: []]}])
    assert status != 0
    assert output =~ "commit_helpers: [:committed]"
  end

  test "allows unloaded modules and omitted optional settings, and skips disabled checks", %{tmp_dir: dir} do
    {output, status} =
      credo(dir, [
        {GetOrInsertSharedReferenceRow, [catalog_schemas: [Acme.Role]]},
        {PartialClockStub, [clock_mock: Acme.TestOnly.Mock, clock_callbacks: [utc_now: 0]]},
        {PassthroughClockStub, false},
        {NoRawUnboxedRun, [commit_helper_module: Acme.DB, commit_helpers: [:save!]]},
        {SandboxModeInAsyncTest, []},
        {SeedsInAsyncTest, [seeds_module: Acme.Seeds, seed_function: :seed!]},
        {MixedFrozenAndWallClock, [freeze_helper: :freeze_clock!]}
      ])

    assert status == 0, output
  end

  test "uses different direct-read scopes and excludes the real clock", %{tmp_dir: dir} do
    for path <- ["lib/real.ex", "lib/app.ex", "test/support/factory.ex"] do
      filename = Path.join(dir, path)
      File.mkdir_p!(Path.dirname(filename))
      File.write!(filename, "DateTime.utc_now()")
    end

    {output, status} =
      credo(dir, [
        {DirectWallClockRead, [clock_module: Acme.Time, files: %{included: ["lib/"], excluded: ["lib/real.ex"]}]},
        {DirectWallClockRead, [clock_module: Acme.Fake, files: %{included: ["test/support/"]}]}
      ])

    assert status != 0
    assert output =~ "Acme.Time"
    assert output =~ "Acme.Fake"
    assert output =~ "factory.ex"
    assert output =~ "app.ex"
    refute output =~ "real.ex"
  end

  test "valid configuration still runs generic detection", %{tmp_dir: dir} do
    File.mkdir_p!(Path.join(dir, "test"))
    File.write!(Path.join(dir, "test/sample_test.exs"), "Sandbox.unboxed_run(Repo, fn -> :ok end)")
    {output, status} = credo(dir, [{NoRawUnboxedRun, []}])
    assert status != 0
    assert output =~ "sample_test.exs"
  end

  test "existing check tuples still fail on invalid options without the plugin", %{tmp_dir: dir} do
    {output, status} = credo(dir, [{PartialClockStub, []}], [])
    assert status != 0
    assert output =~ "clock_mock"
    refute output =~ "ArgumentError"
  end

  test "scans standalone HEEx once within both file scopes", %{tmp_dir: dir} do
    for path <- ~w(lib/calendar.html.heex lib/skip.heex lib/global.heex test/outside.heex) do
      file = Path.join(dir, path)
      File.mkdir_p!(Path.dirname(file))

      File.write!(file, """
      <time datetime={DateTime.to_iso8601(DateTime.utc_now())}>
        <%= Date.to_iso8601(Date.utc_today()) %>
      </time>
      """)
    end

    checks = [
      {DirectWallClockRead, [clock_module: Acme.Clock, files: %{included: ["lib/"], excluded: ["lib/skip.heex"]}]}
    ]

    files = %{included: ["**/*.heex", "lib/*.heex"], excluded: [~r/global/]}
    {output, status} = credo(dir, checks, [{CredoSnowplow.Plugin, []}], files)
    assert status != 0
    assert output =~ "calendar.html.heex:1", output
    assert output =~ "calendar.html.heex:2"
    assert length(String.split(output, "Acme.Clock")) == 3
    refute output =~ "skip.heex"
    refute output =~ "global.heex"
    refute output =~ "outside.heex"
  end

  defp credo(dir, checks, plugins \\ [{CredoSnowplow.Plugin, []}], files \\ %{}) do
    config = %{configs: [%{name: "default", files: files, plugins: plugins, checks: %{enabled: checks}}]}
    File.write!(Path.join(dir, ".credo.exs"), inspect(config))

    paths = Path.wildcard(Path.join(Mix.Project.build_path(), "lib/*/ebin"))
    args = Enum.flat_map(paths, &["-pa", &1]) ++ ["-e", "Credo.CLI.main([])"]
    System.cmd("elixir", args, cd: dir, stderr_to_stdout: true, env: [{"ERL_FLAGS", "+S 2:2"}])
  end
end
