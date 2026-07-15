# Sprint 01: Multi-account quota foundation

**Status:** QA passed — ready for the next approved stage
**Approved outcome:** Safely retain one or more isolated Codex accounts and read trustworthy basic quota snapshots.

## Included

- Independent profiles and browser authorization through the local Codex app-server.
- Account email, user-editable label, plan, quota windows, remaining percentage, and reset time. Codex app-server does not currently provide the profile display name shown by the Codex App.
- Local snapshots with source, timestamp, stale state, and account-level errors.
- Minimal macOS validation UI.
- Account removal and credential cleanup.

## Excluded

- Widget, reset-credit count, account switching, recommendations, prediction, scheduled background refresh, notifications, history, cookie import, providers other than Codex, and distribution work.

## Verification evidence

- Swift target type-checks for macOS 13.
- Unit tests cover parsing, used-to-remaining conversion, invalid percentages, stale state, isolated profile deletion, and an empty-profile app-server handshake.
- Product Owner completed the interactive sign-in and usage verification on 2026-07-13.
- Browser authorization completed without manual device-code entry after the login-flow correction.
- Two-account refresh, cached failure presentation, and account-level failure isolation passed interactive QA on 2026-07-13.
- Account-name editing is replaced by read-only saved text while an account operation is active, then restored after completion.
