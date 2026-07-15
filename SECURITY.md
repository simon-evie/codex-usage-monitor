# Security Policy

## Supported versions

Security fixes are applied to the latest code on the default branch. Until tagged releases are published, earlier snapshots and forks are not separately supported.

## Report a vulnerability privately

Please use this repository's **Security** tab and choose **Report a vulnerability**. This opens GitHub private vulnerability reporting backed by a private GitHub Security Advisory. If that option is not yet enabled, contact the repository owner privately and ask them to enable it before sharing technical details.

Do not report a suspected vulnerability in a public issue or discussion. Do not upload or paste:

- `auth.json` or any other authentication credential;
- `accounts.json`, profile directories, or WidgetKit snapshot files;
- application or system logs that may expose account identifiers or private paths;
- screenshots containing email addresses, account labels, quota details, or authorization codes;
- provisioning profiles, private keys, Apple team IDs, or signing certificates.

A useful private report includes the affected commit or release, macOS and Codex versions, impact, reproducible steps using synthetic data, and a proposed mitigation if known. Please remove unrelated personal data before submitting it.

## Security model

- Each account uses an isolated local Codex profile.
- Codex owns the browser sign-in flow and stores its authentication state inside that profile.
- The host app reads account information through a local Codex `app-server` process, which communicates with OpenAI as required by Codex.
- Cached app and WidgetKit snapshots exclude authentication credentials but can contain personal account identifiers, quota and reset information, status timestamps, and token-usage statistics.
- The WidgetKit extension receives only the shared credential-free snapshot; it does not receive a Codex profile or launch the app-server.
- Codex Usage Monitor operates no custom backend and adds no analytics or telemetry.

The Codex app-server protocol can change between releases. Unexpected protocol input, cross-profile access, credential exposure, unsafe file deletion, and sensitive logging are all considered security-relevant.

## Removing local data

Removing an account in the app deletes its isolated profile and cached app snapshot. To remove all data, quit the app, remove its widgets, and delete `~/Library/Application Support/CodexUsageMonitor/` together with the App Group container configured for that build.
