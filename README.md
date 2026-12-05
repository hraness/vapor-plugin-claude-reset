<p align="center">
  <a href="https://vapor.town">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://vapor.town/brand/vapor-mark-dark.svg" />
      <source media="(prefers-color-scheme: light)" srcset="https://vapor.town/brand/vapor-mark-light.svg" />
      <img alt="Vapor" src="https://vapor.town/brand/vapor-mark-dark.svg" width="80" height="80" />
    </picture>
  </a>
</p>

<h1 align="center">Claude reset helper for Vapor</h1>

<p align="center">
  Presses Claude's <strong>Reset for free</strong> button for you.
  <br />
  Claude sometimes grants a free reset of your usage limit, but only as a button on claude.ai.
  <br />
  This small Mac helper lets <a href="https://github.com/vaportown/vapor">Vapor</a> claim it from the menu bar or the command line.
  <br /><br />
  <a href="#install">Install</a>
  ·
  <a href="#what-it-will-and-will-not-do">What it does</a>
  ·
  <a href="#the-plugin-contract">Plugin contract</a>
  ·
  <a href="https://vapor.town/docs/reset-claiming">Docs</a>
  ·
  <a href="https://vapor.town">vapor.town</a>
</p>

<p align="center">
  <img alt="The Vapor menu. A Codex account at the top shows a Claim Reset button. A Claude account's menu is open with Connect Reset Browser, Pause Routing and Remove Account." src="docs/images/claim-reset-in-vapor.png" width="396" />
</p>

Codex resets need none of this: Vapor claims those by itself. This helper is only for Claude, it is optional, and it is a separate install so you can leave it out. Apple silicon Macs, macOS 14 or later. MIT.

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/vaportown/vapor-plugin-claude-reset/main/scripts/install.sh | sh
```

This installs the signed and notarized `VaporClaudeReset.app` in `~/Applications`, checks its SHA-256, links `vapor-plugin-claude-reset` into `~/.local/bin`, and registers it with Vapor at `~/.config/vapor/plugins/claude-reset/plugin.toml`. No Xcode needed.

Then sign each Claude account in to claude.ai once, and claim when a reset is offered:

```bash
vapor daemon restart                           # Vapor reads plugins when its service starts
vapor-plugin-claude-reset login claude:work    # a window opens; sign in, then close it
vapor plugin ls                                # Vapor should list claude-reset
vapor pool claim-reset claude:work
```

In the Vapor menu bar app, **Connect Reset Browser** (shown once the helper is installed) does the sign-in step and **Claim Reset** does the claim. Vapor cannot see whether Claude is offering a reset, so it shows **Claim Reset** when weekly usage is at 98% or more with over a day left; if no reset is on offer, the helper says so and clicks nothing.

To build from source instead (Swift 6): clone this repo and run `./scripts/install.sh`.

## What it will and will not do

- **A separate sign-in per account.** Each Claude account gets its own claude.ai sign-in, kept apart from your own browser and from your other accounts.
- **It checks who is signed in.** If the address on the page does not match the account, it does nothing.
- **It presses one button.** Only a control that reads exactly `Reset for free`. It never presses Upgrade, Buy, Billing or Extra usage.
- **It does not get past sign-in or a CAPTCHA.** If claude.ai asks for either, it stops and says so.
- **Once per reset.** It writes down that it is about to click before it clicks, so a crash or a retry cannot claim twice.
- **It runs without a window** and never takes focus, except for the one-time sign-in.
- **It claims when you ask.** Vapor does not claim Claude resets in the background.

The helper operates claude.ai on your behalf. Anthropic's [consumer terms](https://www.anthropic.com/legal/consumer-terms) restrict automated access to its services, so read them and decide whether this suits your account. That is the reason the helper is optional and separate.

## The plugin contract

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

## How it is built

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="./docs/diagrams/architecture-dark.svg" />
  <source media="(prefers-color-scheme: light)" srcset="./docs/diagrams/architecture-light.svg" />
  <img alt="How a claim flows: Vapor asks the helper, the helper opens the account's own claude.ai sign-in, checks the address and the button, records the claim, clicks, and answers." src="./docs/diagrams/architecture-dark.svg" width="100%" />
</picture>

Each Vapor account ID maps to its own WebKit data store, so sign-ins never mix. Vapor's core stays free of any browser: this helper is an ordinary Vapor plugin, and a public example of the `claim_reset:<provider>` capability for anyone writing one for another provider.

## The rest of Vapor

- [**vapor.town**](https://vapor.town): what Vapor is, with docs
- [**vapor**](https://github.com/vaportown/vapor): the CLI that starts agents on the subscription with the most room and switches at a limit
- [**vapor-mac**](https://github.com/vaportown/vapor-mac): the menu bar app
- [**vapor-browser**](https://github.com/vaportown/vapor-browser): a browser your agents share

## Development and license

```bash
swift build
swift test
bash specs/check.sh
```

Licensed under the [MIT License](./LICENSE).
