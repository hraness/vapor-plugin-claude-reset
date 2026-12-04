# vapor-plugin-claude-reset

Lightweight macOS-native `WKWebView` plugin for [Vapor](https://github.com/hraness/vapor) that claims Claude's free weekly usage reset (`Reset for free` on `https://claude.ai/settings/usage`).

## Architecture

- **Per-account WebKit isolation**: Maps each Vapor `account_id` deterministically via RFC 4122 UUIDv5 (`StoreId`) to `WKWebsiteDataStore(forIdentifier:)`. Each Claude account keeps its own persistent cookie and storage jar without touching Chrome profiles.
- **Pure-Swift testable core (`ClaudeResetCore`)**:
  - `Protocol.swift`: Exact JSON wire contract matching `vapor-proto`'s `PluginActionRequest` and `PluginActionResponse`.
  - `StoreId.swift`: Deterministic UUIDv5 mapping from `account_id` to `UUID`.
  - `Journal.swift`: File-locked, atomic weekly idempotency journal at `~/.local/state/vapor/claude-reset-journal.json` written *before* clicking so a weekly window is never double-clicked.
  - `PageInspection.swift`: Embedded DOM inspection JavaScript and pure Swift `decideAction(observation:expectedEmail:)` that matches exact `"Reset for free"` controls while explicitly excluding `"Upgrade"`, `"Buy"`, `"Billing"`, and `"Extra usage"`.
- **macOS executable (`vapor-plugin-claude-reset`)**:
  - `login <account-id>`: Opens a standard macOS window hosting a `WKWebView` bound to that account's `WKWebsiteDataStore` at `https://claude.ai/settings/usage` for interactive sign-in.
  - `claim` (or default with no arguments): Runs headlessly (`.prohibited` activation policy — never steals focus), reads one `PluginActionRequest` JSON line from stdin, inspects the usage page, records the journal entry before clicking, clicks `"Reset for free"` (and any confirmation dialog if shown), and writes one `PluginActionResponse` JSON line to stdout.
  - Never attempts to bypass login walls, CAPTCHAs, or anti-bot challenges; any non-unambiguous state cleanly returns `not_claimed` or `not_offered` with `claim_url: "https://claude.ai/settings/usage"`.

## Requirements

- macOS 14.0+ (for `WKWebsiteDataStore(forIdentifier:)`)
- Swift 6.0+

## Build & Test

```bash
swift build
swift test
```

## Install

```bash
./scripts/install.sh
```

This builds the release binary, installs it to `~/.local/bin/vapor-plugin-claude-reset`, and writes `~/.config/vapor/plugins/claude-reset/plugin.toml`.

## Usage

### 1. Sign in a Claude account

```bash
vapor-plugin-claude-reset login <account-id>
```

Sign in inside the WebKit window and close it when finished.

### 2. Claim via stdin/stdout (invoked by `vapord`)

```bash
echo '{"action":"claim_reset","idempotency_key":"claude:acct-1:2026-W49","account":{"id":"acct-1","label":"alice@example.com","provider":"claude"}}' \
  | vapor-plugin-claude-reset
```

Outputs a single JSON line:

```json
{"claim_url":"https://claude.ai/settings/usage","reason":"...","status":"submitted"}
```
