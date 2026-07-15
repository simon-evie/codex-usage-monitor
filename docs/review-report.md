# Review Report: Sprint 01 implementation

**Outcome:** Approved for QA
**Reviewed:** 2026-07-13
**Inputs:** Product boundary, ADR-001, Sprint 01, source, tests, and local file permissions

## Resolved findings

- **P1 — Concurrent operations:** Added an account-level operation registry. Login, refresh, rename, and removal are serialized per profile; conflicting UI actions are disabled.
- **P1 — Startup crash:** Removed `fatalError`. Storage or Codex discovery failure now appears in the UI, and Codex discovery includes `PATH`.
- **P2 — Hidden refresh failure:** Cached data remains visible, but the latest refresh failure is shown beside its last successful timestamp.
- **P2 — Undrained stderr:** The app-server stderr pipe is continuously drained without logging its contents.
- **P2 — Account-name claim:** Documentation now distinguishes the user-editable label from the email supplied by Codex.
- **P2 — Test gaps:** Added operation serialization and Codex PATH/missing-binary tests.

## Verification

- macOS 13 source type-check passed.
- Debug tests passed: 7 tests.
- Release build passed.
- Empty-profile handshake uses the installed Codex app-server without accessing a signed-in account.
- No credential-like values were found in source or documentation.
- No excluded Sprint 01 features were added.

## Remaining QA work

- Two saved authorized accounts were refreshed successfully after the concurrency changes.
- Re-login and removal menu actions were confirmed unavailable while the corresponding account was busy; destructive completion was not performed.
- Forced account-level refresh failure retained cached data and showed a clear stale state and failure reason.
- One account failure did not prevent the other account from refreshing.
- QA-001 was resolved and rechecked: the account-name field is replaced by read-only saved text while its account is busy.

## Residual risks

- Codex app-server behavior may evolve.
- A sign-in can remain active until its timeout if the user abandons browser authorization; conflicting operations are blocked during that interval.
- Authentication remains in Codex-managed `auth.json` files with private directory and file permissions rather than Keychain.
