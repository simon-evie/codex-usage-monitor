# Codex Usage Monitor

Codex Usage Monitor is an open-source macOS app and WidgetKit extension for viewing quota and usage information for one or more Codex accounts. It uses each account's local Codex profile and the Codex `app-server`; it does not switch accounts or consume rate-limit reset credits.

> [!IMPORTANT]
> Codex Usage Monitor is an independent, unofficial community project. It is not affiliated with, endorsed by, or sponsored by OpenAI. Codex and OpenAI are trademarks of their respective owners.

## Features

- Keep one isolated local Codex profile per account.
- Sign in through Codex's browser authorization flow.
- Read account identity, plan, official rate-limit windows, and remaining quota.
- Display available rate-limit reset credits without offering a reset action.
- Display official usage statistics and a compact recent daily-token curve when available.
- Show current, stale, failed, and sign-in-required states without inventing missing values.
- Cache the latest account snapshot for offline presentation.
- Show one configurable account in the medium widget and up to four accounts in the large widget.
- Remove an account together with its local profile and cached app snapshot.

Account switching, reset-credit consumption, predictions, notifications, browser-cookie import, and third-party providers are outside the current scope.

## Requirements

- macOS 14 or later
- A recent Xcode version capable of building the project (the project is currently developed with Xcode 26)
- Codex CLI or the ChatGPT app with Codex installed
- An Apple development team when running the signed app and WidgetKit extension locally

## Build and run

1. Copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig`.
2. In the local file, set your Apple development team and use bundle and App Group identifiers that belong to you.
3. Open `CodexUsageMonitor.xcodeproj` in Xcode.
4. Confirm that the host app and widget targets use the same App Group, then run the `CodexUsageMonitor` scheme on **My Mac**.

`Config/Local.xcconfig` is intentionally ignored by Git. Do not commit your Apple team ID or private signing material.

For host-app-only command-line development, Swift Package Manager is also available:

```sh
swift run
```

The host app performs sign-in and refresh. Widgets read only a credential-free shared snapshot. WidgetKit decides when a widget refreshes, so the requested timeline is not a real-time guarantee.

## Privacy and local data

Codex Usage Monitor has no custom backend and does not add analytics or telemetry. Account profiles, cached snapshots, and Codex authentication state are stored on the Mac under the current user's account. The Codex CLI/app-server still communicates with OpenAI to sign in and retrieve account information, just as Codex normally does; this project is therefore not an offline service.

Authentication credentials are kept inside each isolated Codex profile and are never copied into the app's cached or WidgetKit snapshots. A snapshot is **credential-free, not anonymous**: it can include an account label or email address, plan, quota and reset times, available reset-credit count, status timestamps, and token-usage statistics. Treat screenshots, snapshots, and logs as potentially personal data.

The app stores its account registry, per-account profiles, and cached app snapshots in:

```text
~/Library/Application Support/CodexUsageMonitor/
```

The widget snapshot is stored in the App Group container configured for your build. Removing an account from the app removes that account's local profile and cached app snapshot. To erase all app data, quit the app, remove its widgets, and delete the Application Support directory and the configured App Group container. Back up anything you intend to keep first.

Never commit or share `auth.json`, local profile directories, `accounts.json`, provisioning profiles, private keys, logs containing private paths, or screenshots that expose account identifiers.

## Compatibility

The project integrates with the official Codex `app-server`, but that interface can change between Codex releases. Parsing is intentionally tolerant and cached data can remain visible when a refresh fails, but a future Codex update may require a corresponding project update. This project does not redistribute Codex; users provide their own installation and are responsible for the terms that apply to their account and Codex installation.

## Verify

Run the unit test suite:

```sh
swift test --disable-sandbox
```

To include the test that launches an installed Codex `app-server`:

```sh
RUN_CODEX_INTEGRATION_TESTS=1 swift test --disable-sandbox
```

An unsigned integration build can be checked with:

```sh
xcodebuild -project CodexUsageMonitor.xcodeproj \
  -scheme CodexUsageMonitor \
  -configuration Debug \
  -derivedDataPath .xcode-derived \
  CODE_SIGNING_ALLOWED=NO build
```

## Security

Please report suspected vulnerabilities privately as described in [SECURITY.md](SECURITY.md). Do not include credentials, logs, or account screenshots in a public issue.

## License

Released under the [MIT License](LICENSE).
