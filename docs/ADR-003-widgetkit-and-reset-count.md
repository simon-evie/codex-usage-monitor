# ADR-003: Add read-only WidgetKit monitoring and reset-count display

**Status:** Accepted and implemented
**Decision owner:** Product Owner
**Date:** 2026-07-14

## Context

The existing product was a conventional macOS host application. The Product Owner approved macOS 14 or later, a medium single-account widget, a large multi-account widget, non-real-time refresh, and retention of the host app. The installed official Codex app-server schema also exposes an optional available rate-limit reset count.

## Decision

- Keep authentication, profile isolation, app-server processes, and refresh orchestration in the host app.
- Add a WidgetKit extension with two independently registered widgets: a configurable `.systemMedium` account widget and a static `.systemLarge` accounts overview.
- Let the medium widget select one account with an App Intent configuration. Expose visible account labels as primitive string options and resolve the selected label back to the snapshot account ID; this keeps the system configuration UI simple while preserving UUIDs inside the shared snapshot.
- Give the large overview its own widget kind and no account parameter. It always represents all published accounts and therefore must not open a single-account selector.
- Show up to four accounts in the large widget and use `+N more` for the remainder.
- Treat an unsigned, email-free `signInRequired` profile as an add-account placeholder rather than an account card. Exclude it from the account count and show one compact `+ Add Account` prompt below the configured account grid.
- Publish a minimal JSON envelope through a shared App Group. It contains display identity, plan, quota, reset time, reset availability count, freshness state, and recent daily token totals. It contains no tokens, session credentials, profile paths, or reset-credit identifiers.
- Register the `group.`-prefixed App Group in both targets' provisioning profiles (`REGISTER_APP_GROUPS = YES`) so macOS 15 can authorize the shared container, rather than relying on an entitlement added only at code-sign time.
- Request a timeline refresh after 30 minutes and reload timelines when the host publishes. Treat both as requests because WidgetKit owns actual scheduling.
- If no shared snapshot is available, request another timeline after one minute and record a non-sensitive diagnostic instead of silently treating every storage error as an account-free state.
- Keep both widgets action-free: expose no account switching, reset, refresh, `Link`, or custom `widgetURL` action. WidgetKit still opens the containing app when a person clicks a widget by default; this platform behavior is not treated as a product action or overridden with a misleading no-op interaction.
- Parse and display `rateLimitResetCredits.availableCount` as read-only. Never call `account/rateLimitResetCredit/consume`.

## Data semantics

- Missing, null, malformed, or negative reset availability is unavailable.
- An explicit zero means no resets are available.
- Quota values remain based on `100 - usedPercent`.
- Stale or failed source data remains visibly marked; the widget never invents availability.

## Consequences

- A signed development or distribution build must configure the same App Group for both targets.
- For `group.` identifiers on macOS 15 or later, the embedded provisioning profiles must also authorize that App Group. A team that cannot provision it may use Apple's macOS-only `<Developer team identifier>.<group name>` convention instead; do not hardcode a specific team ID.
- The medium and large widgets use new, distinct kinds. Existing widgets installed under an older combined kind must be removed and re-added after this split because WidgetKit persists the original kind, family, and configuration schema.
- The widget can remain visible when the host app is closed, but its data changes only after host publication or a WidgetKit timeline read.
- The host app remains necessary for account setup, sign-in, refresh, naming, and removal.
- Future engineers can replace the shared-file transport without changing the official account protocol layer.
