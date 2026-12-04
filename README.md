<p align="center">
  <a href="https://vapor.town">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://vapor.town/brand/vapor-mark-dark.svg" />
      <source media="(prefers-color-scheme: light)" srcset="https://vapor.town/brand/vapor-mark-light.svg" />
      <img alt="Vapor" src="https://vapor.town/brand/vapor-mark-dark.svg" width="80" height="80" />
    </picture>
  </a>
</p>

<h1 align="center">vapor-plugin-claude-reset</h1>

<p align="center">
  Reference macOS WebKit capability plugin for <a href="https://github.com/hraness/vapor">Vapor</a>.
  <br />
  Redeems earned Claude weekly usage resets inside isolated <code>WKWebsiteDataStore</code> profiles.
  <br />
  <a href="#about">About</a>
  ·
  <a href="#install--usage">Install</a>
  ·
  <a href="#formal-verification">Verification</a>
  ·
  <a href="https://vapor.town/docs/plugins">Plugin Docs</a>
  ·
  <a href="https://vapor.town">vapor.town</a>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="./docs/diagrams/architecture-dark.svg" />
  <source media="(prefers-color-scheme: light)" srcset="./docs/diagrams/architecture-light.svg" />
  <img alt="vapor-plugin-claude-reset architecture diagram" src="./docs/diagrams/architecture-dark.svg" width="100%" />
</picture>

## About

