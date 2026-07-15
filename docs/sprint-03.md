# Sprint 03: Native macOS widgets

**Status:** Implemented and build-verified
**Approved outcome:** Deliver native macOS 14+ widgets while preserving the existing host app and showing reset availability without reset controls.

## Included

- Xcode host application and WidgetKit extension targets.
- Shared App Group configuration and sanitized atomic snapshot storage.
- Configurable medium widget for one account.
- Large widget showing up to four accounts plus an additional-account count.
- Remaining quota ring, reset time, available reset count, recent-token sparkline, and freshness state.
- Read-only parsing and presentation of the official optional reset-credit count.
- Host-triggered widget timeline reloads and a 30-minute requested timeline policy.

## Excluded

- Consuming or purchasing resets.
- Account switching.
- Authentication or app-server access from the extension.
- Real-time update guarantees, notifications, predictions, third-party providers, and publishing.

## Acceptance checks

- Both targets require macOS 14 or later.
- The extension reads only the App Group snapshot.
- Missing reset information is shown as unavailable; zero is shown as none available.
- The medium configuration falls back safely if its selected account is removed.
- The large layout is bounded at four accounts.
- The host app remains usable independently of widget publication failure.
- The built host app embeds and validates `CodexUsageWidgets.appex`.
- Unit tests and the unsigned Xcode host-scheme build pass.

## Signing handoff

Set a development team for both targets in Xcode. Register and enable `group.local.projectos.codex-usage-monitor` for both bundle identifiers, or replace `APP_GROUP_IDENTIFIER` in `Config/Shared.xcconfig` with an App Group owned by the signing team. The value must remain identical in both entitlements and Info plists.
