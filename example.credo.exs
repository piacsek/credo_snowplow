%{
  configs: [
    %{
      name: "default",
      plugins: [{CredoSnowplow.Plugin, []}],
      checks: %{
        extra: [
          {CredoSnowplow.ArrayAggWithoutOrder, [files: %{included: ["lib/"]}]},
          {CredoSnowplow.AssertPatchAfterRenderPatch, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.ConfirmFormWithoutBarrier, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.ConstantAdvisoryLock, [files: %{included: ["lib/"]}]},
          {CredoSnowplow.CrossFileHardcodedUniqueValue, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.DdlInAsyncTest, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.DirectWallClockRead, [files: %{included: ["lib/", "test/support/"]}]},
          {CredoSnowplow.EmptyCaptureWithAsync, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.EmptyOrUnimplementedTest, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.EnvWriteWithoutRestore, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.FunWithFlagsWriteWithAsync, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.GetOrInsertCatalogRow, false},
          {CredoSnowplow.GlobalLoggerLevel, [files: %{included: ["lib/", "test/**/*.exs"]}]},
          {CredoSnowplow.GlobalStateWithAsync, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.HardcodedIdInsertInAsyncTest, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.LiveViewEndsWithPendingExpect, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.MixShellOutsideHelper, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.MixedFrozenAndWallClock, false},
          {CredoSnowplow.MockWithAsync, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.MoxWithoutVerification, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.NoBareTaskInLiveView, [files: %{included: ["lib/"]}]},
          {CredoSnowplow.NoBareTaskStart, [files: %{included: ["lib/"]}]},
          {CredoSnowplow.NoMigrationTests, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.NoMocks, [files: %{included: ["config/"], excluded: ["config/dev.exs", "config/test.exs"]}]},
          {CredoSnowplow.NoNewMockImport, [files: %{included: ["test/"]}]},
          {CredoSnowplow.NoRandomFactoryValues, [files: %{included: ["test/support/"]}]},
          {CredoSnowplow.NoRawUnboxedRun, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.NoSleepInTests, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.ObanUniqueConflictWithoutPinnedTime, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.OnExitDb, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.OrderByWithoutTieBreaker, [files: %{included: ["lib/"]}]},
          {CredoSnowplow.PartialClockStub, false},
          {CredoSnowplow.PassthroughClockStub, false},
          {CredoSnowplow.PutEnvWithAsync, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.RefuteShortLiteralMatch, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.RemOfUniqueInteger, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.SandboxModeInAsyncTest, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.SeedsInAsyncTest, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.ShortBarrierTimeout, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.SkipTagRequiresTicket, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.StructTermSort, [files: %{included: ["lib/"]}]},
          {CredoSnowplow.UncheckedRenderAsync, [files: %{included: ["test/**/*.exs"]}]},
          {CredoSnowplow.UnseededRandomInTest, [files: %{included: ["test/**/*.exs"]}]}
        ]
      }
    }
  ]
}