`vapor-plugin-claude-reset` keeps [`vapor`](https://github.com/hraness/vapor) core cross-platform and zero-browser while giving macOS users an optional, formally verified plugin for claiming Claude's free weekly usage reset (`Reset for free` on `https://claude.ai/settings/usage`). It shares deterministic RFC 4122 UUIDv5 `WKWebsiteDataStore` containers with [`vapor-browser`](https://github.com/hraness/vapor-browser) and is verified against a TLA+ safety model (`ResetClaim.tla`).

## Why This Plugin Exists

- **Keeps `vapor` core cross-platform and zero-browser**: Vapor's pool coordinator (`vapord`) stays lean, headless, and cross-platform without pulling in WebKit, Chromium, or macOS UI frameworks.
- **Public reference implementation of `claim_reset:<provider>`**: Demonstrates the exact stdin/stdout JSON hook protocol (`PluginActionRequest` / `PluginActionResponse`), idempotency keys, and safe failure semantics for building external Vapor capability plugins.
- **Shared `WKWebsiteDataStore` profile isolation with `vapor-browser`**: Maps each Vapor `account_id` deterministically via RFC 4122 UUIDv5 (`StoreId`) to `WKWebsiteDataStore(forIdentifier:)`. Each Claude account keeps its own persistent cookie and storage jar—shared seamlessly with [`vapor-browser`](https://github.com/hraness/vapor-browser) without ever touching your personal Chrome profiles.
- **Safe by construction**: Runs headlessly (`.prohibited` activation policy—never steals focus), verifies the signed-in email and an exact `"Reset for free"` control (explicitly excluding `"Upgrade"`, `"Buy"`, `"Billing"`, and `"Extra usage"`), never attempts to bypass login walls or CAPTCHAs, and leaves final account readiness to `vapord`'s native `claude -p /usage` re-probe.

## Install & Usage

### Quick install (macOS 14.0+, no Xcode required)

```bash
curl -fsSL https://raw.githubusercontent.com/hraness/vapor-plugin-claude-reset/main/scripts/install.sh | sh
```

This downloads the latest signed & notarized `VaporClaudeReset.app` release, verifies its SHA-256 checksum, installs `~/Applications/VaporClaudeReset.app`, symlinks `~/.local/bin/vapor-plugin-claude-reset`, and writes the Vapor plugin manifest at `~/.config/vapor/plugins/claude-reset/plugin.toml` advertising `capabilities = ["claim_reset:claude"]`.

### Build from source (requires Swift 6.0+)

```bash
git clone https://github.com/hraness/vapor-plugin-claude-reset.git
cd vapor-plugin-claude-reset
./scripts/install.sh
```

Builds the release binary, bundles `VaporClaudeReset.app` via `./scripts/bundle-app.sh`, installs it to `~/Applications/VaporClaudeReset.app`, symlinks `~/.local/bin/vapor-plugin-claude-reset`, and writes `~/.config/vapor/plugins/claude-reset/plugin.toml`. Pass `--from-release` to install the prebuilt release from a local checkout instead.

### Sign in a Claude account

```bash
vapor-plugin-claude-reset login <account-id>
```

Opens a standard macOS WebKit window bound to `<account-id>`'s isolated `WKWebsiteDataStore` at `https://claude.ai/settings/usage`. Sign in and close the window when done.

### Verify registration and trigger a reset claim

Confirm `vapord` sees the plugin and capability:

```bash
vapor plugin ls
```

Trigger a reset claim through Vapor's pool coordinator:

```bash
vapor pool claim-reset <account-id>
```

### Direct stdin/stdout JSON contract

`vapord` invokes `vapor-plugin-claude-reset` with a single `PluginActionRequest` JSON line on stdin and reads one `PluginActionResponse` JSON line on stdout:

```bash
echo '{"action":"claim_reset","idempotency_key":"claude:acct-1:2026-W49","account":{"id":"acct-1","label":"alice@example.com","provider":"claude"}}' \
  | vapor-plugin-claude-reset
```

```json
{"claim_url":"https://claude.ai/settings/usage","reason":"clicked Reset for free","status":"submitted"}
```

Any non-unambiguous state (logged out, mismatched email, missing offer, or already journaled) returns `not_claimed`, `not_offered`, or `unavailable` without clicking.

## Formal Verification

The weekly reset claim protocol is formally specified in TLA+ ([`specs/ResetClaim.tla`](./specs/ResetClaim.tla)) and cross-checked against the Swift implementation via trace validation and deterministic simulation testing.

| Layer | Artifact | Guarantees Verified |
| --- | --- | --- |
| **TLA+ safety model** | [`specs/ResetClaim.tla`](./specs/ResetClaim.tla) | **`JournalBeforeClick`** — every click is preceded by an atomic `flock` write to `~/.local/state/vapor/claude-reset-journal.json` (`clicked \subseteq journal`).<br>**`AtMostOncePerWindow`** — an idempotency key already in the journal is never clicked again across crashes, retries, or duplicate requests.<br>**`OnlyClickUnambiguousVerifiedOffer`** — clicking only occurs from `pageState = "offer_ready"` (hydrated DOM, verified email, single unambiguous `"Reset for free"` control). |
| **Deterministic simulation (DST)** | [`Tests/ClaudeResetCoreTests/SimulationTests.swift`](./Tests/ClaudeResetCoreTests/SimulationTests.swift) | 100-seed deterministic simulation exercising crashes after journal writes, retries, DOM ambiguity, wrong-email accounts, and concurrent windows against the core state machine. |
| **Trace validator & TLC runner** | [`specs/check.sh`](./specs/check.sh) | Runs [`specs/validate_trace.py`](./specs/validate_trace.py) self-tests and executes TLC model checking on `ResetClaim.tla` when `java` and `tla2tools.jar` are available. |

Run the formal verification suite locally:

```bash
bash specs/check.sh
```

## Ecosystem

- [**vapor.town**](https://vapor.town) — Vapor Town ecosystem home and documentation
- [**vapor**](https://github.com/hraness/vapor) — Multi-account AI CLI pool coordinator (`vapord` + `vapor`)
- [**vapor-browser**](https://github.com/hraness/vapor-browser) — Isolated macOS `WKWebView` profile browser sharing deterministic `StoreId` UUIDv5 containers

## Development & License

```bash
swift build
swift test
bash specs/check.sh
python3 docs/diagrams/generate.py
```

Licensed under the [MIT License](./LICENSE).
