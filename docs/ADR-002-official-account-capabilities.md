# ADR-002: Adopt the complete official monitoring schema

**Status:** Accepted from Product Owner direction
**Decision owner:** Product Owner
**Date:** 2026-07-13

## Decision

Expand the product model from the basic Codex quota window to the complete monitoring-related fields emitted by the installed official app-server schema:

- all available rate-limit buckets and their official names;
- primary and secondary windows;
- credit balance and unlimited status;
- individual spend-control status;
- structured rate-limit reached reason;
- account usage summary and optional daily token buckets;
- rolling rate-limit updates while the host app is open.

Continue using isolated profiles for the already approved multi-account foundation. Do not add account switching, reset-credit display, or reset-credit consumption in this change.

## Compatibility policy

- Treat all added fields as optional because availability can vary by plan, backend, and Codex version.
- Preserve the last valid snapshot when a supplemental endpoint is unavailable.
- Decode Sprint 01 snapshots without migration failure.
- Ignore unknown official fields.
- Prefer the non-experimental generated schema, while recognizing that the app-server command itself is still labeled experimental.

## Product policy

Show the core remaining quota first. Put richer official details below it in plain language so a Product Owner does not need to understand protocol terms. Do not expose opaque identifiers unless they are the only available bucket label.

## Consequences

- The app becomes a fuller official Codex usage monitor without UI scraping.
- Some accounts may show fewer detail rows; absence is represented as unavailable, not zero.
- Persistent foreground app-server sessions are allowed for rolling updates and must remain isolated per account.
- Widget scheduling, account switching, and reset-credit behavior remain separate decisions.
