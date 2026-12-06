<p align="center">
  <a href="https://vapor.town">
    <img alt="Vapor" src="https://vapor.town/studio-icons/vapor.svg" width="80" height="80" />
  </a>
</p>

<h1 align="center">Claude reset helper for Vapor</h1>

<p align="center">
  Clicks Claude's <strong>Reset for free</strong> button on <code>claude.ai</code> inside an isolated WebKit store when you ask Vapor to claim a reset.
  <br />
  Optional macOS 14+ helper (Apple silicon) for <a href="https://github.com/vaportown/vapor">Vapor</a>, licensed under MIT.
  <br /><br />
  <a href="#install">Install</a>
  ·
  <a href="#quickstart">Quickstart</a>
  ·
  <a href="#scope-and-safety-limits">Scope &amp; limits</a>
  ·
  <a href="#plugin-contract">Plugin contract</a>
  ·
  <a href="#verification--architecture">Verification</a>
  ·
  <a href="https://vapor.town/docs/reset-claiming">Docs</a>
  ·
  <a href="https://vapor.town">vapor.town</a>
</p>

<p align="center">
  <img alt="Vapor menu showing Claim Reset on a Codex row and Connect Reset Browser on a Claude account menu." src="docs/images/claim-reset-in-vapor.png" width="396" />
</p>

- **Per-account WebKit isolation.** Maps each Vapor account ID to its own `WKWebsiteDataStore`, separate from Safari, Chrome, and your other Claude subscriptions.
- **Single-button target check.** Verifies the signed-in email matches your account label and clicks only an unambiguous `Reset for free` button.
- **Crash-safe idempotency journal.** Locks and records each weekly reset key on disk before dispatching a click so retries never double-claim.
- **Optional and on-demand.** Codex resets redeem automatically in `vapord` without this helper; install it only if you want one-click Claude reset claims.

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/vaportown/vapor-plugin-claude-reset/main/scripts/install.sh | sh
```

This installs the signed and notarized `VaporClaudeReset.app` in `~/Applications`, verifies its SHA-256 digest, links `vapor-plugin-claude-reset` into `~/.local/bin`, and writes `~/.config/vapor/plugins/claude-reset/plugin.toml` (Apple silicon, macOS 14+, no Xcode required).

To build and install from source instead (Swift 6 toolchain): clone this repository and run `./scripts/install.sh`.

## Quickstart

`vapord` watches `~/.config/vapor/plugins/` and loads the installed manifest within 1 to 2 seconds (or run `vapor plugin reload` to reread immediately):

1. Confirm `vapord` loaded `claude-reset`.
2. Sign in to `claude.ai` once in that account's isolated store, then close the window.
3. Claim an eligible reset from the CLI (or click **Claim Reset** in `Vapor.app`).

```bash
vapor plugin ls
vapor-plugin-claude-reset login claude:work
vapor pool claim-reset claude:work
```

Representative output from `vapor pool claim-reset claude:work`:

```text
Account:   claude:work (claude)
Status:    submitted
Source:    plugin:claude-reset
Reason:    clicked Reset for free
Claim URL: https://claude.ai/settings/usage
```

In [`Vapor.app`](https://github.com/vaportown/vapor-mac), **Connect Reset Browser** runs the one-time sign-in step and **Claim Reset** triggers the claim. Because Claude does not expose reset eligibility over CLI usage commands, Vapor displays **Claim Reset** once weekly usage reaches 98% with over 24 hours left. If no reset is offered on `claude.ai/settings/usage`, the helper reports `not_offered` and clicks nothing.

## Scope and safety limits

- **One isolated store per Vapor account.** Each Vapor account ID maps to a dedicated `WKWebsiteDataStore`, separated from Safari, Chrome, and your other Claude subscriptions.
- **Verified account identity.** If the email address shown on `claude.ai` does not match the target account label, the helper aborts without clicking.
- **Single-target button check.** The helper clicks only a single, unambiguous control labeled `Reset for free`. It never clicks Upgrade, Buy, Billing, or Extra usage controls.
- **No sign-in or CAPTCHA bypass.** If `claude.ai` prompts for login, 2FA, or a CAPTCHA, the helper stops immediately and returns `not_claimed` or `unavailable`.
- **Idempotent on-disk journal.** Before dispatching a click, the helper records the weekly idempotency key under an exclusive file lock so crashes, timeouts, or retries cannot double-claim.
- **On-demand and focus-free.** Claim runs execute offscreen without stealing window focus, and Vapor invokes the helper only when you request a claim.

This helper automates a browser action on `claude.ai` on your behalf. Review Anthropic's [Consumer Terms of Service](https://www.anthropic.com/legal/consumer-terms), which restrict automated access, and decide whether this plugin fits your account.

## Plugin contract

`vapord` invokes `vapor-plugin-claude-reset` with one `PluginActionRequest` JSON line on `stdin` and reads one `PluginActionResponse` JSON line from `stdout`:

```bash
echo '{"action":"claim_reset","idempotency_key":"claude:acct-1:2026-W49","account":{"id":"acct-1","label":"alice@example.com","provider":"claude"}}' \
  | vapor-plugin-claude-reset
