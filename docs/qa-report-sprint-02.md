# QA Report: Sprint 02

**Outcome:** Passed
**Tested:** 2026-07-13
**Environment:** macOS host validation app, two authorized Plus accounts, bundled official Codex app-server

## Passed

- Both saved accounts loaded enriched snapshots without changing authentication or labels.
- Refresh all placed both accounts in Updating, removed name editing, and disabled conflicting menus.
- Both accounts returned to Current with independent timestamps and quota percentages.
- The official account usage endpoint returned lifetime tokens, peak daily tokens, streak values, longest-turn data when available, and daily token buckets.
- Usage statistics use a 150-point-high curve for up to the latest 30 reported days, with compact date and Token axes plus the full stored row count.
- Curves with 23 and 30 plotted days were visually checked against the two real accounts; both remained readable without expanding into a long row list.
- Official bucket ID `codex` is presented as “Codex”.
- Credit state is shown in plain language; the tested accounts correctly showed “No credits available”.
- Sprint 01 snapshots decode without the new optional fields.
- Sparse rolling updates preserve account usage and untouched bucket values in automated coverage.
- Ten automated tests passed.

## Optional fields not present in live accounts

- Individual spend-control status.
- Structured reached-limit reason.
- Additional named rate-limit buckets.

These paths were verified with payloads shaped from the installed official non-experimental Schema. Missing values remain absent rather than being shown as zero.

## Residual risk

A natural `account/rateLimits/updated` backend event was not forced during the short interactive session because doing so would require consuming account usage. The foreground listener, sparse merge behavior, and account targeting are covered by implementation and automated tests.

## Scope confirmation

Reset-credit count/details/consumption and new account-switching behavior remain excluded. Workspace messages and add-credit email actions were not integrated.
