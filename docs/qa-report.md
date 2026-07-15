# QA Report: Sprint 01

**Outcome:** Passed
**Tested:** 2026-07-13
**Environment:** macOS host validation app, two authorized Plus accounts, local Codex app-server

## Passed

- The app loaded two saved accounts and showed full editable labels, account email, plan, weekly remaining percentage, reset time, source, timestamp, and current state.
- Refresh all placed both accounts in Updating and disabled both account menus.
- A single-account refresh disabled only that account menu; the other account remained available and retained its own state.
- Both real accounts completed refresh independently and returned to Current with updated timestamps.
- A controlled account-level failure retained the last successful quota snapshot, changed the account to Stale, and displayed the failure reason beside the last successful timestamp.
- While one account failed with `Timed out while initialize`, the other account continued refreshing and returned to Current.
- The temporary failure configuration was rolled back. The normal two-account configuration reopened with both accounts Current.
- The account menu exposes Refresh, Sign in again, and Remove account. No account-switching feature was present.
- Automated regression completed after interactive QA: 7 tests passed.

## Resolved defect

### QA-001 — Account label remained editable while the account was busy

**Priority:** P2
**Area:** Operation conflict handling

During both all-account and single-account refresh, the account action menu was disabled but the account-name text field remained editable and settable. Submitting a rename during the refresh could race with operation completion and produce confusing local-label behavior.

**Expected:** Disable the account-name field while its account is busy, or visibly reject and restore the unsaved value.
**Prior actual:** The field remained editable while the account status was Updating.

**Resolution:** While an account is busy, the editable field is replaced with the saved account name as read-only text. When the operation completes, the editable field returns. Interactive accessibility QA confirmed that no editable account-name control exists during Updating and that both fields return after the accounts become Current.

## Not destructively exercised

- Account removal was not completed because it would delete the local profile and credentials. Its menu entry was confirmed disabled during an active account operation.
- Re-login was not completed because the two existing browser-authorized accounts already passed manual login verification. Its menu entry was confirmed disabled during an active account operation.

## Exit decision

Sprint 01 passed QA. QA-001 was fixed and rechecked against two real accounts. Seven automated tests passed after the change. No data-loss, credential, quota-parsing, or cross-account isolation defect was observed.
