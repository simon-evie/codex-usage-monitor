# Sprint 02: Complete official usage details

**Status:** Implemented and verified
**Approved outcome:** Show all useful monitoring information officially exposed for each signed-in Codex account, except reset credits and account switching.

## Included

- All official rate-limit buckets, names, windows, and reached reasons.
- Credit balance and unlimited state.
- Individual spend-control usage, remaining percentage, and reset time.
- Lifetime and daily token usage statistics, streaks, peak day, and longest turn when supplied.
- Rolling foreground rate-limit updates.
- Backward-compatible decoding of Sprint 01 snapshots.
- Product Owner-readable presentation and partial-availability states.

## Excluded

- New multi-account switching behavior.
- Reset-credit count, details, or consumption.
- Workspace messages, add-credit email actions, predictions, notifications, WidgetKit, publishing, and third-party providers.

## Acceptance checks

- Existing saved accounts and snapshots still load.
- Multiple official buckets are retained instead of selecting only `codex`.
- Missing optional fields do not fail the core quota refresh.
- Supplemental usage failure does not hide a valid quota snapshot.
- Rolling updates cannot cross account boundaries.
- The interface keeps remaining quota visually primary and richer details understandable.
- Unit tests and two-account interactive QA pass.

## Verification evidence

- Two existing Plus accounts refreshed successfully through the official app-server.
- Both accounts returned independent lifetime totals, daily token buckets, peak daily usage, and streak data.
- The interface showed the official Codex bucket, weekly remaining quota, reset time, credit state, and collapsible usage statistics.
- Recent daily tokens are presented as a compact curve for up to the latest 30 reported days instead of a vertical row list.
- Existing Sprint 01 snapshots loaded before the first enriched refresh.
- Ten automated tests passed, including complete-field parsing, old-snapshot decoding, sparse rolling-update merging, and account isolation.
- The installed accounts did not currently return spend-control or reached-reason values; those optional branches were verified with official-schema fixtures.
- No reset-credit data or account-switching behavior was exposed.
