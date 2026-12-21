# BR04 Test Matrix

Deterministic BR04 tests live in registered units (54 BR04 tests): `Test.UniWamp.ServiceOwnership.pas`
(`TBR04IdentityTests` 14), `Test.UniWamp.ServiceLifecycle.pas` (`TBR04ShutdownTests` 21,
`TBR04GateTests` 4), `Test.UniWamp.ServiceReadiness.pas` (`TBR04ReadinessTests` 12),
`Test.UniWamp.MariaDbAuth.pas` (`TMariaDbAuthTests` 3, including the 2 preserved originals),
sharing `Test.UniWamp.BR04Support.pas`; registered in `src/tests/UniWampTests.dpr`. Combined
suite: 154 tests.
Status meanings: PASS = deterministic DUnitX assertion exists; PARTIAL = deterministic core
coverage plus an open native/UI qualification item; DEFERRED = requires a qualified native
Windows run and is recorded in `NATIVE-QUALIFICATION.md` (NQ-19 onward).

Classification of the 20 scenarios that were PARTIAL/DEFERRED before BR04-R1:
A = deterministic item completed in R1; B = deterministic + native qualification; C = UI /
interactive VCL; E = real defect fixed in R1.

| ID | Scenario | Covering test / qualification | Class | Status |
| --- | --- | --- | --- | --- |
| BR04-T01 | Correct owned process recognized | `TestIdentityRoundTripsThroughMarker`, `TestApacheForceTerminatesVerifiedOwnedProcess`, `TestVerifiedHandleTerminationRejectsIdentityRace` | — | PASS |
| BR04-T02 | Foreign executable rejected | `TestExecutablePathMismatchRejected`, `TestIdentityMismatchNeverTerminates`, `TestNormalizedExecutablePathComparison` | — | PASS |
| BR04-T03 | Same filename different path rejected | `TestExecutablePathMismatchRejected`, `TestNormalizedExecutablePathComparison` | — | PASS |
| BR04-T04 | Different installation root rejected | `TestMarkerRoleAndRootBoundToService` | — | PASS |
| BR04-T05 | PID reuse rejected | `TestPidReuseRejectedByCreationTime`, `TestIdentityChangedBeforeForceNeverTerminates`, `TestCreationTimePreserves64BitPrecision` | — | PASS |
| BR04-T06 | Creation timestamp mismatch rejected | `TestPidReuseRejectedByCreationTime`, `TestCreationTimePreserves64BitPrecision`, `TestIdentityChangedBeforeForceNeverTerminates` | — | PASS |
| BR04-T07 | Already exited process handled | `TestAlreadyStoppedIsSuccess`, `TestMissingProcessReportsNotFound` | — | PASS |
| BR04-T08 | Inaccessible process fails safely | `TestInaccessibleIdentityReported` | — | PASS |
| BR04-T09 | Stale runtime identity rejected | `TestStaleAndMalformedMarkersRejected`, `TestStaleMarkerDoesNotAuthorizeForeignProcess` | — | PASS |
| BR04-T10 | Ambiguous process remains untouched | `TestIdentityMismatchNeverTerminates`, `TestStaleMarkerDoesNotAuthorizeForeignProcess`, `TestSupervisorRejectsMissingOrUnverifiedIdentity` | — | PASS |
| BR04-T11 | Graceful shutdown successful | `TestGracefulHelperStopsOwnedProcess` | — | PASS |
| BR04-T12 | Already stopped Apache | `TestAlreadyStoppedIsSuccess`; stale-marker refusal in `ApacheManager.Stop` fixed (code review), live NQ-19 | E | PASS |
| BR04-T13 | Graceful helper failure | `TestHelperMissingIsLaunchFailure`, `TestHelperLaunchFailureIsReported`, `TestHelperNonzeroCleanPolicyDoesNotForce` | — | PASS |
| BR04-T14 | Graceful shutdown timeout | `TestHelperTimeoutIsBoundedAndTerminated`, `TestHelperTimeoutKillFailureRetainsHelper` | — | PASS |
| BR04-T15 | Foreign listener remains untouched | `TestForeignListenerRejected`, `TestHttpReadinessRequiresOwnedPort`; live manager stop against foreign listener and busy-port message: NQ-19 | B, E | PARTIAL |
| BR04-T16 | Port reacquired after original exit | NQ-19 | B | DEFERRED |
| BR04-T17 | PID reused during shutdown | `TestIdentityChangedBeforeForceNeverTerminates`, `TestPidReuseRejectedByCreationTime`, `TestVerifiedHandleTerminationRejectsIdentityRace` | — | PASS |
| BR04-T18 | Verified owned fallback termination | `TestApacheForceTerminatesVerifiedOwnedProcess`, `TestVerifiedHandleTerminationRejectsIdentityRace`, `TestApacheRequestAllowsForceMariaDbDoesNot` | — | PASS |
| BR04-T19 | Unknown descendant remains untouched | NQ-19 | B | DEFERRED |
| BR04-T20 | Shutdown cleanup failure | `TestForcedTerminationFailureReported`, `TestHelperTimeoutKillFailureRetainsHelper`, `TestCredentialCleanupFailureIsObservable`; injected cleanup-failure native run NQ-19/NQ-22 | B, E | PARTIAL |
| BR04-T21 | Authenticated shutdown success | `TestArgumentsKeepDefaultsFileFirstAndNoSecretsInDetail` (`--defaults-extra-file` first, `--user=root`), `TestCreateMariaDbDefaultsExtraFile_WritesPasswordAndDeletesCleanly`, `TestAuthFailureClassifier`; live instance NQ-21 | A, E | PASS |
| BR04-T22 | Password absent from arguments | `TestArgumentsKeepDefaultsFileFirstAndNoSecretsInDetail` | — | PASS |
| BR04-T23 | Password absent from diagnostics | `TestArgumentsKeepDefaultsFileFirstAndNoSecretsInDetail` | — | PASS |
| BR04-T24 | Protected option-file usage | `TestCreateMariaDbDefaultsExtraFile_WritesPasswordAndDeletesCleanly`, `TestArgumentsKeepDefaultsFileFirstAndNoSecretsInDetail` | — | PASS |
| BR04-T25 | Credential unavailable | `TShutdownOutcome.shCredentialUnavailable` source path; undecryptable-store native run NQ-21 | B | PARTIAL |
| BR04-T26 | Credential undecryptable | BR03 determinism plus NQ-21 | B | PARTIAL |
| BR04-T27 | Authentication failure | `TestMariaDbAuthFailureNeverForces`, `TestAuthFailureClassifier` | — | PASS |
| BR04-T28 | Administrative helper missing | `TestHelperMissingIsLaunchFailure` | — | PASS |
| BR04-T29 | Helper launch failure | `TestHelperLaunchFailureIsReported` | — | PASS |
| BR04-T30 | Helper nonzero exit | `TestHelperNonzeroCleanPolicyDoesNotForce`, `TestServerExitDespiteHelperFailureReportsGraceful` | — | PASS |
| BR04-T31 | Helper timeout | `TestHelperTimeoutIsBoundedAndTerminated`, `TestHelperTimeoutKillFailureRetainsHelper` | — | PASS |
| BR04-T32 | Helper succeeds but server remains alive | `TestMariaDbForcedTerminationDeniedWithoutAuthorization` (server alive denied); live MariaDB instance NQ-21 | B | PARTIAL |
| BR04-T33 | Server exits despite helper failure | `TestServerExitDespiteHelperFailureReportsGraceful` | — | PASS |
| BR04-T34 | Foreign database instance preserved | `TestMariaDbForcedTerminationDeniedWithoutAuthorization`, `TestForeignListenerRejected`; live foreign instance NQ-21 | B | PARTIAL |
| BR04-T35 | Option-file lifetime and cleanup | `TestCredentialFileDeletedAfterHelperExit`, `TestCredentialFileRetainedWhileHelperActiveThenRemovedOnLateExit`, `TestCredentialCleanupFailureIsObservable`, `TestFailureDetailPreservesOriginalOutcomeAndCleanupError`, `TestCleanupStaleMariaDbCredentialFiles`; live helper-exit lifetime NQ-21 | A, E | PASS |
| BR04-T36 | Forced database termination denied without authorization | `TestMariaDbForcedTerminationDeniedWithoutAuthorization`, `TestMariaDbAuthFailureNeverForces`, `TestApacheRequestAllowsForceMariaDbDoesNot` | — | PASS |
| BR04-T37 | Apache process alive but HTTP unavailable | `TestHttpReadinessRequiresOwnedPort`, `TestReadinessWaitIsBounded`, `TestAliveProcessWithoutListenerNotReady`, `TestTcpListenerAloneDoesNotEstablishReadiness`; live process NQ-20 | B | PARTIAL |
| BR04-T38 | Foreign HTTP listener rejected | `TestForeignListenerRejected`, `TestHttpReadinessRequiresOwnedPort` | — | PASS |
| BR04-T39 | Valid HTTP readiness | `TestHttpReadinessRequiresOwnedPort` | — | PASS |
| BR04-T40 | HTTPS readiness where configured | `TestHttpsReadinessVerified`, `TestHttpsRejectionBlocksOnlyWhenHttpsConfigured` | — | PASS |
| BR04-T41 | Database port open but protocol invalid | `TestDatabaseProtocolReadiness`, `TestTcpListenerAloneDoesNotEstablishReadiness` | — | PASS |
| BR04-T42 | Valid database response | `TestDatabaseProtocolReadiness` | — | PASS |
| BR04-T43 | Authentication failure distinguished | `TestDatabaseProtocolReadiness`, `TestAuthFailureClassifier` | — | PASS |
| BR04-T44 | Process exits during startup | `TestReadinessWaitStopsOnProcessDeath`, `TestLegacyWaitStopsOnProcessDeath` | E | PASS |
| BR04-T45 | Startup timeout | `TestReadinessWaitIsBounded` | E | PASS |
| BR04-T46 | Startup cancellation | `TestReadinessWaitHonorsCancellation` | — | PASS |
| BR04-T47 | Duplicate start prevented | `TestOverlappingOperationsRejected`; UI duplicate-click NQ-23 | C | PARTIAL |
| BR04-T48 | Duplicate stop handled | `TestAlreadyStoppedIsSuccess`, `TestOverlappingOperationsRejected`; UI duplicate-click NQ-23 | C, E | PARTIAL |
| BR04-T49 | Concurrent start/stop serialized | `TestOverlappingOperationsRejected`, `TestWrongRoleCannotReleaseGate`, `TestExceptionSafeReleaseAllowsNextOperation` | — | PASS |
| BR04-T50 | Partial startup failure recovery | Marker-write-failure cleanup fixed in Apache/MariaDB startup waits; live startup failure NQ-22 | B, E | PARTIAL |
| BR04-T51 | Start All ordering | UI background orchestration; NQ-23 | C | DEFERRED |
| BR04-T52 | Stop All ordering | UI background orchestration; NQ-23 | C | DEFERRED |
| BR04-T53 | Application close during operation | ShutdownProgressForm worker/close guard code; NQ-23 | C | DEFERRED |
| BR04-T54 | Primary and cleanup errors preserved | `TestFailureDetailPreservesOriginalOutcomeAndCleanupError`; forced native failure NQ-22 | A | PASS |
| BR04-T55 | Process handles released | `TestVerifiedHandleTerminationRejectsIdentityRace`, `finally CloseHandle` paths in ServiceLifecycle; leak-stress native run NQ-22 | B, E | PARTIAL |
| BR04-T56 | No callback after owner destruction | `RemoveQueuedEvents`/worker wait on destruction; NQ-23 | C | DEFERRED |

Totals: **39 PASS, 11 PARTIAL, 6 DEFERRED** (56 scenarios mapped; previously 36/14/6).
Every PARTIAL/DEFERRED scenario maps to NQ-19..NQ-23 (and the NQ-24 addition).
