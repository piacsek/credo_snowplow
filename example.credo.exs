%{
  configs: [
    %{
      name: "default",
      plugins: [{CredoSnowplow.Plugin, []}],
      checks: %{
        extra: [
          # Opt-in policies. Uncomment only the tuples that fit your project.
          # Require a stable element order in PostgreSQL array_agg calls.
          # {CredoSnowplow.ArrayAggWithoutOrder, [files: %{included: ["lib/"]}]},
          # Flag PostgreSQL advisory locks that serialize work on one fixed key.
          # {CredoSnowplow.ConstantAdvisoryLock, [files: %{included: ["lib/"]}]},
          # Keep Mock and Mox modules out of deployed config. Also add "config/" to top-level files.included.
          # {CredoSnowplow.NoMocks, [files: %{included: ["config/"], excluded: ["config/dev.exs", "config/test.exs"]}]},
          # Ban Mock and :meck in tests. Exclude legacy files during migration.
          # {CredoSnowplow.NoNewMockImport, [files: %{included: ["test/"]}]},
          # Require deterministic factory values in test support.
          # {CredoSnowplow.NoRandomFactoryValues, [files: %{included: ["test/support/"]}]},
          # Scope to Oban Pro Smart conflict tests with finite uniqueness periods.
          # {CredoSnowplow.ObanUniqueConflictWithoutPinnedTime, [files: %{included: ["test/**/*.exs"]}]},
          # Require tie-breakers when Ecto queries sort by a date or timestamp.
          # {CredoSnowplow.OrderByWithoutTieBreaker, [files: %{included: ["lib/"]}]},
          # Discourage short refute literals that can match unrelated output.
          # {CredoSnowplow.RefuteShortLiteralMatch, [files: %{included: ["test/**/*.exs"]}]},

          # Opt-in checks that require project settings. Replace the example values first.
          # List schemas whose rows are shared across tests.
          # {CredoSnowplow.GetOrInsertSharedReferenceRow, [files: %{included: ["test/**/*.exs"]}, catalog_schemas: [Acme.Role]]},
          # Name your time-freezing helper or provide clock_mock.
          # {CredoSnowplow.MixedFrozenAndWallClock, [files: %{included: ["test/**/*.exs"]}, freeze_helper: :freeze_clock!]},
          # Provide the clock mock and all callbacks a complete stub must cover.
          # {CredoSnowplow.PartialClockStub, [files: %{included: ["test/**/*.exs"]}, clock_mock: Acme.Clock.Mock, clock_callbacks: [utc_now: 0, utc_today: 0]]},
          # Name the mock used to stub your clock.
          # {CredoSnowplow.PassthroughClockStub, [files: %{included: ["test/**/*.exs"]}, clock_mock: Acme.Clock.Mock]},

          # Baseline checks.
          {CredoSnowplow.AssertPatchAfterRenderPatch, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.CrossFileHardcodedUniqueValue, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.DdlInAsyncTest, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.DirectWallClockRead, [files: %{included: ["lib/", "test/support/"]}]},
          {CredoSnowplow.EmptyCaptureWithAsync, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.EmptyOrUnimplementedTest, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.EnvWriteWithoutRestore, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.FunWithFlagsWriteWithAsync, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.GlobalLoggerLevel, [files: %{included: ["lib/", "test/**/*.exs"]}]},
          {CredoSnowplow.GlobalStateWithAsync, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.HardcodedIdInsertInAsyncTest, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.LiveViewEndsWithPendingExpect, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.MixShellOutsideHelper, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.MockWithAsync, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.MoxWithoutVerification, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.NoBareTaskInLiveView, [files: %{included: ["lib/"]}]},
          {CredoSnowplow.NoBareTaskStart, [files: %{included: ["lib/"]}]},
          {CredoSnowplow.NoRawUnboxedRun, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.NoSleepInTests, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.OnExitDb, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.PutEnvWithAsync, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.RemOfUniqueInteger, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.SandboxModeInAsyncTest, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.SeedsInAsyncTest, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.ShortBarrierTimeout, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.StructTermSort, [files: %{included: ["lib/"]}]},
          {CredoSnowplow.UncheckedRenderAsync, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.UnseededRandomInTest, [files: %{included: ["test/**/*.exs"]}]}
        ]
      }
    }
  ]
}
