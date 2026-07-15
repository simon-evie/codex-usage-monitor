# Project rules

## Product boundary

This project is a local macOS utility for reading one or more Codex accounts' usage status. The approved scope now includes a macOS 14+ host app and read-only WidgetKit presentation.

The medium widget shows one configurable account. The large widget shows up to four accounts and reports any additional count. Available reset credits may be displayed, but must never be consumed. Do not add account switching, reset-credit consumption, recommendations, usage prediction, notifications, third-party providers, or browser-cookie import without a new approved scope.

## Architecture

- Use one isolated Codex profile directory per account.
- Read identity and quota through the official local Codex app-server protocol.
- Treat `usedPercent` as used, and calculate remaining as `100 - usedPercent`.
- Never use historical session logs as current quota.
- Keep authentication data out of snapshots, UI, and logs.
- Give the Widget extension access only to sanitized snapshots in the shared App Group; authentication and app-server work stay in the host app.
- Treat missing reset-credit data as unavailable, not zero, and never call the reset-credit consume method.
- Never commit real account identifiers, authentication files, local profile data, provisioning profiles, private signing material, Apple team IDs, or screenshots containing personal data.
- Keep project documentation explicit that this is an unofficial project with no OpenAI affiliation or endorsement.
- Record important architecture changes before implementation.

## Quality

- Preserve account isolation: one account's failure must not block another.
- Mark stale and unavailable data; never invent `0%` or `100%`.
- Add tests for parsing, isolation, deletion, and status behavior.
- Run `swift test` before considering a change complete.
- Build the Xcode host scheme when changing WidgetKit, entitlements, embedding, or shared snapshot code.