```

```json
{"claim_url":"https://claude.ai/settings/usage","reason":"clicked Reset for free","status":"submitted"}
```

Any non-actionable state (signed out, mismatched email, missing offer, or key already present in the journal) returns `not_claimed`, `not_offered`, or `unavailable` without clicking.

## Verification & architecture

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="./docs/diagrams/architecture-dark.svg" />
  <source media="(prefers-color-scheme: light)" srcset="./docs/diagrams/architecture-light.svg" />
  <img alt="Claude reset helper flow from vapord stdin request through isolated WebKit verification and flock journal to Reset for free." src="./docs/diagrams/architecture-dark.svg" width="100%" />
</picture>

Keeping WebKit inside an external `claim_reset:<provider>` plugin keeps [`vapor`](https://github.com/vaportown/vapor) headless on macOS and Linux, and serves as a reference implementation for custom provider reset plugins. The reset claim state machine is specified in TLA+ ([`specs/ResetClaim.tla`](./specs/ResetClaim.tla)) and verified against the Swift implementation via trace validation and deterministic simulation testing:

| Layer | Artifact | Guarantees verified |
| --- | --- | --- |
| **TLA+ safety model** | [`specs/ResetClaim.tla`](./specs/ResetClaim.tla) | **`JournalBeforeClick`**: every click is preceded by an atomic `flock` write to `~/.local/state/vapor/claude-reset-journal.json` (`clicked \subseteq journal`).<br>**`AtMostOncePerWindow`**: an idempotency key recorded in the journal is never clicked again across crashes, retries, or duplicate requests.<br>**`OnlyClickUnambiguousVerifiedOffer`**: clicking occurs only from `pageState = "offer_ready"` (hydrated DOM, verified email, and a single `Reset for free` control). |
| **100-seed DST** | [`Tests/ClaudeResetCoreTests/SimulationTests.swift`](./Tests/ClaudeResetCoreTests/SimulationTests.swift) | Exercises crashes after journal writes, retries, DOM ambiguity, mismatched-email accounts, and concurrent windows across 100 deterministic seeds. |
| **Trace validator and TLC** | [`specs/check.sh`](./specs/check.sh) | Runs [`specs/validate_trace.py`](./specs/validate_trace.py) self-tests and executes TLC model checking on `ResetClaim.tla` when `java` and `tla2tools.jar` are present. |

## Vapor suite

- [**vapor.town**](https://vapor.town): product overview, documentation, and Cloud Relay
- [**vapor**](https://github.com/vaportown/vapor): CLI wrapper (`vapor claude`, `vapor codex`, `vapor agy`) and local `vapord` service
- [**vapor-mac**](https://github.com/vaportown/vapor-mac): macOS menu bar app (`⌘⇧V`), session browser window (`⌘O`), and iOS companion
- [**vapor-browser**](https://github.com/vaportown/vapor-browser): isolated WebKit browser with named profiles, sign-in handoff, and workflows
- [**vapor-diagrams**](https://github.com/vaportown/vapor-diagrams): zero-dependency TypeScript SVG architecture diagram engine and CLI
- [**vapor-music**](https://github.com/vaportown/vapor-music): URL-encoded ASCII score language, pure-JavaScript synthesizer, and generative composer
- [**vapor-forum**](https://github.com/vaportown/vapor-forum): planned architecture of local-first SQLite channels, task claims, and decisions for agents

## Development and license

```bash
bash scripts/verify-repo.sh
bash scripts/check-budgets.sh
bash specs/check.sh
```

Licensed under the [MIT License](./LICENSE).
